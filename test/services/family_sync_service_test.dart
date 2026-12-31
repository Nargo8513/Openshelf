import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:openshelf/services/database.dart';
import 'package:openshelf/services/family_library.dart';
import 'package:openshelf/services/family_parcels.dart';
import 'package:openshelf/services/family_sync_service.dart';
import 'package:openshelf/services/family_trash.dart';
import 'package:openshelf/services/series_check_service.dart';
import 'package:openshelf/services/series_watch_service.dart';
import 'package:openshelf/services/webdav_client.dart';
import 'package:path/path.dart' as p;

/// Minimal WebDAV folder kept in memory.
class FakeDav {
  final files = <String, List<int>>{};

  /// Uploads, without the small files that only say who synced and when.
  int puts = 0;
  final gets = <String>[];

  /// Says nothing about versions, like a server without entity tags.
  bool silent = false;
  final _versions = <String, int>{};

  Set<String> get lists => {for (final name in files.keys) if (!name.startsWith('passage-')) name};
  int? failWith;

  WebDavClient client() => WebDavClient(
        Uri.parse('https://123.connect.kdrive.infomaniak.com/Common documents/Livres'),
        user: 'a@b.ch',
        password: 'secret',
        client: MockClient((request) async {
          expect(request.headers['Authorization'], 'Basic ${base64Encode(utf8.encode('a@b.ch:secret'))}');
          if (failWith case final code?) return http.Response('', code);
          final segments = request.url.pathSegments;
          expect(segments.take(2), ['Common documents', 'Livres']);
          switch (request.method) {
            case 'PROPFIND':
              final hrefs = ['', ...files.keys].map((n) =>
                  '<D:response><D:href>/Common%20documents/Livres/${Uri.encodeComponent(n)}</D:href>'
                  '${silent ? '' : '<D:propstat><D:prop><D:getetag>&quot;${_versions[n]}-${files[n].hashCode}&quot;</D:getetag>'
                      '</D:prop></D:propstat>'}</D:response>');
              return http.Response('<D:multistatus xmlns:D="DAV:">${hrefs.join()}</D:multistatus>', 207);
            case 'GET':
              gets.add(segments.last);
              final bytes = files[segments.last];
              return bytes == null ? http.Response('', 404) : http.Response.bytes(bytes, 200);
            case 'PUT':
              if (!segments.last.startsWith('passage-')) puts++;
              _versions.update(segments.last, (v) => v + 1, ifAbsent: () => 1);
              files[segments.last] = request.bodyBytes;
              return http.Response('', 201);
            case 'DELETE':
              return http.Response('', files.remove(segments.last) == null ? 404 : 204);
          }
          return http.Response('', 405);
        }),
      );
}

void main() {
  late FakeDav dav;
  late Directory root;
  var clock = DateTime(2026, 1, 1);

  late AppDatabase dadDb, sonDb;

  setUp(() async {
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
    dav = FakeDav();
    root = await Directory.systemTemp.createTemp('family_sync');
    for (final n in ['Papa', 'Fils', 'Other']) {
      await Directory(p.join(root.path, n)).create();
    }
    dadDb = AppDatabase(NativeDatabase.memory());
    sonDb = AppDatabase(NativeDatabase.memory());
  });

  tearDown(() async {
    await dadDb.close();
    await sonDb.close();
    await root.delete(recursive: true);
  });

  Future<FamilySyncResult> sync(AppDatabase db, String name, {String? device, bool acceptDeletions = false}) {
    clock = clock.add(const Duration(minutes: 1));
    return FamilySyncService(
      db: db,
      dav: dav.client(),
      memberName: name,
      deviceId: device ?? 'device-$name',
      coverDirectory: () async => Directory(p.join(root.path, name)),
      now: () => clock,
    ).run(acceptDeletions: acceptDeletions);
  }

  Future<void> dad() => sync(dadDb, 'Papa');
  Future<void> son() => sync(sonDb, 'Fils');
  Future<int> add(AppDatabase db, String title, {String? isbn, ReadingStatus status = ReadingStatus.wantToRead, double? rating}) =>
      db.bookDao.insertBook(BooksCompanion.insert(
          title: title, author: 'Auteur', status: status, isbn: Value(isbn), rating: Value(rating)));
  Future<List<Book>> all(AppDatabase db) => (db.select(db.books)..orderBy([(b) => OrderingTerm(expression: b.title)])).get();

  test('a book travels with its tags, collection, loan and cover, but not personal data', () async {
    final id = await add(dadDb, 'Le Petit Prince', isbn: '9782070612758', status: ReadingStatus.read, rating: 4.5);
    final cover = File(p.join(root.path, 'Papa', 'cover_1_2.jpg'));
    await cover.writeAsBytes([1, 2, 3]);
    final collection = await dadDb.tagDao.getOrCreateCollection('Folio');
    final games = await dadDb.tagDao.getOrCreateCategory('Jeux');
    await (dadDb.update(dadDb.books)..where((b) => b.id.equals(id))).write(BooksCompanion(
        coverPath: Value(cover.path), collectionId: Value(collection), notes: const Value('privé'), currentPage: const Value(12)));
    await dadDb.tagDao.setBookTags(id, [games], collections: [(collection, 3)]);
    await dadDb.ownershipDao.insertEvent(OwnershipLogCompanion.insert(
        bookId: id, eventType: OwnershipStatus.borrowed, personName: const Value('Grand-maman'), date: DateTime(2026, 1, 1)));

    await dad();
    await son();

    final book = (await all(sonDb)).single;
    expect((book.title, book.isbn, book.status, book.rating, book.notes, book.currentPage),
        ('Le Petit Prince', '9782070612758', ReadingStatus.wantToRead, null, null, null));
    expect(await File(book.coverPath!).readAsBytes(), [1, 2, 3]);
    expect(p.dirname(book.coverPath!), p.join(root.path, 'Fils'));
    final links = await sonDb.select(sonDb.bookTags).get();
    expect(links.map((l) => l.collectionNumber).toSet(), {null, 3});
    expect((await sonDb.tagDao.getTagsByIds([book.collectionId!])).single.name, 'Folio');
    final loan = (await sonDb.ownershipDao.watchLogForBook(book.id).first).single;
    expect((loan.personName, loan.date), ('Grand-maman', DateTime(2026, 1, 1)));

    final opinion = (await FamilySyncService.opinionsFor(sonDb, book.id)).single;
    expect((opinion.name, opinion.status, opinion.rating), ('Papa', ReadingStatus.read, 4.5));
    expect(utf8.decode(dav.files['openshelf-papa.json']!), isNot(contains('privé')));
  });

  test('nothing is sent again when nothing changed', () async {
    await add(dadDb, 'A');
    for (var i = 0; i < 3; i++) {
      await dad();
      await son();
    }
    final puts = dav.puts;
    await dad();
    await son();
    expect(dav.puts, puts);
  });

  test('the most recent edit wins and personal status is kept', () async {
    await add(dadDb, 'A');
    await dad();
    await son();
    await (sonDb.update(sonDb.books)).write(const BooksCompanion(status: Value(ReadingStatus.read), rating: Value(5)));
    await (dadDb.update(dadDb.books)).write(const BooksCompanion(title: Value('Papa')));
    await sync(dadDb, 'Papa');
    await (sonDb.update(sonDb.books)).write(const BooksCompanion(title: Value('Fils')));
    await son();
    await dad();
    final (d, s) = ((await all(dadDb)).single, (await all(sonDb)).single);
    expect((d.title, s.title), ('Fils', 'Fils'));
    expect((d.status, s.status, s.rating), (ReadingStatus.wantToRead, ReadingStatus.read, 5));
    expect((await FamilySyncService.opinionsFor(dadDb, d.id)).single.rating, 5);
  });

  test('the same book added on both phones stays single', () async {
    await add(dadDb, 'Le petit prince', isbn: '978-2-07-061275-8');
    await add(sonDb, 'Le Petit Prince', isbn: '9782070612758');
    for (var i = 0; i < 3; i++) {
      await dad();
      await son();
    }
    expect((await all(dadDb)).length, 1);
    expect((await all(sonDb)).length, 1);
    final uids = [
      for (final db in [dadDb, sonDb]) (await db.customSelect('SELECT uid FROM family_books').getSingle()).data['uid'],
    ];
    expect(uids[0], uids[1]);
  });

  test('two copies on one phone give two copies on the other', () async {
    await add(dadDb, 'A', isbn: '9782070612758');
    await add(dadDb, 'A', isbn: '9782070612758');
    await dad();
    await son();
    await dad();
    expect((await all(sonDb)).length, 2);
    expect((await all(dadDb)).length, 2);
  });

  test('a deletion is shared and does not come back', () async {
    final id = await add(dadDb, 'A');
    await add(dadDb, 'B');
    await dad();
    await son();
    await dadDb.bookDao.deleteBook(id, pruneEnabled: false);
    for (var i = 0; i < 2; i++) {
      await dad();
      await son();
    }
    expect((await all(dadDb)).map((b) => b.title), ['B']);
    expect((await all(sonDb)).map((b) => b.title), ['B']);
  });

  test('a book deleted then added again keeps the reading of the other phone', () async {
    final id = await add(dadDb, 'A', isbn: '9782070612758');
    await dad();
    await son();
    final library = FamilyLibrary(sonDb, now: () => clock);
    await library.setRead((await all(sonDb)).single.id, true);
    await dadDb.bookDao.deleteBook(id, pruneEnabled: false);
    await add(dadDb, 'A', isbn: '9782070612758');
    for (var i = 0; i < 2; i++) {
      await dad();
      await son();
    }
    expect((await all(sonDb)).single.status, ReadingStatus.read);
    expect((await all(dadDb)).single.status, ReadingStatus.wantToRead);
  });

  test('a book edited after the other phone deleted it is kept', () async {
    final id = await add(dadDb, 'A');
    await dad();
    await son();
    await dadDb.bookDao.deleteBook(id, pruneEnabled: false);
    await dad();
    await (sonDb.update(sonDb.books)).write(const BooksCompanion(title: Value('A2')));
    await son();
    await dad();
    expect((await all(sonDb)).single.title, 'A2');
    expect((await all(dadDb)).single.title, 'A2');
  });

  test('taking a book back from the trash brings it back on both phones, readings included', () async {
    final id = await add(dadDb, 'A', isbn: '9782070612758', status: ReadingStatus.read, rating: 4);
    final series = await dadDb.tagDao.getOrCreateCollection('Cycle');
    await dadDb.tagDao.setBookTags(id, const [], collections: [(series, 2)]);
    await dad();
    await son();
    final sonId = (await all(sonDb)).single.id;
    await FamilyLibrary(sonDb, now: () => clock).setRead(sonId, true, at: DateTime(2025, 5, 5));
    await son();
    await dadDb.bookDao.deleteBook(id, pruneEnabled: false);
    await dad();
    await son();
    expect(await all(sonDb), isEmpty);
    expect(await dadDb.tagDao.getTagsByType(TagType.collection), isEmpty);
    final there = (await FamilyTrash.all(sonDb)).single;
    expect((there.title, there.deletedBy), ('A', 'Papa'));

    expect(await FamilyTrash.restore(dadDb, id, now: () => clock), isTrue);
    for (var i = 0; i < 2; i++) {
      await dad();
      await son();
    }
    final here = (await all(dadDb)).single;
    expect((here.id, here.status, here.rating), (id, ReadingStatus.read, 4.0));
    final back = (await all(sonDb)).single;
    expect((back.id, back.status, back.finishedAt), (sonId, ReadingStatus.read, DateTime(2025, 5, 5)));
    expect((await sonDb.readHistoryDao.getHistoryForBook(sonId)).length, 1);
    expect((await FamilyLibrary(sonDb).load()).series.single.volumes.keys, [2]);
    expect(await FamilyTrash.all(dadDb), isEmpty);
    expect(await FamilyTrash.all(sonDb), isEmpty);
  });

  test('a book taken back before any sync changes nothing for the others', () async {
    final id = await add(dadDb, 'A');
    await dad();
    await son();
    await dadDb.bookDao.deleteBook(id, pruneEnabled: false);
    await FamilyTrash.restore(dadDb, id, now: () => clock);
    await dad();
    await son();
    expect((await all(dadDb)).single.id, id);
    expect((await all(sonDb)).length, 1);
  });

  test('many deletions need a confirmation', () async {
    for (var i = 0; i < 8; i++) {
      await add(dadDb, 'Livre $i');
    }
    await dad();
    await son();
    await dadDb.delete(dadDb.books).go();
    await dad();
    await expectLater(son(), throwsA(isA<SyncException>().having((e) => e.problem, 'problem', SyncProblem.manyDeletions)));
    expect((await all(sonDb)).length, 8);
    await sync(sonDb, 'Fils', acceptDeletions: true);
    expect(await all(sonDb), isEmpty);
  });

  test('a reinstalled phone gets its books, status and rating back', () async {
    await add(dadDb, 'A', status: ReadingStatus.read, rating: 4);
    await dad();
    final fresh = AppDatabase(NativeDatabase.memory());
    addTearDown(fresh.close);
    await sync(fresh, 'Papa', device: 'new-phone');
    final book = (await all(fresh)).single;
    expect((book.title, book.status, book.rating), ('A', ReadingStatus.read, 4));
    expect(await FamilySyncService.opinionsFor(fresh, book.id), isEmpty);
    // The old phone must not overwrite the file any more.
    await expectLater(dad(), throwsA(isA<SyncException>().having((e) => e.problem, 'problem', SyncProblem.nameTaken)));
  });

  test('a missing cover postpones the book instead of losing the cover', () async {
    final cover = File(p.join(root.path, 'Papa', 'cover_1_2.jpg'));
    await cover.writeAsBytes([1]);
    final id = await add(dadDb, 'A');
    await (dadDb.update(dadDb.books)..where((b) => b.id.equals(id))).write(BooksCompanion(coverPath: Value(cover.path)));
    await dad();
    final saved = dav.files.remove('openshelf-cover-cover_1_2.jpg')!;
    expect((await sync(sonDb, 'Fils')).postponed, 1);
    expect(await all(sonDb), isEmpty);
    dav.files['openshelf-cover-cover_1_2.jpg'] = saved;
    expect((await sync(sonDb, 'Fils')).received, 1);
  });

  test('invalid files and refused access change nothing', () async {
    await add(dadDb, 'A');
    await dad();
    final text = utf8.decode(dav.files['openshelf-papa.json']!);
    dav.files['openshelf-papa.json'] = utf8.encode(text.replaceFirst('"media_type":"reading"', '"media_type":"hologram"'));
    await expectLater(son(), throwsA(isA<SyncException>().having((e) => e.problem, 'problem', SyncProblem.badFile)));
    dav.failWith = 401;
    await expectLater(son(), throwsA(isA<SyncException>().having((e) => e.problem, 'problem', SyncProblem.credentials)));
    expect(await all(sonDb), isEmpty);
  });

  test('a file cut short is written again by its phone, and blocks nobody', () async {
    await add(dadDb, 'A', status: ReadingStatus.read, rating: 4);
    await add(sonDb, 'B');
    for (var i = 0; i < 2; i++) {
      await dad();
      await son();
    }
    final whole = dav.files['openshelf-papa.json']!;
    for (final length in [0, whole.length ~/ 2]) {
      dav.files['openshelf-papa.json'] = whole.sublist(0, length);
      await add(sonDb, 'C$length');
      await expectLater(
          son(), throwsA(isA<SyncException>().having((e) => e.problem, 'problem', SyncProblem.damagedFile)));
      // His own changes left anyway, and what was known of dad stays.
      expect(utf8.decode(dav.files['openshelf-fils.json']!), contains('C$length'));
      final a = (await all(sonDb)).singleWhere((b) => b.title == 'A');
      expect((await FamilySyncService.opinionsFor(sonDb, a.id)).single.rating, 4);
      await dad();
      await son();
      expect((await all(dadDb)).map((b) => b.title), contains('C$length'));
    }
    expect((await all(sonDb)).length, 4);
  });

  test('a new phone does not write over a file cut short', () async {
    await add(dadDb, 'A');
    await dad();
    final cut = dav.files['openshelf-papa.json'] = dav.files['openshelf-papa.json']!.sublist(0, 50);
    final fresh = AppDatabase(NativeDatabase.memory());
    addTearDown(fresh.close);
    await expectLater(sync(fresh, 'Papa', device: 'new-phone'),
        throwsA(isA<SyncException>().having((e) => e.problem, 'problem', SyncProblem.damagedFile)));
    expect(dav.files['openshelf-papa.json'], cut);
  });

  test('a member who changes name does not stay under the old one', () async {
    final id = await add(dadDb, 'A', status: ReadingStatus.read, rating: 4);
    await dad();
    await son();
    await sync(dadDb, 'Ann', device: 'device-Papa');
    await son();
    expect(dav.lists, {'openshelf-ann.json', 'openshelf-fils.json'});
    expect((await FamilyLibrary(sonDb).load()).members, ['Ann']);
    expect((await FamilySyncService.opinionsFor(dadDb, id)).map((o) => o.name), ['Fils']);
    expect((await all(dadDb)).single.rating, 4);
    expect((await all(sonDb)).length, 1);
  });

  test('the name of the other phone is refused, and nothing is erased', () async {
    await add(dadDb, 'A');
    await dad();
    await son();
    await expectLater(sync(dadDb, 'Fils', device: 'device-Papa'),
        throwsA(isA<SyncException>().having((e) => e.problem, 'problem', SyncProblem.nameTaken)));
    expect(dav.lists, {'openshelf-papa.json', 'openshelf-fils.json'});
  });

  test('a cover nobody uses leaves the shared folder after a month', () async {
    final id = await add(dadDb, 'A');
    Future<void> cover(String name) async {
      final file = File(p.join(root.path, 'Papa', name));
      await file.writeAsBytes([1]);
      await (dadDb.update(dadDb.books)..where((b) => b.id.equals(id))).write(BooksCompanion(coverPath: Value(file.path)));
    }

    bool there(String name) => dav.files.containsKey('openshelf-cover-$name');
    await cover('cover_1_1.jpg');
    await dad();
    await son();
    await cover('cover_1_2.jpg');
    await dad();
    // The other phone still uses the first one.
    clock = clock.add(const Duration(days: 40));
    await dad();
    expect(there('cover_1_1.jpg'), isTrue);
    await son();
    await dad();
    clock = clock.add(const Duration(days: 29));
    await dad();
    expect(there('cover_1_1.jpg'), isTrue);
    clock = clock.add(const Duration(days: 2));
    // Not while a file cannot be read: it may use this cover.
    final whole = dav.files['openshelf-fils.json']!;
    dav.files['openshelf-fils.json'] = whole.sublist(0, 50);
    await expectLater(dad(), throwsA(isA<SyncException>()));
    expect(there('cover_1_1.jpg'), isTrue);
    dav.files['openshelf-fils.json'] = whole;
    await dad();
    expect((there('cover_1_1.jpg'), there('cover_1_2.jpg')), (false, true));
  });

  test('loans, wishes and series totals are shared, reading progress stays apart', () async {
    final library = FamilyLibrary(dadDb);
    await library.addVolumes('Thorgal', author: 'A', from: 1, to: 3, read: true, borrowedFrom: 'Bibliothèque');
    await library.setSeries('Thorgal', total: 12, finished: false);
    final id = await add(dadDb, 'Catane');
    await library.addWish(id, member: 'Papa');
    await dad();
    await son();
    final data = await FamilyLibrary(sonDb).load();
    final series = data.series.single;
    expect((series.total, series.mine.last, series.progressOf('Papa').last), (12, 0, 3));
    expect(series.volume(2)!.place, ItemPlace.returned);
    final wish = data.items.singleWhere((i) => i.book.title == 'Catane');
    expect((wish.place, wish.wantedBy.single), (ItemPlace.wish, 'Papa'));
    await FamilyLibrary(sonDb, now: () => DateTime(2100)).setSeries('Thorgal', total: 13, finished: true);
    await son();
    await dad();
    final back = (await library.load()).series.single;
    expect((back.total, back.finished), (13, true));
  });

  test('universes are shared, taken out too, but not those of a private series', () async {
    final library = FamilyLibrary(dadDb);
    final there = FamilyLibrary(sonDb, now: () => DateTime(2100));
    await library.addVolumes('INRI', author: 'A', from: 1, to: 2, read: false);
    await library.addVolumes('Secret', author: 'A', from: 1, to: 1, read: false);
    final alone = await add(dadDb, 'Hertz');
    final volumes = {for (final s in (await library.load()).series) s.name: s.volumes[1]!.single.book.id};
    await library.setPrivate(volumes['Secret']!, true);
    await library.setUniverse('Triangle', [volumes['INRI']!, alone]);
    await library.setUniverse('Cachette', [volumes['Secret']!]);
    await dad();
    expect(utf8.decode(dav.files['openshelf-papa.json']!), isNot(contains('Cachette')));
    await son();
    var data = await there.load();
    expect(data.universes.values, ['Triangle', 'Triangle', 'Triangle']);
    await there.setUniverse(null, data.universes.keys);
    await son();
    await dad();
    data = await library.load();
    expect(data.universes, {volumes['Secret']!: 'Cachette'});
    // An older version sends nothing about them.
    final old = jsonDecode(utf8.decode(dav.files['openshelf-fils.json']!)) as Map<String, Object?>..remove('universes');
    dav.files['openshelf-fils.json'] = utf8.encode(jsonEncode(old));
    await library.setUniverse('Triangle', [volumes['INRI']!]);
    await dad();
    expect((await library.load()).universes.length, 3);
  });

  test('game details are shared and survive an older version', () async {
    final id = await add(dadDb, 'Catane');
    await FamilyLibrary(dadDb).addCategory(id, FamilyLibrary.gameCategory);
    await FamilyLibrary(dadDb).setGame(id, const GameDetails(minPlayers: 3, maxPlayers: 4, minutes: 75));
    await dad();
    await son();
    expect((await FamilyLibrary(sonDb).load()).items.single.game.maxPlayers, 4);
    await dad();
    final puts = dav.puts;
    await dad();
    await son();
    expect(dav.puts, puts);
    // An older app sends the same game, edited, without its details.
    final json = jsonDecode(utf8.decode(dav.files['openshelf-fils.json']!)) as Map<String, dynamic>;
    final entry = (json['books'] as List).single as Map<String, dynamic>;
    entry['modified'] = DateTime(2100).millisecondsSinceEpoch;
    (entry['shared'] as Map<String, dynamic>)
      ..remove('game')
      ..['title'] = 'Catan';
    dav.files['openshelf-fils.json'] = utf8.encode(jsonEncode(json));
    await dad();
    final item = (await FamilyLibrary(dadDb).load()).items.single;
    expect((item.book.title, item.game.minutes), ('Catan', 75));
  });

  test('facts about a game travel apart, the latest wins, and an older version keeps them', () async {
    final dadLibrary = FamilyLibrary(dadDb), sonLibrary = FamilyLibrary(sonDb, now: () => DateTime(2100));
    final id = await add(dadDb, 'Pandemic');
    await dadLibrary.addCategory(id, FamilyLibrary.gameCategory);
    await dadLibrary.setGame(id, const GameDetails(minutes: 45));
    await dad();
    await son();
    const facts = GameDetails(minutes: 45, modes: {'coop'}, weight: 2.4, best: '4', kinds: 'cards', bggId: 30549);
    // The record itself does not change: the facts still arrive.
    await dadLibrary.setGame(id, facts);
    await dad();
    await son();
    Future<FamilyItem> there() async => (await sonLibrary.load()).items.single;
    expect((await there()).game, facts);
    // Taken off by hand on the other phone, and it stays so.
    await sonLibrary.setGame((await there()).book.id, const GameDetails(minutes: 45, modes: {}, bggId: 30549));
    await son();
    await dad();
    var item = (await dadLibrary.load()).items.single;
    expect(item.game.modes, isEmpty);
    expect(item.game.weight, isNull);
    expect(item.game.completedBy(facts).modes, isEmpty);
    final puts = dav.puts;
    await dad();
    await son();
    expect(dav.puts, puts);
    // An older app publishes no facts.
    final json = jsonDecode(utf8.decode(dav.files['openshelf-fils.json']!)) as Map<String, dynamic>;
    ((json['books'] as List).single as Map<String, dynamic>)
      ..remove('info')
      ..['modified'] = DateTime(2101).millisecondsSinceEpoch;
    dav.files['openshelf-fils.json'] = utf8.encode(jsonEncode(json));
    await dad();
    item = (await dadLibrary.load()).items.single;
    expect((item.game.minutes, item.game.bggId), (45, 30549));
  });

  test('a book read together is read on both phones, once', () async {
    final id = await add(dadDb, 'Livre');
    await dad();
    await son();
    await FamilyLibrary(dadDb).setReadTogether(id, at: DateTime(2026, 1, 2));
    await dad();
    await son();
    var book = (await all(sonDb)).single;
    expect((book.status, book.finishedAt, book.rating), (ReadingStatus.read, DateTime(2026, 1, 2), null));
    expect((await FamilyLibrary(sonDb).load()).items.single.together, isTrue);
    // Taken back by the son: neither imposed again, nor taken back by dad.
    await FamilyLibrary(sonDb).setRead(book.id, false);
    await son();
    await dad();
    await son();
    book = (await all(sonDb)).single;
    expect(book.status, ReadingStatus.wantToRead);
    expect((await all(dadDb)).single.status, ReadingStatus.read);
    final puts = dav.puts;
    await dad();
    await son();
    expect(dav.puts, puts);
  });

  test('an earlier reading can be shared afterwards, with its date', () async {
    final id = await add(dadDb, 'Livre');
    final library = FamilyLibrary(dadDb);
    await library.setRead(id, true, at: DateTime(2024, 3, 1));
    await dad();
    await son();
    expect((await all(sonDb)).single.status, ReadingStatus.wantToRead);
    await library.setReadTogether(id);
    await dad();
    await son();
    final book = (await all(sonDb)).single;
    expect((book.status, book.finishedAt), (ReadingStatus.read, DateTime(2024, 3, 1)));
    expect((await all(dadDb)).single.finishedAt, DateTime(2024, 3, 1));
    await library.clearTogether(id);
    final item = (await library.load()).items.single;
    expect((item.together, item.readByMe), (false, true));
  });

  test('books added as read together arrive read', () async {
    final library = FamilyLibrary(dadDb, now: () => clock);
    final id = await add(dadDb, 'A');
    await library.setRead(id, true, dated: false);
    await library.setReadTogether(id);
    await library.addVolumes('S', author: 'B', from: 1, to: 2, read: true, together: true);
    await dad();
    await son();
    final received = (await FamilyLibrary(sonDb).load()).items;
    expect(received, hasLength(3));
    expect(received.every((i) => i.together && i.readByMe && i.book.finishedAt == null), isTrue);
  });

  test('a date already recorded is kept when the book was read together', () async {
    final id = await add(dadDb, 'Livre');
    await dad();
    await son();
    final sonBook = (await all(sonDb)).single;
    await FamilyLibrary(sonDb).setRead(sonBook.id, true, at: DateTime(2020));
    await FamilyLibrary(dadDb).setReadTogether(id, dated: false);
    await dad();
    await son();
    expect((await all(sonDb)).single.finishedAt, DateTime(2020));
    expect((await all(dadDb)).single.finishedAt, isNull);
  });

  test('an advised book joins the pile of the other one, once', () async {
    final clocked = FamilyLibrary(dadDb, now: () => clock);
    final id = await add(dadDb, 'A');
    await dad();
    await son();
    await clocked.advise([id], 'Fils');
    await dad();
    await son();
    final library = FamilyLibrary(sonDb, now: () => clock);
    final received = (await library.load()).pile.single;
    expect((received.book.title, received.advisedBy), ('A', 'Papa'));
    expect((await clocked.load()).pile, isEmpty);
    // Removed there: it only comes back if advised again.
    await library.removeFromPile(received.book.id);
    await dad();
    await son();
    expect((await library.load()).pile, isEmpty);
    await clocked.advise([id], 'Fils');
    await dad();
    await son();
    expect((await library.load()).pile, hasLength(1));
    // Already read: nothing to advise.
    final other = await add(dadDb, 'B');
    await dad();
    await son();
    await library.setRead((await all(sonDb)).singleWhere((b) => b.title == 'B').id, true);
    await clocked.advise([other], 'Fils');
    await dad();
    await son();
    expect((await library.load()).pile.map((i) => i.book.title), ['A']);
    // A reinstalled phone finds its pile again.
    final fresh = AppDatabase(NativeDatabase.memory());
    await sync(fresh, 'Fils', device: 'new');
    expect((await FamilyLibrary(fresh).load()).pile.single.advisedBy, 'Papa');
    await fresh.close();
  });

  test('a private book never leaves the phone, and leaves the other one', () async {
    final library = FamilyLibrary(dadDb);
    final secret = await add(dadDb, 'Secret');
    final shared = await add(dadDb, 'Partagé');
    await library.setPrivate(secret, true);
    await dad();
    await son();
    expect((await all(sonDb)).map((b) => b.title), ['Partagé']);
    expect(utf8.decode(dav.files['openshelf-papa.json']!), isNot(contains('Secret')));

    await library.setPrivate(shared, true);
    await dad();
    await son();
    expect(await all(sonDb), isEmpty);
    expect((await all(dadDb)).length, 2);

    await library.setPrivate(shared, false);
    await dad();
    await son();
    await dad();
    expect((await all(sonDb)).map((b) => b.title), ['Partagé']);
    expect((await all(dadDb)).length, 2);
  });

  test('one copy in each house makes two books', () async {
    await add(dadDb, 'Livre', isbn: '9782070612758');
    final other = await add(sonDb, 'Livre', isbn: '9782070612758');
    await FamilyLibrary(sonDb).setHome(other, 'Chez maman');
    await dad();
    await son();
    await dad();
    expect((await FamilyLibrary(dadDb).load()).items.map((i) => i.home).toSet(), {'Chez papa', 'Chez maman'});
    expect((await all(sonDb)).length, 2);
  });

  test('a file written by the first version is still read', () async {
    await add(dadDb, 'A');
    await dad();
    final json = jsonDecode(utf8.decode(dav.files['openshelf-papa.json']!)) as Map<String, dynamic>..remove('series');
    dav.files['openshelf-papa.json'] = utf8.encode(jsonEncode(json));
    await son();
    expect((await all(sonDb)).single.title, 'A');
  });

  test('games played and followed series are shared, removals too', () async {
    final library = FamilyLibrary(dadDb, now: () => clock);
    final id = await add(dadDb, 'Akropolis');
    await library.addPlay(id, id: 'p1', at: DateTime(2026, 1, 1), players: ['Ann', 'Bob'], winners: ['Bob'], note: '52-48');
    await library.setFollow('Cycle', seen: 7, stopped: true);
    await dad();
    await son();
    final there = FamilyLibrary(sonDb, now: () => clock);
    final play = (await there.plays()).single;
    expect(play.players, ['Ann', 'Bob']);
    expect((play.winners.single, play.note), ('Bob', '52-48'));
    final book = (await all(sonDb)).single;
    expect(await there.plays(book.id), hasLength(1));
    final follow = await sonDb.customSelect('SELECT * FROM family_follow').getSingle();
    expect((follow.data['name'], follow.data['seen'], follow.data['stopped']), ('Cycle', 7, 1));

    clock = clock.add(const Duration(minutes: 1));
    await there.removePlay('p1');
    await son();
    await dad();
    expect(await library.plays(), isEmpty);
  });

  test('a missing volume offered on both phones is one record, and stays away once removed', () async {
    final dadLibrary = FamilyLibrary(dadDb, now: () => clock), sonLibrary = FamilyLibrary(sonDb, now: () => clock);
    SeriesWatchService watch(FamilyLibrary library) => SeriesWatchService(
        library, SeriesCheckService(volumes: (_, _) async => throw Exception('offline')), pause: Duration.zero);
    for (final n in [1, 3]) {
      await dadLibrary.addVolumes('Cycle', author: 'A', from: n, to: n, read: false);
    }
    await dad();
    await son();
    expect(await watch(dadLibrary).run(), 1);
    expect(await watch(sonLibrary).run(), 1);
    await dad();
    await son();
    await dad();
    expect((await all(dadDb)).length, 3);
    expect((await all(sonDb)).length, 3);

    clock = clock.add(const Duration(minutes: 1));
    final gap = (await dadLibrary.load()).series.single.volume(2)!.book.id;
    await dadDb.bookDao.deleteBook(gap, pruneEnabled: false);
    await dad();
    await son();
    await FamilyTrash.empty(sonDb);
    expect(await watch(sonLibrary).run(), 0);
    expect((await all(sonDb)).length, 2);
    expect(await sonLibrary.offered('Cycle'), {2});
  });

  test('the page of a book under way is shown to the others, and only that', () async {
    final id = await add(dadDb, 'En cours', status: ReadingStatus.reading);
    final secret = await add(dadDb, 'Secret', status: ReadingStatus.reading);
    final audio = await add(dadDb, 'Livre audio', status: ReadingStatus.reading);
    await dadDb.tagDao.setBookTags(secret, [await dadDb.tagDao.getOrCreateCategory(FamilyLibrary.privateCategory)]);
    Future<void> write(int book, BooksCompanion values) =>
        (dadDb.update(dadDb.books)..where((b) => b.id.equals(book))).write(values);
    await write(id, const BooksCompanion(currentPage: Value(120), totalPages: Value(300)));
    await write(secret, const BooksCompanion(currentPage: Value(7)));
    await write(audio, const BooksCompanion(currentPage: Value(45), mediaType: Value(MediaType.audio)));
    Future<Map<String, Map<String, int?>>> seen() async =>
        {for (final i in (await FamilyLibrary(sonDb).load()).items) i.book.title: i.readingByOthers};

    await dad();
    await son();
    expect(await seen(), {'En cours': {'Papa': 120}, 'Livre audio': {'Papa': null}});
    final book = (await all(sonDb)).firstWhere((b) => b.title == 'En cours');
    expect((book.status, book.currentPage), (ReadingStatus.wantToRead, null));

    // Moving on is no change of the record itself.
    await write(id, const BooksCompanion(currentPage: Value(150)));
    await dad();
    expect((await sync(sonDb, 'Fils')).received, 0);
    expect((await seen())['En cours'], {'Papa': 150});

    // A file cut short does not lose it.
    final whole = dav.files['openshelf-papa.json']!;
    dav.files['openshelf-papa.json'] = whole.sublist(0, whole.length ~/ 2);
    await expectLater(son(), throwsA(isA<SyncException>()));
    expect((await seen())['En cours'], {'Papa': 150});

    // Once read, the page says nothing more.
    await write(id, const BooksCompanion(currentPage: Value(300), status: Value(ReadingStatus.read)));
    await dad();
    await son();
    expect((await seen())['En cours'], isEmpty);
    expect(await sonDb.customSelect('SELECT * FROM family_pages').get(), isEmpty);
  });

  test('file names', () {
    expect(FamilySyncService.fileNameFor(' Éloïse M. '), 'openshelf-eloise-m.json');
    expect(FamilySyncService.fileNameFor('***'), 'openshelf-membre.json');
  });

  test('only what changed is downloaded', () async {
    await add(dadDb, 'A');
    for (var i = 0; i < 3; i++) {
      await dad();
      await son();
    }
    bool isList(String name) => name.endsWith('.json');
    dav.gets.clear();
    await dad();
    await son();
    expect(dav.gets.where(isList), isEmpty);
    // What is not downloaded is still known.
    expect((await all(sonDb)).single.title, 'A');
    expect(await sonDb.customSelect('SELECT * FROM family_opinions').get(), hasLength(1));

    await add(dadDb, 'B');
    await dad();
    dav.gets.clear();
    await son();
    expect(dav.gets.where(isList), ['openshelf-papa.json']);
    expect((await all(sonDb)).map((b) => b.title), ['A', 'B']);

    // A day later, everything is read again, whatever the server says.
    clock = clock.add(const Duration(days: 1));
    dav.gets.clear();
    await son();
    expect(dav.gets.where(isList).toSet(), {'openshelf-papa.json', 'openshelf-fils.json'});
  });

  test('a server without versions is read every time', () async {
    dav.silent = true;
    await add(dadDb, 'A');
    for (var i = 0; i < 2; i++) {
      await dad();
      await son();
    }
    dav.gets.clear();
    await son();
    expect(dav.gets, containsAll(['openshelf-papa.json', 'openshelf-fils.json']));
  });

  test('each phone knows when the others last synced', () async {
    await dad();
    final at = clock;
    await son();
    expect(await FamilySyncService.lastSeen(sonDb), {'Papa': at});
    expect(await FamilySyncService.lastSeen(dadDb), isEmpty);
    // Not written again at once, but some minutes later.
    await dad();
    await son();
    expect(await FamilySyncService.lastSeen(sonDb), {'Papa': at});
    clock = clock.add(const Duration(minutes: 10));
    await dad();
    await son();
    expect(await FamilySyncService.lastSeen(sonDb), {'Papa': clock.subtract(const Duration(minutes: 1))});
    // Under another name, the former one disappears.
    await sync(dadDb, 'Ann', device: 'device-Papa');
    await son();
    expect((await FamilySyncService.lastSeen(sonDb)).keys, ['Ann']);
  });

  group('a present', () {
    Future<FamilySyncResult> at(DateTime time, AppDatabase db, String name) {
      clock = time;
      return sync(db, name);
    }

    final day = DateTime(2027, 3, 25, 10);
    final before = DateTime(2027, 3, 20);
    late int id;
    late FamilyLibrary library;

    Future<List<FamilyParcel>> parcels(DateTime now) => FamilyParcels.waiting(sonDb, now);

    setUp(() async {
      clock = before;
      library = FamilyLibrary(dadDb, now: () => clock);
      final cover = File(p.join(root.path, 'Papa', 'cover_9_9.jpg'));
      await cover.writeAsBytes([1, 2, 3]);
      id = await add(dadDb, 'Le jeu secret');
      await library.addCategory(id, FamilyLibrary.gameCategory);
      await library.setGame(id, const GameDetails(minPlayers: 1, maxPlayers: 5, minutes: 60, weight: 3.5));
      await (dadDb.update(dadDb.books)..where((b) => b.id.equals(id))).write(BooksCompanion(coverPath: Value(cover.path)));
      await library.setSurprise(id, day);
    });

    test('is announced without its title, then opened and shared once', () async {
      await dad();
      await son();
      for (final MapEntry(key: name, value: bytes) in dav.files.entries) {
        expect('$name ${utf8.decode(bytes, allowMalformed: true)}', isNot(contains('secret')));
        expect(name, isNot(contains('cover')));
      }
      expect(await all(sonDb), isEmpty);
      final parcel = (await parcels(before)).single;
      expect((parcel.title, parcel.sender, parcel.opensAt, parcel.isGame, parcel.game.maxPlayers),
          ('Le jeu secret', 'Papa', day, true, 5));
      expect(parcel.cover, [1, 2, 3]);
      expect((parcel.canOpen(before), parcel.canOpen(day)), (false, true));

      // The record is shared on the day, but waits for the parcel.
      await at(day, dadDb, 'Papa');
      expect((await library.load()).items.single.isPrivate, isFalse);
      await at(day, sonDb, 'Fils');
      expect(await all(sonDb), isEmpty);
      await FamilyParcels.open(sonDb, parcel.uid);
      await son();
      expect((await all(sonDb)).single.title, 'Le jeu secret');
      expect(await parcels(day), isEmpty);

      for (var i = 0; i < 2; i++) {
        await dad();
        await son();
      }
      expect((await all(dadDb)).length, 1);
      expect((await all(sonDb)).length, 1);
      final item = (await FamilyLibrary(sonDb).load()).items.single;
      expect((item.isGame, item.isPrivate, item.game.weight), (true, false, 3.5));
      expect(await File(item.book.coverPath!).readAsBytes(), [1, 2, 3]);
    });

    test('can be opened while the other phone is off', () async {
      await dad();
      await son();
      await FamilyParcels.open(sonDb, (await parcels(day)).single.uid);
      await at(day.add(const Duration(minutes: 5)), sonDb, 'Fils');
      final book = (await all(sonDb)).single;
      expect(book.title, 'Le jeu secret');
      expect(await File(book.coverPath!).readAsBytes(), [1, 2, 3]);
      final item = (await FamilyLibrary(sonDb).load()).items.single;
      expect((item.isPrivate, item.game.weight), (false, 3.5));
      // The clock of the other phone is late: still one single record.
      await at(day.subtract(const Duration(hours: 1)), dadDb, 'Papa');
      expect((await all(dadDb)).length, 1);
      expect((await library.load()).items.single.isPrivate, isFalse);
      await son();
      await dad();
      expect(((await all(dadDb)).length, (await all(sonDb)).length), (1, 1));
    });

    test('stays unseen until its day without a closed parcel, and follows a new date', () async {
      await library.setSurprise(id, day, teaser: false);
      await dad();
      await son();
      expect(await parcels(before), isEmpty);
      expect(await parcels(day), hasLength(1));
      final later = day.add(const Duration(days: 2));
      await library.setSurprise(id, later);
      await dad();
      await son();
      expect((await parcels(before)).single.opensAt, later);
    });

    test('called off, the parcel leaves, and nothing stays in the folder', () async {
      await dad();
      await son();
      expect(dav.files.keys.where((n) => n.startsWith('paquet-')), hasLength(1));
      await library.setPrivate(id, true);
      await dad();
      await son();
      expect(await parcels(day), isEmpty);
      expect(await all(sonDb), isEmpty);
      expect(dav.files.keys.where((n) => n.startsWith('paquet-')), isEmpty);
      await library.setPrivate(id, false);
      await dad();
      await son();
      expect((await all(sonDb)).single.title, 'Le jeu secret');
    });

    test('nobody opened it: the record comes by itself after a month', () async {
      await dad();
      await son();
      final late = day.add(const Duration(days: 31));
      await at(late, dadDb, 'Papa');
      await son();
      expect((await all(sonDb)).single.title, 'Le jeu secret');
      expect(await parcels(late), isEmpty);
    });

    test('a book already shared is withdrawn first', () async {
      final known = await add(dadDb, 'Déjà là');
      await dad();
      await son();
      expect((await all(sonDb)).map((b) => b.title), ['Déjà là']);
      expect(await library.isShared(known), isTrue);
      await library.setSurprise(known, day);
      await dad();
      await son();
      expect(await all(sonDb), isEmpty);
      expect(await parcels(before), hasLength(2));
      await at(day, dadDb, 'Papa');
      for (final parcel in await parcels(day)) {
        await FamilyParcels.open(sonDb, parcel.uid);
      }
      await son();
      expect((await all(sonDb)).map((b) => b.title), ['Déjà là', 'Le jeu secret']);
    });
  });
}
