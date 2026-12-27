import 'dart:convert';
import 'dart:math';

import 'package:drift/drift.dart';

import '../utils/text_fold.dart';
import 'cover_service.dart';
import 'database.dart';
import 'family_library.dart';
import 'ignored_books.dart';

/// A deleted book or game that can still be taken back.
class TrashedBook {
  final int bookId;
  final String title;
  final String author;
  final DateTime deletedAt;

  /// Who deleted it, when it was on another phone.
  final String? deletedBy;
  const TrashedBook(this.bookId, this.title, this.author, this.deletedAt, this.deletedBy);

  int daysLeft(DateTime now) => max(0, FamilyTrash.keep.inDays - now.difference(deletedAt).inDays);
}

/// Keeps deleted books for a while, with everything written about them. The
/// number of a book is never used again, so the tables that only point to it
/// (players of a game, reading pile…) are still right once it is back.
class FamilyTrash {
  static const keep = Duration(days: 30);

  /// Tables whose rows are erased with the book.
  static const _linked = ['ownership_log', 'read_history', 'reading_log', 'audiobook_info'];

  static Future<void> _create(AppDatabase db) => db.customStatement('CREATE TABLE IF NOT EXISTS family_trash '
      '(book_id INTEGER PRIMARY KEY, title TEXT NOT NULL, author TEXT NOT NULL, cover TEXT, at INTEGER NOT NULL, '
      'uid TEXT, origin TEXT, data TEXT NOT NULL)');

  static Future<List<Map<String, Object?>>> _rows(AppDatabase db, String sql, [List<Object> args = const []]) async => [
        for (final row in await db.customSelect(sql, variables: [for (final a in args) Variable<Object>(a)]).get())
          row.data,
      ];

  /// Called before a book is deleted. [uid] is its shared identifier when the
  /// sync already forgot it, [origin] the member who deleted it.
  static Future<void> put(AppDatabase db, int bookId, {String? uid, String? origin, DateTime? at}) async {
    await FamilyLibrary.createTables(db);
    await _create(db);
    final book = (await _rows(db, 'SELECT * FROM books WHERE id = ?', [bookId])).firstOrNull;
    if (book == null) return;
    Future<String?> tagName(Object? id) async => id == null
        ? null
        : (await _rows(db, 'SELECT name FROM tags WHERE id = ?', [id])).firstOrNull?['name'] as String?;
    final data = {
      'book': book,
      'collection': await tagName(book['collection_id']),
      'imprint': await tagName(book['imprint_id']),
      'tags': await _rows(
          db,
          'SELECT t.name, t.type, t.color, bt.collection_number AS number FROM book_tags bt '
          'JOIN tags t ON t.id = bt.tag_id WHERE bt.book_id = ?',
          [bookId]),
      for (final table in _linked) table: await _rows(db, 'SELECT * FROM $table WHERE book_id = ?', [bookId]),
    };
    final shared = uid ?? (await _rows(db, 'SELECT uid FROM family_books WHERE book_id = ?', [bookId])).firstOrNull?['uid'];
    await db.customStatement(
        'INSERT OR REPLACE INTO family_trash (book_id, title, author, cover, at, uid, origin, data) '
        'VALUES (?, ?, ?, ?, ?, ?, ?, ?)',
        [
          bookId, book['title'], book['author'], book['cover_path'], (at ?? DateTime.now()).millisecondsSinceEpoch,
          shared, origin, jsonEncode(data),
        ]);
  }

  /// The most recent first.
  static Future<List<TrashedBook>> all(AppDatabase db) async {
    await _create(db);
    return [
      for (final row in await _rows(db, 'SELECT book_id, title, author, at, origin FROM family_trash ORDER BY at DESC, book_id'))
        TrashedBook(row['book_id'] as int, row['title'] as String, row['author'] as String,
            DateTime.fromMillisecondsSinceEpoch(row['at'] as int), row['origin'] as String?),
    ];
  }

  /// Volumes thrown away, by folded name of the series.
  static Future<Map<String, Set<int>>> volumes(AppDatabase db) async {
    await _create(db);
    final result = <String, Set<int>>{};
    for (final row in await _rows(db, 'SELECT data FROM family_trash')) {
      final book = (jsonDecode(row['data'] as String) as Map<String, Object?>)['book'] as Map<String, Object?>;
      if ((book['collection_name'], book['collection_number']) case (final String name, final int number)) {
        result.putIfAbsent(foldText(name), () => {}).add(number);
      }
    }
    return result;
  }

  /// Whether a cover belongs to a deleted book that can still come back.
  static Future<bool> usesCover(AppDatabase db, String path) async {
    await _create(db);
    return (await _rows(db, 'SELECT 1 AS x FROM family_trash WHERE cover = ? LIMIT 1', [path])).isNotEmpty;
  }

  /// Puts a book back as it was, here and, at the next sync, on the other
  /// phones. Returns false when it is no longer in the trash.
  static Future<bool> restore(AppDatabase db, int bookId, {DateTime Function() now = DateTime.now}) async {
    await FamilyLibrary.createTables(db);
    await _create(db);
    await db.customStatement('CREATE TABLE IF NOT EXISTS family_deleted (uid TEXT PRIMARY KEY, modified INTEGER NOT NULL)');
    final done = await db.transaction(() async {
      final row = (await _rows(db, 'SELECT * FROM family_trash WHERE book_id = ?', [bookId])).firstOrNull;
      if (row == null) return false;
      await _insert(db, row);
      final uid = row['uid'] as String?;
      if (uid != null && (await _rows(db, 'SELECT 1 AS x FROM family_books WHERE uid = ?', [uid])).isEmpty) {
        // Newer than the deletion, so that it wins everywhere.
        final removed = (await _rows(db, 'SELECT modified FROM family_deleted WHERE uid = ?', [uid])).firstOrNull;
        final modified = max(now().millisecondsSinceEpoch, ((removed?['modified'] as int?) ?? -1) + 1);
        await db.customStatement('INSERT OR REPLACE INTO family_books (book_id, uid, modified, hash) VALUES (?, ?, ?, ?)',
            [bookId, uid, modified, '']);
        await db.customStatement('DELETE FROM family_deleted WHERE uid = ?', [uid]);
      }
      return true;
    });
    _notify(db);
    return done;
  }

  /// A book that comes back from another phone finds its readings and notes
  /// again. Returns its number, or null when it is not in the trash.
  static Future<int?> revive(AppDatabase db, String uid) async {
    await _create(db);
    final row = (await _rows(db, 'SELECT * FROM family_trash WHERE uid = ?', [uid])).firstOrNull;
    if (row == null) return null;
    await _insert(db, row);
    return row['book_id'] as int;
  }

  static Future<void> _insert(AppDatabase db, Map<String, Object?> row) async {
    final bookId = row['book_id'] as int;
    final data = jsonDecode(row['data'] as String) as Map<String, Object?>;

    // A newer version of the app may have other columns.
    Future<void> insert(String table, Map<String, Object?> values) async {
      final known = {for (final c in await _rows(db, 'PRAGMA table_info($table)')) c['name'] as String};
      final kept = {for (final MapEntry(:key, :value) in values.entries) if (known.contains(key)) key: value};
      await db.customStatement(
          'INSERT INTO $table (${kept.keys.join(', ')}) VALUES (${List.filled(kept.length, '?').join(', ')})',
          kept.values.toList());
    }

    Future<int?> tag(String? name, TagType type, {String? color}) async {
      if (name == null) return null;
      final id = await db.tagDao.getOrCreateTag(name, type);
      if (color != null) {
        await db.customStatement('UPDATE tags SET color = ? WHERE id = ? AND color IS NULL', [color, id]);
      }
      return id;
    }

    final book = Map<String, Object?>.of(data['book'] as Map<String, Object?>);
    book['collection_id'] = await tag(data['collection'] as String?, TagType.collection);
    book['imprint_id'] = await tag(data['imprint'] as String?, TagType.imprint);
    await insert('books', book);
    for (final t in (data['tags'] as List).cast<Map<String, Object?>>()) {
      final id = await tag(t['name'] as String, TagType.values.byName(t['type'] as String), color: t['color'] as String?);
      await db.customStatement('INSERT OR IGNORE INTO book_tags (book_id, tag_id, collection_number) VALUES (?, ?, ?)',
          [bookId, id, t['number']]);
    }
    for (final table in _linked) {
      for (final entry in (data[table] as List? ?? const []).cast<Map<String, Object?>>()) {
        await insert(table, Map.of(entry)..remove('id'));
      }
    }
    await db.customStatement('DELETE FROM family_trash WHERE book_id = ?', [bookId]);
    await IgnoredBooks.forget(db,
        title: book['title'] as String, author: book['author'] as String, isbn: book['isbn'] as String?);
  }

  static void _notify(AppDatabase db) => db.notifyUpdates({
        TableUpdate.onTable(db.books),
        TableUpdate.onTable(db.tags),
        TableUpdate.onTable(db.bookTags),
        TableUpdate.onTable(db.ownershipLog),
        TableUpdate.onTable(db.readHistory),
        TableUpdate.onTable(db.readingLog),
      });

  /// Forgets for good what was deleted before [before], or everything.
  static Future<int> empty(AppDatabase db, {DateTime? before}) async {
    await _create(db);
    final limit = before?.millisecondsSinceEpoch;
    final rows = await _rows(db, 'SELECT book_id, cover FROM family_trash${limit == null ? '' : ' WHERE at < ?'}', [?limit]);
    for (final row in rows) {
      await db.customStatement('DELETE FROM family_trash WHERE book_id = ?', [row['book_id']]);
    }
    await CoverService.deleteUnreferencedCovers(db, [for (final row in rows) row['cover'] as String?]);
    return rows.length;
  }
}
