import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:drift/drift.dart';
import 'package:path/path.dart' as p;

import 'cover_service.dart';
import 'database.dart';
import 'family_library.dart';
import 'family_parcels.dart';
import 'family_trash.dart';
import 'webdav_client.dart';

/// What another family member thinks of a book.
class FamilyOpinion {
  final String name;
  final ReadingStatus status;
  final double? rating;
  const FamilyOpinion(this.name, this.status, this.rating);
}

class FamilySyncResult {
  /// Books added or changed on this device.
  final int received;

  /// Books removed from this device.
  final int removed;

  /// Books postponed because their cover is not available yet.
  final int postponed;
  const FamilySyncResult(this.received, this.removed, this.postponed);
}

/// One book as tracked locally.
class _Local {
  String uid;
  final int bookId;
  int modified;
  final Map<String, Object?> shared;
  _Local(this.uid, this.bookId, this.modified, this.shared);
}

/// One book as published by a family member.
class _Remote {
  final String uid;
  final int modified;
  final Map<String, Object?> shared;
  final String status;
  final num? rating;

  /// Page this member has reached in a book under way. Absent from older
  /// versions.
  final int? page;

  /// Set when this member marked it as read together: the reading date, if
  /// any, and when it was marked.
  final (int?, int)? together;

  /// Who this member advises it to, and when.
  final Map<String, int> advice;

  /// Since when it is in this member's own pile, and who advised it.
  final (int, String)? pile;

  /// Times a game was played, removed ones included.
  final List<Map<String, Object?>> plays;

  /// Row of `family_game_info`, absent from older versions.
  final Map<String, Object?>? info;
  const _Remote(this.uid, this.modified, this.shared, this.status, this.rating, this.page, this.together, this.advice,
      this.pile, this.plays, this.info);
}

class _RemoteSeries {
  final String name;
  final int? total;
  final bool finished;
  final int modified;
  const _RemoteSeries(this.name, this.total, this.finished, this.modified);
}

/// A present announced in a shared file, without its content.
typedef _Announced = ({String uid, int opens, bool teaser, String sum});

class _RemoteFile {
  final String name;
  final String device;
  final List<_Remote> books;
  final Map<String, int> deleted;
  final List<_RemoteSeries> series;

  /// Rows of `family_follow`.
  final List<Map<String, Object?>> follow;

  /// Rows of `family_universes`.
  final List<Map<String, Object?>> universes;

  /// Volumes not to offer again, by series.
  final Map<String, List<int>> offered;
  final List<_Announced> parcels;
  const _RemoteFile(
      this.name, this.device, this.books, this.deleted, this.series, this.follow, this.universes, this.offered, this.parcels);
}

/// Shares one list of books between family members through a common folder
/// (WebDAV or Supabase Storage).
///
/// Every member only ever writes their own file (`openshelf-<name>.json`) and
/// reads the others, so two phones can never overwrite each other. For each
/// book the most recent change wins. Reading status, rating and the page of a
/// book under way are published for information only: they never replace those
/// of another member. Personal notes and statistics never leave the phone.
///
/// Bookkeeping lives in separate `family_*` tables, outside the drift schema,
/// so the schema version stays the same as upstream.
class FamilySyncService {
  static const format = 1;

  /// Shared columns of `books`, by SQL name. `cover_path`, tags, collections,
  /// imprint and ownership log are handled separately.
  static const columns = [
    'title', 'subtitle', 'original_title', 'author', 'isbn', 'language', 'original_language', 'translator',
    'publisher', 'cover_url', 'total_pages', 'ownership_status', 'book_format', 'collection_name',
    'collection_number', 'description', 'publish_year', 'copies', 'pagination_config',
    'open_library_edition_key', 'media_type',
  ];
  static const gameColumns = ['min_players', 'max_players', 'minutes', 'age'];
  static const _infoColumns = ['modes', 'weight', 'best', 'kinds', 'bgg_id', 'modified'];
  static const _playColumns = ['id', 'at', 'players', 'winners', 'note', 'modified', 'active'];
  static const _followColumns = ['name', 'seen', 'checked', 'published', 'source', 'stopped', 'modified'];
  static const _intColumns = {'total_pages', 'collection_number', 'publish_year', 'copies'};

  static final _coverName = RegExp(r'^[\w-]+\.(jpg|jpeg|png|webp)$', caseSensitive: false);
  static final _memberFile = RegExp(r'^openshelf-[a-z0-9-]+\.json$');
  static const _coverPrefix = 'openshelf-cover-';
  static final _seenFile = RegExp(r'^passage-[a-z0-9-]+\.txt$');

  /// A copy of a shared file is trusted this long, even if the server says
  /// that nothing changed.
  static const _copyAge = Duration(days: 1);

  /// How often this phone says that it was here: each time would mean one more
  /// upload per sync.
  static const seenEvery = Duration(minutes: 5);

  /// How long a cover nobody uses stays in the shared folder: as long as a
  /// deleted book can come back from the trash.
  static const coverKeep = FamilyTrash.keep;

  final AppDatabase db;
  final FamilyStore dav;
  final String memberName;

  /// Random identifier of this installation, used to detect two phones that
  /// were given the same name.
  final String deviceId;
  final Future<Directory> Function() coverDirectory;
  final DateTime Function() now;

  FamilySyncService({
    required this.db,
    required this.dav,
    required this.memberName,
    required this.deviceId,
    this.coverDirectory = CoverService.getCoverDirectory,
    this.now = DateTime.now,
  });

  static String randomId() {
    final random = Random.secure();
    return List.generate(16, (_) => random.nextInt(256).toRadixString(16).padLeft(2, '0')).join();
  }

  /// `Éloïse M.` becomes `eloise-m`.
  static String fileNameFor(String name) {
    const from = 'àáâãäåçèéêëìíîïñòóôõöùúûüýÿ';
    const to = 'aaaaaaceeeeiiiinooooouuuuyy';
    var slug = name.trim().toLowerCase();
    for (var i = 0; i < from.length; i++) {
      slug = slug.replaceAll(from[i], to[i]);
    }
    slug = slug.replaceAll(RegExp(r'[^a-z0-9]+'), '-').replaceAll(RegExp(r'^-+|-+$'), '');
    return 'openshelf-${slug.isEmpty ? 'membre' : slug}.json';
  }

  static Future<void> createTables(AppDatabase db) async {
    await FamilyLibrary.createTables(db);
    await db.customStatement(
        'CREATE TABLE IF NOT EXISTS family_deleted (uid TEXT PRIMARY KEY, modified INTEGER NOT NULL)');
    // Covers of the shared folder that no member uses, and since when.
    await db.customStatement(
        'CREATE TABLE IF NOT EXISTS family_unused_covers (name TEXT PRIMARY KEY, since INTEGER NOT NULL)');
    // Last content read of each shared file, to download only what changed.
    await db.customStatement('CREATE TABLE IF NOT EXISTS family_copies '
        '(name TEXT PRIMARY KEY, version TEXT NOT NULL, at INTEGER NOT NULL, data BLOB NOT NULL)');
    // When each member last synced. The empty name is this phone.
    await db.customStatement('CREATE TABLE IF NOT EXISTS family_seen (name TEXT PRIMARY KEY, at INTEGER NOT NULL)');
  }

  static Future<List<FamilyOpinion>> opinionsFor(AppDatabase db, int bookId) async {
    await createTables(db);
    final rows = await db.customSelect(
      'SELECT o.name, o.status, o.rating FROM family_opinions o '
      'JOIN family_books b ON b.uid = o.uid WHERE b.book_id = ? ORDER BY o.name',
      variables: [Variable<int>(bookId)],
    ).get();
    return [
      for (final row in rows)
        FamilyOpinion(
          row.data['name'] as String,
          ReadingStatus.values.byName(row.data['status'] as String),
          (row.data['rating'] as num?)?.toDouble(),
        ),
    ];
  }

  /// When the other phones last synced, by name of their member. Those with an
  /// older version of the app do not say it.
  static Future<Map<String, DateTime>> lastSeen(AppDatabase db) async {
    await createTables(db);
    return {
      for (final row in await db.customSelect("SELECT name, at FROM family_seen WHERE name <> '' ORDER BY name").get())
        row.data['name'] as String: DateTime.fromMillisecondsSinceEpoch(row.data['at'] as int),
    };
  }

  // ---------------------------------------------------------------- Sync

  /// [acceptDeletions] confirms an unusually large number of removals.
  Future<FamilySyncResult> run({bool acceptDeletions = false}) async {
    await createTables(db);
    final directory = await coverDirectory();
    final ownFile = fileNameFor(memberName);

    final firstRun = (await _rows('SELECT 1 AS x FROM family_books LIMIT 1')).isEmpty &&
        (await _rows('SELECT 1 AS x FROM family_deleted LIMIT 1')).isEmpty;
    final library = FamilyLibrary(db, now: now);
    await library.liftSurprises();
    // Dates the local changes before waiting for the network.
    await db.transaction(_scan);

    final versions = await dav.versions();
    final files = versions.keys.toSet();
    await _forgetCopies(files);
    final remotes = <_RemoteFile>[];
    // Files of other members cut short by an interrupted upload.
    final damaged = <String>{};
    // Left behind by this phone when its member changed name.
    final former = <String>[];
    var complete = true;
    String? publishedHash;
    for (final file in files.where(_memberFile.hasMatch).toList()..sort()) {
      final bytes = await _read(file, versions[file]);
      if (bytes == null) {
        complete = false;
        continue;
      }
      if (_isDamaged(bytes)) {
        // Everything in our own file is on this phone, so it is simply written
        // again. Not on a new phone, which has nothing to write yet.
        if (file == ownFile && firstRun) throw SyncException(SyncProblem.damagedFile, file);
        if (file != ownFile) damaged.add(file);
        continue;
      }
      final remote = _parse(bytes, file);
      if (file == ownFile) {
        publishedHash = sha1.convert(bytes).toString();
        if (remote.device != deviceId) {
          // Same name, other phone: either a reinstalled app, or a mistake.
          if (!firstRun) throw const SyncException(SyncProblem.nameTaken);
          remotes.add(remote);
        }
      } else if (remote.device == deviceId) {
        former.add(file);
        // Without anything here yet, it is still the only copy.
        if (firstRun) remotes.add(remote);
      } else {
        remotes.add(remote);
      }
    }

    // Every cover in use, also those of the presents held back below.
    final sharedCovers = {
      for (final remote in remotes)
        for (final book in remote.books) ?book.shared['cover'] as String?,
    };
    await _receiveParcels(remotes, files, ownFile, directory, certain: complete && damaged.isEmpty);
    await _downloadCovers(remotes, files, directory);

    final replacedCovers = <String>[];
    final removedIds = <int>[];
    final removedBy = <int, (String, String)>{};
    var received = 0;
    // Plays or facts about the games.
    var played = false;
    var postponed = 0;
    await db.transaction(() async {
      // Opened over there, perhaps with a clock ahead of this one.
      await library.liftSurprises(opened: {
        for (final remote in remotes)
          for (final book in remote.books) book.uid,
      });
      // Scans again: the user may have edited a book during the downloads.
      final locals = await _scan();
      final deleted = {
        for (final r in await _rows('SELECT uid, modified FROM family_deleted'))
          r['uid'] as String: r['modified'] as int,
      };

      final toRemove = <int>{
        for (final remote in remotes)
          for (final entry in remote.deleted.entries)
            if (locals[entry.key] case final local?
                when entry.value > local.modified &&
                    // Deleted, then added again: it is the same book, whose
                    // reading must not be lost here.
                    !remote.books.any((b) => !locals.containsKey(b.uid) && _sameBook(b.shared, local.shared)))
              local.bookId,
      };
      if (!acceptDeletions && toRemove.length > max(5, locals.length ~/ 5)) {
        throw SyncException(SyncProblem.manyDeletions, '${toRemove.length}');
      }

      final series = {
        for (final r in await _rows('SELECT name, modified FROM family_series'))
          r['name'] as String: r['modified'] as int,
      };
      for (final remote in remotes) {
        for (final s in remote.series) {
          if (s.modified <= (series[s.name] ?? -1)) continue;
          await db.customStatement(
              'INSERT OR REPLACE INTO family_series (name, total, finished, modified) VALUES (?, ?, ?, ?)',
              [s.name, s.total, s.finished ? 1 : 0, s.modified]);
          series[s.name] = s.modified;
        }
      }
      final follow = {
        for (final r in await _rows('SELECT name, modified FROM family_follow'))
          r['name'] as String: r['modified'] as int,
      };
      for (final row in remotes.expand((r) => r.follow)) {
        final (name, modified) = (row['name'] as String, row['modified'] as int);
        if (modified <= (follow[name] ?? -1)) continue;
        await db.customStatement(
            'INSERT OR REPLACE INTO family_follow (${_followColumns.join(', ')}) VALUES (?, ?, ?, ?, ?, ?, ?)',
            [for (final c in _followColumns) row[c]]);
        follow[name] = modified;
      }
      final universes = {
        for (final r in await _rows('SELECT name, modified FROM family_universes'))
          r['name'] as String: r['modified'] as int,
      };
      for (final row in remotes.expand((r) => r.universes)) {
        final (name, modified) = (row['name'] as String, row['modified'] as int);
        if (modified <= (universes[name] ?? -1)) continue;
        await db.customStatement('INSERT OR REPLACE INTO family_universes (name, universe, modified) VALUES (?, ?, ?)',
            [name, row['universe'], modified]);
        universes[name] = modified;
      }
      for (final MapEntry(key: name, value: numbers) in remotes.expand((r) => r.offered.entries)) {
        await library.setOffered(name, numbers);
      }
      final plays = {
        for (final r in await _rows('SELECT p.id, p.modified, b.id AS book FROM family_plays p '
            'LEFT JOIN books b ON b.id = p.book_id'))
          // Of a book that came back under another number: taken again.
          r['id'] as String: r['book'] == null ? -1 : r['modified'] as int,
      };

      final infos = {
        for (final r in await _rows('SELECT book_id, modified FROM family_game_info'))
          r['book_id'] as int: r['modified'] as int,
      };

      final opinions = <(String, String), (String, num?, int?)>{};
      final together = <int, (int?, int, String)>{};
      final advice = <int, (int, String)>{};
      final ownPile = <int, (int, String)>{};
      final ownAdvice = <int, Map<String, int>>{};
      for (final remote in remotes) {
        final isOwn = remote.device == deviceId || fileNameFor(remote.name) == ownFile;
        final liveUids = {for (final b in remote.books) b.uid};
        final paired = <String>{};
        for (final book in remote.books) {
          var local = locals[book.uid];
          if (local == null) {
            final removedAt = deleted[book.uid];
            if (removedAt != null && removedAt >= book.modified) continue;
            // Same book added separately on both phones: keep a single entry,
            // and let the smallest identifier win so both sides agree.
            for (final candidate in locals.values) {
              if (!liveUids.contains(candidate.uid) &&
                  !paired.contains(candidate.uid) &&
                  _sameBook(candidate.shared, book.shared)) {
                local = candidate;
                break;
              }
            }
            if (local != null) {
              if (book.uid.compareTo(local.uid) < 0 || remote.deleted.containsKey(local.uid)) {
                locals.remove(local.uid);
                await db.customStatement(
                    'UPDATE family_books SET uid = ? WHERE book_id = ?', [book.uid, local.bookId]);
                local.uid = book.uid;
                locals[book.uid] = local;
              }
              paired.add(local.uid);
            }
          }

          if (local == null || book.modified > local.modified) {
            if (!_coverReady(book.shared, directory)) {
              postponed++;
              continue;
            }
            final uid = local?.uid ?? book.uid;
            // Back from the trash, with what was personal here.
            final known = local?.bookId ?? await FamilyTrash.revive(db, uid);
            final bookId = await _apply(book, known, directory, replacedCovers, restore: isOwn);
            final stored = await _readShared(bookId);
            await db.customStatement(
                'INSERT OR REPLACE INTO family_books (book_id, uid, modified, hash) VALUES (?, ?, ?, ?)',
                [bookId, uid, book.modified, _hash(stored)]);
            await db.customStatement('DELETE FROM family_deleted WHERE uid = ?', [uid]);
            deleted.remove(uid);
            local = _Local(uid, bookId, book.modified, stored);
            locals[uid] = local;
            received++;
          }
          for (final play in book.plays) {
            final (id, modified) = (play['id'] as String, play['modified'] as int);
            if (modified <= (plays[id] ?? -1)) continue;
            await db.customStatement(
                'INSERT OR REPLACE INTO family_plays (${_playColumns.join(', ')}, book_id) VALUES (?, ?, ?, ?, ?, ?, ?, ?)',
                [for (final c in _playColumns) play[c], local.bookId]);
            plays[id] = modified;
            played = true;
          }
          if (book.info case final info? when (info['modified'] as int) > (infos[local.bookId] ?? -1)) {
            await db.customStatement(
                'INSERT OR REPLACE INTO family_game_info (${_infoColumns.join(', ')}, book_id) VALUES (?, ?, ?, ?, ?, ?, ?)',
                [for (final c in _infoColumns) info[c], local.bookId]);
            infos[local.bookId] = info['modified'] as int;
            played = true;
          }
          if (!isOwn) opinions[(local.uid, remote.name)] = (book.status, book.rating, book.page);
          if (book.together case (final at, final marked)? when marked > (together[local.bookId]?.$2 ?? -1)) {
            together[local.bookId] = (at, marked, isOwn ? '' : remote.name);
          }
          if (isOwn) {
            // The same member on a new phone gets the pile back.
            if (book.pile case final pile?) ownPile[local.bookId] = pile;
            if (book.advice.isNotEmpty) ownAdvice[local.bookId] = book.advice;
          } else {
            for (final MapEntry(key: member, value: at) in book.advice.entries) {
              if (fileNameFor(member) != ownFile || at <= (advice[local.bookId]?.$1 ?? -1)) continue;
              advice[local.bookId] = (at, remote.name);
            }
          }
        }

        for (final entry in remote.deleted.entries) {
          final local = locals[entry.key];
          if (local == null || entry.value <= local.modified) continue;
          removedIds.add(local.bookId);
          removedBy[local.bookId] = (entry.key, remote.name);
          locals.remove(entry.key);
          await db.customStatement('DELETE FROM family_books WHERE book_id = ?', [local.bookId]);
          await db.customStatement('INSERT OR REPLACE INTO family_deleted (uid, modified) VALUES (?, ?)',
              [entry.key, entry.value]);
        }
      }

      final before = {
        for (final r in await _rows('SELECT o.uid, o.name, o.status, o.rating, p.page FROM family_opinions o '
            'LEFT JOIN family_pages p ON p.uid = o.uid AND p.name = o.name'))
          (r['uid'] as String, r['name'] as String): (r['status'] as String, r['rating'] as num?, r['page'] as int?),
      };
      // Unknown for now, which does not mean that they are gone.
      for (final MapEntry(:key, :value) in before.entries) {
        if (damaged.contains(fileNameFor(key.$2))) opinions.putIfAbsent(key, () => value);
      }
      final opinionsChanged =
          before.length != opinions.length || opinions.entries.any((e) => before[e.key] != e.value);
      if (opinionsChanged) {
        await db.customStatement('DELETE FROM family_opinions');
        await db.customStatement('DELETE FROM family_pages');
        for (final MapEntry(:key, :value) in opinions.entries) {
          await db.customStatement('INSERT INTO family_opinions (uid, name, status, rating) VALUES (?, ?, ?, ?)',
              [key.$1, key.$2, value.$1, value.$2]);
          if (value.$3 case final page?) {
            await db.customStatement(
                'INSERT INTO family_pages (uid, name, page) VALUES (?, ?, ?)', [key.$1, key.$2, page]);
          }
        }
      }
      await _readTogether({...together}..removeWhere((id, _) => removedIds.contains(id)));
      for (final MapEntry(key: id, value: (added, origin)) in ownPile.entries) {
        if (removedIds.contains(id)) continue;
        await db.customStatement(
            'INSERT OR IGNORE INTO family_pile (book_id, added, origin, mark, active) VALUES (?, ?, ?, ?, 1)',
            [id, added, origin, origin.isEmpty ? -1 : added]);
      }
      for (final MapEntry(key: id, value: members) in ownAdvice.entries) {
        for (final MapEntry(key: member, value: at) in members.entries) {
          if (removedIds.contains(id)) continue;
          await db.customStatement(
              'INSERT OR IGNORE INTO family_advice (book_id, member, at) VALUES (?, ?, ?)', [id, member, at]);
        }
      }
      for (final MapEntry(key: id, value: (at, from)) in advice.entries) {
        if (!removedIds.contains(id)) await library.receiveAdvice(id, at, from);
      }
      for (final id in removedIds) {
        await db.bookDao
            .deleteBook(id, pruneEnabled: false, trashUid: removedBy[id]?.$1, deletedBy: removedBy[id]?.$2);
      }
    });
    if (received > 0 || played) {
      // Raw statements do not refresh the screens by themselves.
      db.notifyUpdates({
        TableUpdate.onTable(db.books),
        TableUpdate.onTable(db.tags),
        TableUpdate.onTable(db.bookTags),
        TableUpdate.onTable(db.ownershipLog),
      });
      await CoverService.deleteUnreferencedCovers(db, replacedCovers);
    }

    final covers = await _publish(files, ownFile, publishedHash);
    // Only now that the new file is there.
    for (final file in former) {
      await _tryDelete(file);
    }
    if (complete && damaged.isEmpty) {
      await _cleanCovers(files, covers..addAll(sharedCovers));
    }
    await _exchangeSeen(versions, ownFile);
    // Said last: what could be exchanged was. The other phone repairs its own
    // file at its next sync.
    if (damaged.isNotEmpty) throw SyncException(SyncProblem.damagedFile, damaged.join(', '));
    return FamilySyncResult(received, removedIds.length, postponed);
  }

  /// Marks here what was read together, once per mark: taking it back on this
  /// phone is respected.
  Future<void> _readTogether(Map<int, (int?, int, String)> marks) async {
    final known = {
      for (final r in await _rows('SELECT book_id, marked FROM family_together')) r['book_id'] as int: r['marked'] as int,
    };
    final library = FamilyLibrary(db, now: now);
    for (final MapEntry(key: bookId, value: (at, marked, origin)) in marks.entries) {
      if (marked <= (known[bookId] ?? -1)) continue;
      await library.setRead(bookId, true,
          at: at == null ? null : DateTime.fromMillisecondsSinceEpoch(at), dated: at != null);
      await db.customStatement(
          'INSERT OR REPLACE INTO family_together (book_id, read_at, marked, origin, active) VALUES (?, ?, ?, ?, 1)',
          [bookId, at, marked, origin]);
    }
  }

  /// Returns the covers this phone uses.
  Future<Set<String>> _publish(Set<String> files, String ownFile, String? publishedHash) async {
    final locals = await db.transaction(_scan);
    final me = {
      for (final r in await _rows('SELECT id, status, rating, cover_path, current_page, media_type FROM books')) r['id'] as int: r,
    };

    final together = {
      for (final r in await _rows(
          "SELECT book_id, read_at, marked FROM family_together WHERE active = 1 AND origin = ''"))
        r['book_id'] as int: {'at': r['read_at'], 'marked': r['marked']},
    };

    final pile = {
      for (final r in await _rows('SELECT book_id, added, origin FROM family_pile WHERE active = 1'))
        r['book_id'] as int: {'at': r['added'], 'by': r['origin']},
    };
    final advice = <int, Map<String, Object?>>{};
    for (final r in await _rows('SELECT book_id, member, at FROM family_advice ORDER BY book_id, member')) {
      advice.putIfAbsent(r['book_id'] as int, () => {})[r['member'] as String] = r['at'];
    }

    final plays = <int, List<Map<String, Object?>>>{};
    for (final r in await _rows('SELECT * FROM family_plays ORDER BY book_id, id')) {
      plays.putIfAbsent(r['book_id'] as int, () => []).add({for (final c in _playColumns) c: r[c]});
    }

    final infos = {
      for (final r in await _rows('SELECT * FROM family_game_info'))
        r['book_id'] as int: {for (final c in _infoColumns) c: r[c]},
    };

    // Covers first: a published book must never point to a missing cover.
    for (final local in locals.values) {
      final cover = local.shared['cover'] as String?;
      if (cover == null || files.contains('$_coverPrefix$cover')) continue;
      final file = File(me[local.bookId]?['cover_path'] as String? ?? '');
      if (!await file.exists()) continue;
      await dav.put('$_coverPrefix$cover', await file.readAsBytes(), contentType: 'application/octet-stream');
      files.add('$_coverPrefix$cover');
    }

    final parcels = await _sendParcels(files, ownFile);
    final offered = <String, List<int>>{};
    for (final r in await _rows('SELECT name, number FROM family_offered ORDER BY name, number')) {
      offered.putIfAbsent(r['name'] as String, () => []).add(r['number'] as int);
    }
    final sorted = locals.values.toList()..sort((a, b) => a.uid.compareTo(b.uid));
    final bytes = utf8.encode(jsonEncode({
      'format': format,
      'device': deviceId,
      'name': memberName.trim(),
      'books': [
        for (final local in sorted)
          if (me[local.bookId] case final mine?)
            {
              'uid': local.uid,
              'modified': local.modified,
              'shared': local.shared,
              'me': {
                'status': mine['status'],
                'rating': mine['rating'],
                // Only while reading, and in pages: an audiobook counts time.
                if (mine['status'] == ReadingStatus.reading.name && mine['media_type'] == MediaType.reading.name)
                  if (mine['current_page'] case final int page when page > 0) 'page': page,
              },
              'together': ?together[local.bookId],
              'advice': ?advice[local.bookId],
              'pile': ?pile[local.bookId],
              'plays': ?plays[local.bookId],
              'info': ?infos[local.bookId],
            },
      ],
      'series': [
        for (final r in await _rows('SELECT name, total, finished, modified FROM family_series ORDER BY name'))
          {'name': r['name'], 'total': r['total'], 'finished': r['finished'] == 1, 'modified': r['modified']},
      ],
      'follow': [
        for (final r in await _rows('SELECT * FROM family_follow ORDER BY name'))
          {for (final c in _followColumns) c: r[c]},
      ],
      // Ignored by older versions.
      'universes': [
        for (final r in await _rows(FamilyLibrary.sharedUniversesSql))
          {'name': r['name'], 'universe': r['universe'], 'modified': r['modified']},
      ],
      'offered': offered,
      'deleted': {
        for (final r in await _rows('SELECT uid, modified FROM family_deleted ORDER BY uid'))
          r['uid'] as String: r['modified'],
      },
      // Ignored by older versions, which get the record on its day.
      if (parcels.isNotEmpty) 'parcels': parcels,
    }));
    if (sha1.convert(bytes).toString() != publishedHash) {
      await dav.put(ownFile, bytes, contentType: 'application/json');
    }
    final sent = {for (final parcel in parcels) FamilyParcels.fileName(ownFile, parcel['sum'] as String)};
    for (final file in files) {
      if (FamilyParcels.isFileOf(ownFile, file) && !sent.contains(file)) await _tryDelete(file);
    }
    return {for (final local in locals.values) ?local.shared['cover'] as String?};
  }

  // -------------------------------------------------------------- Copies

  /// The content of a shared file, downloaded only when it changed.
  Future<Uint8List?> _read(String file, String? version) async {
    final time = now().millisecondsSinceEpoch;
    if (version != null) {
      final copy = (await _rows('SELECT version, at, data FROM family_copies WHERE name = ?', [file])).firstOrNull;
      if (copy != null && copy['version'] == version) {
        final age = time - (copy['at'] as int);
        if (age >= 0 && age < _copyAge.inMilliseconds) {
          return Uint8List.fromList(gzip.decode(copy['data'] as List<int>));
        }
      }
    }
    final bytes = await dav.get(file);
    if (bytes != null && version != null && !_isDamaged(bytes)) {
      await db.customStatement('INSERT OR REPLACE INTO family_copies (name, version, at, data) VALUES (?, ?, ?, ?)',
          [file, version, time, Uint8List.fromList(gzip.encode(bytes))]);
    }
    return bytes;
  }

  Future<void> _forgetCopies(Set<String> files) async {
    for (final r in await _rows('SELECT name FROM family_copies')) {
      if (!files.contains(r['name'])) {
        await db.customStatement('DELETE FROM family_copies WHERE name = ?', [r['name']]);
      }
    }
  }

  // ---------------------------------------------------------- Last syncs

  /// Tells the others that this phone synced, and learns when they did. In
  /// small files of their own: the big one must only change with the books.
  Future<void> _exchangeSeen(Map<String, String?> versions, String ownFile) async {
    final time = now().millisecondsSinceEpoch;
    final own = ownFile.replaceFirst('openshelf-', 'passage-').replaceFirst('.json', '.txt');
    try {
      final others = <String, int>{};
      for (final file in versions.keys.where(_seenFile.hasMatch)) {
        if (file == own) continue;
        final bytes = await _read(file, versions[file]);
        if (bytes == null) continue;
        try {
          final json = jsonDecode(utf8.decode(bytes)) as Map<String, Object?>;
          if (json['device'] == deviceId) {
            // This phone, under its former name.
            await _tryDelete(file);
          } else {
            others[json['name'] as String] = json['at'] as int;
          }
        } catch (_) {
          // Cut short, or from another version: said again next time.
        }
      }
      await db.transaction(() async {
        await db.customStatement("DELETE FROM family_seen WHERE name <> ''");
        for (final MapEntry(key: name, value: at) in others.entries) {
          await db.customStatement('INSERT OR REPLACE INTO family_seen (name, at) VALUES (?, ?)', [name, at]);
        }
      });
      final last = (await _rows("SELECT at FROM family_seen WHERE name = ''")).firstOrNull?['at'] as int?;
      if (versions.containsKey(own) && last != null && (time - last).abs() < seenEvery.inMilliseconds) return;
      await dav.put(own, utf8.encode(jsonEncode({'device': deviceId, 'name': memberName.trim(), 'at': time})),
          contentType: 'application/octet-stream');
      await db.customStatement("INSERT OR REPLACE INTO family_seen (name, at) VALUES ('', ?)", [time]);
    } on SyncException {
      // Only a piece of information: the books were exchanged.
    }
  }

  // ------------------------------------------------------------ Presents

  /// Sends the content of my presents, and returns how they are announced.
  Future<List<Map<String, Object?>>> _sendParcels(Set<String> files, String ownFile) async {
    final announced = <Map<String, Object?>>[];
    final oldest = now().subtract(FamilyParcels.keep).millisecondsSinceEpoch;
    for (final r in await _rows('SELECT s.*, b.cover_path FROM family_surprises s JOIN books b ON b.id = s.book_id '
        'WHERE s.lifted = 0 OR (s.sum IS NOT NULL AND s.opens > ?) ORDER BY s.uid', [oldest])) {
      var sum = r['sum'] as String?;
      // Once shared, the parcel keeps what it had.
      if (r['lifted'] == 0) {
        final id = r['book_id'] as int;
        final shared = (await _readAllShared(id, true))[id]!;
        final path = r['cover_path'] as String?;
        final cover = path != null && shared['cover'] != null && await File(path).exists()
            ? await File(path).readAsBytes()
            : null;
        final info = (await _rows('SELECT * FROM family_game_info WHERE book_id = ?', [id])).firstOrNull;
        final parcel = FamilyParcels.pack({
          'uid': r['uid'],
          'modified': r['modified'],
          // A cover that cannot be sent would hold the record back.
          'shared': {...shared, if (cover == null) 'cover': null},
          'me': {'status': ReadingStatus.wantToRead.name, 'rating': null},
          if (info != null) 'info': {for (final c in _infoColumns) c: info[c]},
        }, cover);
        final file = FamilyParcels.fileName(ownFile, parcel.sum);
        if (!files.contains(file)) {
          await dav.put(file, parcel.bytes, contentType: 'application/octet-stream');
        }
        if (parcel.sum != sum) {
          sum = parcel.sum;
          await db.customStatement('UPDATE family_surprises SET sum = ? WHERE book_id = ?', [sum, id]);
        }
      }
      announced.add({'uid': r['uid'], 'opens': r['opens'], 'teaser': r['teaser'] == 1, 'sum': sum});
    }
    return announced;
  }

  /// Keeps the presents of the others, holds back the records of those still
  /// wrapped, and lets in those already opened. [certain] when every shared
  /// file was read.
  Future<void> _receiveParcels(List<_RemoteFile> remotes, Set<String> files, String ownFile, Directory directory,
      {required bool certain}) async {
    final known = {for (final r in await _rows('SELECT * FROM family_parcels')) r['uid'] as String: r};
    final announced = <String>{};
    final wrapped = <String>{};
    for (final remote in remotes) {
      final file = fileNameFor(remote.name);
      if (file == ownFile || remote.device == deviceId) continue;
      for (final parcel in remote.parcels) {
        announced.add(parcel.uid);
        final row = known[parcel.uid];
        if (row?['opened'] == 1) {
          await _letIn(remote, remotes, row!, directory);
          continue;
        }
        var data = row?['sum'] == parcel.sum ? row!['data'] as Uint8List? : null;
        final name = FamilyParcels.fileName(file, parcel.sum);
        if (data == null && files.contains(name)) {
          final bytes = await dav.get(name);
          final content = bytes == null ? null : FamilyParcels.unpack(bytes);
          if (content != null && _understood(content.book) != null) data = bytes;
        }
        // The former content is better than none.
        data ??= row?['data'] as Uint8List?;
        await db.customStatement(
            'INSERT OR REPLACE INTO family_parcels (uid, sender, opens, teaser, sum, data, opened) '
            'VALUES (?, ?, ?, ?, ?, ?, 0)',
            [parcel.uid, remote.name, parcel.opens, parcel.teaser ? 1 : 0, parcel.sum, data]);
        if (data != null) wrapped.add(parcel.uid);
      }
    }
    for (final remote in remotes) {
      remote.books.removeWhere((b) => wrapped.contains(b.uid));
    }
    if (!certain) return;
    for (final uid in known.keys) {
      if (!announced.contains(uid)) await db.customStatement('DELETE FROM family_parcels WHERE uid = ?', [uid]);
    }
  }

  /// The record of an opened present, without waiting for the phone that
  /// offered it to share it.
  Future<void> _letIn(_RemoteFile from, List<_RemoteFile> remotes, Map<String, Object?> row, Directory directory) async {
    final uid = row['uid'] as String;
    if (remotes.any((r) => r.books.any((b) => b.uid == uid))) return;
    if ((await _rows('SELECT 1 AS x FROM family_books WHERE uid = ?', [uid])).isNotEmpty) return;
    final content = switch (row['data']) { final Uint8List data => FamilyParcels.unpack(data), _ => null };
    final book = content == null ? null : _understood(content.book);
    if (book == null || book.uid != uid) return;
    if (content?.cover case final bytes?) {
      if (book.shared['cover'] case final String name) {
        final target = File(p.join(directory.path, name));
        if (!await target.exists()) await target.writeAsBytes(bytes, flush: true);
      }
    }
    from.books.add(book);
  }

  static _Remote? _understood(Map<String, Object?> book) {
    try {
      return _parseBook(book);
    } catch (_) {
      return null;
    }
  }

  /// Tidying up must never make a sync fail.
  Future<bool> _tryDelete(String file) async {
    try {
      await dav.delete(file);
      return true;
    } on SyncException {
      return false;
    }
  }

  // ------------------------------------------------------------- Covers

  bool _coverReady(Map<String, Object?> shared, Directory directory) {
    final cover = shared['cover'] as String?;
    return cover == null || File(p.join(directory.path, cover)).existsSync();
  }

  /// Erases the shared covers that no member has used for [coverKeep]. The
  /// delay also protects a cover sent just before the file that uses it.
  Future<void> _cleanCovers(Set<String> files, Set<String> used) async {
    final time = now().millisecondsSinceEpoch;
    final unused = {
      for (final file in files)
        if (file.startsWith(_coverPrefix))
          if (file.substring(_coverPrefix.length) case final name when _coverName.hasMatch(name) && !used.contains(name))
            name,
    };
    final since = {
      for (final r in await _rows('SELECT name, since FROM family_unused_covers')) r['name'] as String: r['since'] as int,
    };
    for (final name in since.keys) {
      if (!unused.contains(name)) await _forgetCover(name);
    }
    var erased = 0;
    for (final name in unused) {
      final from = since[name];
      if (from == null || from > time) {
        await db.customStatement('INSERT OR REPLACE INTO family_unused_covers (name, since) VALUES (?, ?)', [name, time]);
      } else if (time - from >= coverKeep.inMilliseconds) {
        // A few at a time: a sync stays short.
        if (erased == 20 || !await _tryDelete('$_coverPrefix$name')) break;
        await _forgetCover(name);
        erased++;
      }
    }
  }

  Future<void> _forgetCover(String name) =>
      db.customStatement('DELETE FROM family_unused_covers WHERE name = ?', [name]);

  Future<void> _downloadCovers(List<_RemoteFile> remotes, Set<String> files, Directory directory) async {
    final known = {
      for (final r in await _rows('SELECT uid, modified FROM family_books')) r['uid'] as String: r['modified'] as int,
    };
    for (final remote in remotes) {
      for (final book in remote.books) {
        final cover = book.shared['cover'] as String?;
        if (cover == null || book.modified <= (known[book.uid] ?? -1)) continue;
        final target = File(p.join(directory.path, cover));
        if (!files.contains('$_coverPrefix$cover') || await target.exists()) continue;
        final bytes = await dav.get('$_coverPrefix$cover');
        if (bytes == null || bytes.isEmpty) continue;
        // Renamed once complete, so an interrupted write is never used.
        final partial = File('${target.path}.part');
        await partial.writeAsBytes(bytes, flush: true);
        await partial.rename(target.path);
      }
    }
  }

  // ----------------------------------------------------- Local database

  Future<List<Map<String, Object?>>> _rows(String sql, [List<Object> args = const []]) async {
    final rows = await db.customSelect(sql, variables: [for (final a in args) Variable<Object>(a)]).get();
    return [for (final row in rows) row.data];
  }

  /// Detects books added, edited or deleted since the last scan.
  Future<Map<String, _Local>> _scan() async {
    final time = now().millisecondsSinceEpoch;
    final tracked = {for (final r in await _rows('SELECT * FROM family_books')) r['book_id'] as int: r};
    // The other phone may already know it, from its parcel.
    final offered = {
      for (final r in await _rows('SELECT book_id, uid FROM family_surprises WHERE lifted = 1 '
          'AND uid NOT IN (SELECT uid FROM family_books) AND uid NOT IN (SELECT uid FROM family_deleted)'))
        r['book_id'] as int: r['uid'] as String,
    };
    final locals = <String, _Local>{};
    for (final MapEntry(key: bookId, value: shared) in (await _readAllShared()).entries) {
      final row = tracked.remove(bookId);
      final hash = _hash(shared);
      if (row == null) {
        final uid = offered[bookId] ?? randomId();
        await db.customStatement('INSERT INTO family_books (book_id, uid, modified, hash) VALUES (?, ?, ?, ?)',
            [bookId, uid, time, hash]);
        locals[uid] = _Local(uid, bookId, time, shared);
        continue;
      }
      final uid = row['uid'] as String;
      var modified = row['modified'] as int;
      if (row['hash'] != hash) {
        // Always moves forward, even if the phone's clock is behind.
        modified = max(time, modified + 1);
        await db.customStatement(
            'UPDATE family_books SET modified = ?, hash = ? WHERE book_id = ?', [modified, hash, bookId]);
      }
      locals[uid] = _Local(uid, bookId, modified, shared);
    }
    for (final row in tracked.values) {
      await db.customStatement('INSERT OR REPLACE INTO family_deleted (uid, modified) VALUES (?, ?)',
          [row['uid'], max(time, (row['modified'] as int) + 1)]);
      await db.customStatement('DELETE FROM family_books WHERE book_id = ?', [row['book_id']]);
    }
    return locals;
  }

  static String _hash(Map<String, Object?> shared) => sha1.convert(utf8.encode(jsonEncode(shared))).toString();

  Future<Map<String, Object?>> _readShared(int bookId) async => (await _readAllShared(bookId))[bookId]!;

  Future<Map<int, Map<String, Object?>>> _readAllShared([int? bookId, bool private = false]) async {
    final args = [?bookId];
    final tags = <int, List<Map<String, Object?>>>{};
    for (final r in await _rows(
        'SELECT bt.book_id, t.name, t.type, t.color, bt.collection_number FROM book_tags bt '
        'JOIN tags t ON t.id = bt.tag_id ${bookId == null ? '' : 'WHERE bt.book_id = ? '}'
        'ORDER BY bt.book_id, t.type, t.name, t.id',
        args)) {
      // Only means something on this phone.
      if (private && FamilyLibrary.sameLabel(r['name'] as String, FamilyLibrary.privateCategory)) continue;
      tags.putIfAbsent(r['book_id'] as int, () => []).add({
        'name': r['name'], 'type': r['type'], 'color': r['color'], 'number': r['collection_number'],
      });
    }
    final log = <int, List<Map<String, Object?>>>{};
    for (final r in await _rows(
        'SELECT book_id, event_type, person_name, date, notes FROM ownership_log '
        '${bookId == null ? '' : 'WHERE book_id = ? '}ORDER BY book_id, date, id',
        args)) {
      log.putIfAbsent(r['book_id'] as int, () => []).add({
        'event': r['event_type'], 'person': r['person_name'], 'date': r['date'], 'notes': r['notes'],
      });
    }
    final games = {
      for (final r in await _rows(
          'SELECT * FROM family_games${bookId == null ? '' : ' WHERE book_id = ?'}', args))
        r['book_id'] as int: r,
    };
    final result = <int, Map<String, Object?>>{};
    for (final r in await _rows(
        'SELECT b.id, ${columns.map((c) => 'b.$c').join(', ')}, b.cover_path, b.created_at, '
        'c.name AS collection, i.name AS imprint FROM books b '
        'LEFT JOIN tags c ON c.id = b.collection_id LEFT JOIN tags i ON i.id = b.imprint_id'
        ' WHERE ${private ? '1' : FamilyLibrary.notPrivateSql('b')}${bookId == null ? '' : ' AND b.id = ?'}',
        args)) {
      final id = r['id'] as int;
      final cover = r['cover_path'] == null ? null : p.basename(r['cover_path'] as String);
      result[id] = {
        for (final c in columns) c: r[c],
        'cover': cover != null && _coverName.hasMatch(cover) ? cover : null,
        'created_at': r['created_at'],
        'collection': r['collection'],
        'imprint': r['imprint'],
        'tags': tags[id] ?? const [],
        'log': log[id] ?? const [],
        // Only present on games, so older entries keep the same fingerprint.
        if (games[id] case final game?) 'game': {for (final c in gameColumns) c: game[c]},
      };
    }
    return result;
  }

  static String _isbn(Object? value) => '${value ?? ''}'.replaceAll(RegExp(r'[^0-9Xx]'), '').toUpperCase();

  static bool _sameBook(Map<String, Object?> a, Map<String, Object?> b) {
    // One copy in each house, or on paper and on the e-reader, are two books.
    String home(Map<String, Object?> m) => (m['tags'] as List)
        .map((t) => '${(t as Map<String, Object?>)['name']}'.trim().toLowerCase())
        .firstWhere(FamilyLibrary.isHome, orElse: () => FamilyLibrary.mainHome.toLowerCase());
    bool digital(Map<String, Object?> m) => m['book_format'] == BookFormat.digital.name;
    if (home(a) != home(b) || digital(a) != digital(b)) return false;
    final isbnA = _isbn(a['isbn']), isbnB = _isbn(b['isbn']);
    if (isbnA.isNotEmpty && isbnB.isNotEmpty) return isbnA == isbnB;
    String key(Map<String, Object?> m) => '${m['title']}\n${m['author']}'.toLowerCase().trim();
    return key(a) == key(b);
  }

  Future<int> _tagId(String name, String type, String? color) async {
    final found = await _rows('SELECT id FROM tags WHERE name = ? AND type = ? LIMIT 1', [name, type]);
    if (found.isNotEmpty) return found.first['id'] as int;
    await db.customStatement('INSERT INTO tags (name, type, color) VALUES (?, ?, ?)', [name, type, color]);
    return _lastId();
  }

  Future<int> _lastId() async => (await _rows('SELECT last_insert_rowid() AS id')).first['id'] as int;

  /// Writes the shared part of [book]; creates it when [bookId] is null.
  /// [restore] also brings back this member's own status and rating.
  Future<int> _apply(_Remote book, int? bookId, Directory directory, List<String> replacedCovers,
      {required bool restore}) async {
    final shared = book.shared;
    final collection = shared['collection'] as String?;
    final imprint = shared['imprint'] as String?;
    final values = <String, Object?>{
      for (final c in columns) c: shared[c],
      'collection_id': collection == null ? null : await _tagId(collection, 'collection', null),
      'imprint_id': imprint == null ? null : await _tagId(imprint, 'imprint', null),
      'created_at': shared['created_at'],
    };
    final cover = shared['cover'] as String?;
    final newPath = cover == null ? null : p.join(directory.path, cover);
    final int id;
    if (bookId == null) {
      values['cover_path'] = newPath;
      values['status'] = restore ? book.status : ReadingStatus.wantToRead.name;
      values['rating'] = restore ? book.rating : null;
      await db.customStatement(
          'INSERT INTO books (${values.keys.join(', ')}) VALUES (${List.filled(values.length, '?').join(', ')})',
          values.values.toList());
      id = await _lastId();
    } else {
      id = bookId;
      final oldPath = (await _rows('SELECT cover_path FROM books WHERE id = ?', [id])).first['cover_path'] as String?;
      final oldName = oldPath == null ? null : p.basename(oldPath);
      // A local cover that cannot be shared is kept rather than erased.
      final keep = oldName == cover || (cover == null && oldName != null && !_coverName.hasMatch(oldName));
      if (!keep) {
        values['cover_path'] = newPath;
        if (oldPath != null) replacedCovers.add(oldPath);
      }
      await db.customStatement(
          'UPDATE books SET ${values.keys.map((k) => '$k = ?').join(', ')} WHERE id = ?', [...values.values, id]);
      await db.customStatement('DELETE FROM book_tags WHERE book_id = ?', [id]);
      await db.customStatement('DELETE FROM ownership_log WHERE book_id = ?', [id]);
    }
    // Absent when written by an older version: the details are then kept.
    if (shared['game'] case final Map<String, Object?> game) {
      await db.customStatement(
          'INSERT OR REPLACE INTO family_games (book_id, ${gameColumns.join(', ')}) VALUES (?, ?, ?, ?, ?)',
          [id, for (final c in gameColumns) game[c]]);
    }
    for (final tag in (shared['tags'] as List).cast<Map<String, Object?>>()) {
      final tagId = await _tagId(tag['name'] as String, tag['type'] as String, tag['color'] as String?);
      await db.customStatement('INSERT OR IGNORE INTO book_tags (book_id, tag_id, collection_number) VALUES (?, ?, ?)',
          [id, tagId, tag['number']]);
    }
    for (final event in (shared['log'] as List).cast<Map<String, Object?>>()) {
      await db.customStatement(
          'INSERT INTO ownership_log (book_id, event_type, person_name, date, notes) VALUES (?, ?, ?, ?, ?)',
          [id, event['event'], event['person'], event['date'], event['notes']]);
    }
    return id;
  }

  // ----------------------------------------------------- Reading a file

  /// Not JSON at all: the upload was interrupted. A complete file that cannot
  /// be understood comes from another version, and is left alone.
  static bool _isDamaged(List<int> bytes) {
    try {
      jsonDecode(utf8.decode(bytes));
      return false;
    } on FormatException {
      return true;
    }
  }

  /// Checks everything before it reaches the database: one unexpected value
  /// in an enum column would prevent the whole library from loading.
  static _RemoteFile _parse(List<int> bytes, String file) {
    try {
      final root = jsonDecode(utf8.decode(bytes)) as Map<String, Object?>;
      if (root['format'] != format) throw const FormatException('unknown format');
      return _RemoteFile(
        root['name'] as String,
        root['device'] as String,
        [for (final b in root['books'] as List) _parseBook(b as Map<String, Object?>)],
        (root['deleted'] as Map<String, Object?>).map((k, v) => MapEntry(k, v as int)),
        [
          // Absent from files written by the first version.
          for (final s in (root['series'] as List? ?? const []).cast<Map<String, Object?>>())
            _RemoteSeries(s['name'] as String, s['total'] as int?, s['finished'] as bool, s['modified'] as int),
        ],
        [
          for (final f in (root['follow'] as List? ?? const []).cast<Map<String, Object?>>())
            {
              'name': f['name'] as String,
              'seen': f['seen'] as int,
              'checked': f['checked'] as int?,
              'published': f['published'] as int?,
              'source': f['source'] as String,
              'stopped': f['stopped'] as int,
              'modified': f['modified'] as int,
            },
        ],
        [
          for (final u in (root['universes'] as List? ?? const []).cast<Map<String, Object?>>())
            {'name': u['name'] as String, 'universe': u['universe'] as String?, 'modified': u['modified'] as int},
        ],
        (root['offered'] as Map<String, Object?>? ?? const {}).map((k, v) => MapEntry(k, (v as List).cast<int>().toList())),
        [
          for (final a in (root['parcels'] as List? ?? const []).cast<Map<String, Object?>>())
            (uid: a['uid'] as String, opens: a['opens'] as int, teaser: a['teaser'] as bool, sum: a['sum'] as String),
        ],
      );
    } catch (e) {
      throw SyncException(SyncProblem.badFile, '$file: $e');
    }
  }

  static _Remote _parseBook(Map<String, Object?> json) {
    final raw = json['shared'] as Map<String, Object?>;
    final me = json['me'] as Map<String, Object?>;
    T oneOf<T extends Object?>(T value, List<Enum> values) {
      if (value != null && !values.any((v) => v.name == value)) throw FormatException('unknown value: $value');
      return value;
    }

    final shared = <String, Object?>{
      for (final c in columns) c: _intColumns.contains(c) ? raw[c] as int? : raw[c] as String?,
      'cover': raw['cover'] as String?,
      'created_at': raw['created_at'],
      'collection': raw['collection'] as String?,
      'imprint': raw['imprint'] as String?,
      'tags': [
        for (final t in (raw['tags'] as List).cast<Map<String, Object?>>())
          <String, Object?>{
            'name': t['name'] as String,
            'type': oneOf(t['type'] as String, TagType.values),
            'color': t['color'] as String?,
            'number': t['number'] as int?,
          },
      ],
      'log': [
        for (final e in (raw['log'] as List).cast<Map<String, Object?>>())
          <String, Object?>{
            'event': oneOf(e['event'] as String, OwnershipStatus.values),
            'person': e['person'] as String?,
            'date': e['date'] as Object,
            'notes': e['notes'] as String?,
          },
      ],
    };
    if (raw['game'] case final Map<String, Object?> game) {
      shared['game'] = <String, Object?>{for (final c in gameColumns) c: game[c] as int?};
    }
    if (shared['title'] == null || shared['author'] == null || shared['copies'] == null ||
        shared['media_type'] == null || shared['created_at'] == null) {
      throw const FormatException('missing value');
    }
    oneOf(shared['media_type'], MediaType.values);
    oneOf(shared['ownership_status'], OwnershipStatus.values);
    final cover = shared['cover'] as String?;
    if (cover != null && !_coverName.hasMatch(cover)) throw const FormatException('cover name');
    // Absent unless marked, and from files written by older versions.
    final together = json['together'] as Map<String, Object?>?;
    final advice = json['advice'] as Map<String, Object?>?;
    final pile = json['pile'] as Map<String, Object?>?;
    return _Remote(json['uid'] as String, json['modified'] as int, shared,
        oneOf(me['status'] as String, ReadingStatus.values), me['rating'] as num?, me['page'] as int?,
        together == null ? null : (together['at'] as int?, together['marked'] as int),
        {for (final MapEntry(:key, :value) in (advice ?? const {}).entries) key: value as int},
        pile == null ? null : (pile['at'] as int, pile['by'] as String),
        [
          for (final p in (json['plays'] as List? ?? const []).cast<Map<String, Object?>>())
            {
              'id': p['id'] as String,
              'at': p['at'] as int,
              'players': p['players'] as String,
              'winners': p['winners'] as String,
              'note': p['note'] as String,
              'modified': p['modified'] as int,
              'active': p['active'] as int,
            },
        ],
        switch (json['info']) {
          final Map<String, Object?> info => {
              'modes': info['modes'] as String?,
              'weight': (info['weight'] as num?)?.toDouble(),
              'best': info['best'] as String?,
              'kinds': info['kinds'] as String?,
              'bgg_id': info['bgg_id'] as int?,
              'modified': info['modified'] as int,
            },
          _ => null,
        });
  }
}
