import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:openshelf/services/backup_keeper.dart';
import 'package:openshelf/services/data_migration_service.dart';
import 'package:openshelf/services/database.dart';
import 'package:openshelf/services/family_library.dart';
import 'package:openshelf/services/family_trash.dart';
import 'package:openshelf/services/reminder_service.dart';
import 'package:openshelf/models/display_preferences.dart';
import 'package:openshelf/services/series_watch_service.dart';
import 'package:openshelf/utils/book_groups.dart' show titleKey;
import 'package:openshelf/utils/book_sorting.dart';
import 'package:openshelf/services/series_check_service.dart';
import 'package:openshelf/services/webdav_client.dart';
import 'package:openshelf/utils/game_draw.dart';
import 'package:openshelf/utils/series_guess.dart';
import 'package:openshelf/views/family/game_links.dart';
import 'package:openshelf/views/family/publishers_list.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';

class _MemoryStore implements FamilyStore {
  final files = <String, List<int>>{};
  @override
  Future<Set<String>> list() async => files.keys.toSet();
  @override
  Future<Map<String, String?>> versions() async => {for (final name in files.keys) name: null};
  @override
  Future<Uint8List?> get(String name) async => files[name] == null ? null : Uint8List.fromList(files[name]!);
  @override
  Future<void> put(String name, List<int> bytes, {required String contentType}) async => files[name] = bytes;
  @override
  Future<void> delete(String name) async => files.remove(name);
  @override
  void close() {}
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late AppDatabase db;
  late FamilyLibrary library;
  late Directory root;
  var clock = DateTime(2026, 12, 1);

  setUp(() async {
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
    SharedPreferences.setMockInitialValues({});
    clock = DateTime(2026, 12, 1);
    root = await Directory.systemTemp.createTemp('family_tools');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(const MethodChannel('plugins.flutter.io/path_provider'), (_) async => root.path);
    db = AppDatabase(NativeDatabase.memory());
    library = FamilyLibrary(db, now: () => clock = clock.add(const Duration(minutes: 1)));
  });
  tearDown(() async {
    await db.close();
    await root.delete(recursive: true);
  });

  Future<int> add(String title, {String? isbn, String? publisher, int? year, int copies = 1, BookFormat? format}) =>
      db.bookDao.insertBook(BooksCompanion.insert(
          title: title,
          author: 'A',
          status: ReadingStatus.wantToRead,
          isbn: Value(isbn),
          publisher: Value(publisher),
          publishYear: Value(year),
          copies: Value(copies),
          bookFormat: Value(format)));
  Future<int> game(String title, {GameDetails details = const GameDetails()}) async {
    final id = await add(title);
    await library.addCategory(id, FamilyLibrary.gameCategory);
    await library.setGame(id, details);
    return id;
  }

  Future<FamilyItem> item(int id) async => (await library.load()).items.singleWhere((i) => i.book.id == id);
  Future<List<String>> collections() async =>
      [for (final t in await db.tagDao.getTagsByType(TagType.collection)) t.name]..sort();

  test('a deleted game comes back with everything, under the same number', () async {
    final id = await game('Catane', details: const GameDetails(minPlayers: 3, maxPlayers: 4));
    await library.lend(id, person: 'Marc', due: DateTime(2026, 12, 24));
    await library.setRead(id, true);
    await db.bookDao.deleteBook(id, pruneEnabled: true);
    expect((await library.load()).items, isEmpty);
    expect((await FamilyTrash.all(db)).single.title, 'Catane');
    expect(await FamilyTrash.restore(db, id), isTrue);
    final back = await item(id);
    expect((back.isGame, back.place, back.person, back.due, back.readByMe, back.game.maxPlayers),
        (true, ItemPlace.lent, 'Marc', DateTime(2026, 12, 24), true, 4));
    expect(await FamilyTrash.restore(db, id), isFalse);
  });

  test('old trash is forgotten, recent one is kept', () async {
    final ids = [await add('Vieux'), await add('Neuf')];
    await db.bookDao.bulkDeleteBooks(ids, pruneEnabled: false);
    await db.customStatement('UPDATE family_trash SET at = ? WHERE book_id = ?',
        [DateTime(2026, 1, 1).millisecondsSinceEpoch, ids.first]);
    expect(await FamilyTrash.empty(db, before: DateTime(2026, 2, 1)), 1);
    expect((await FamilyTrash.all(db)).single.title, 'Neuf');
  });

  test('books are grouped as a series, and an empty series disappears', () async {
    final ids = [await add('Le calme', year: 2003), await add('Trois', year: 2005), await add('Les pirates', year: 2004)];
    await library.setSeriesOf('Ancien nom', {ids[0]: 1});
    var items = (await library.load()).items;
    expect(SeriesGuess.name(items), 'Ancien nom');
    expect(SeriesGuess.numbers(items), {ids[0]: 1, ids[2]: 2, ids[1]: 3});
    await library.setSeriesOf('L\'anneau des 7 mondes', SeriesGuess.numbers(items));
    expect(await collections(), ['L\'anneau des 7 mondes']);
    final series = (await library.load()).series.single;
    expect(series.volumes.keys.toSet(), {1, 2, 3});
    expect((await db.bookDao.getBook(ids[1]))!.collectionNumber, 3);
    // Same name, other capitals: the same series.
    await library.setSeriesOf('l\'Anneau des 7 Mondes', {ids[0]: 4});
    expect(await collections(), ['L\'anneau des 7 mondes']);
    await library.setSeriesOf(null, {for (final id in ids) id: null});
    expect(await collections(), isEmpty);
    items = (await library.load()).items;
    expect(items.every((i) => i.book.collectionName == null), isTrue);
  });

  test('numbers and names are read in the titles', () {
    expect([
      for (final t in ['Naruto, tome 12', 'Naruto 7', 'One Piece T03 : Promesse', 'Vol. 4', 'Le nombre 1984', 'Dune'])
        SeriesGuess.numberIn(t),
    ], [12, 7, 3, 4, null, null]);
  });

  test('what is missing from a series, and whether it is complete', () async {
    for (final n in [1, 2, 4]) {
      await library.setSeriesOf('Cycle', {await add('Cycle $n'): n});
    }
    Future<SeriesInfo> series() async => (await library.load()).series.single;
    expect((await series()).missing, [3]);
    expect((await series()).state, SeriesState.missing);
    await library.setSeriesOf('Cycle', {await add('Cycle 3'): 3});
    expect((await series()).state, isNull);
    await library.setSeries('Cycle', total: 4, finished: false);
    expect((await series()).state, SeriesState.upToDate);
    await library.setSeries('Cycle', total: 4, finished: true);
    expect((await series()).state, SeriesState.complete);
    await library.setSeries('Cycle', total: 6, finished: true);
    expect((await series()).missing, [5, 6]);
  });

  test('a series that is only borrowed misses nothing', () async {
    final id = await add('Emprunt');
    await library.setSeriesOf('Cycle', {id: 3});
    await library.borrow(id, person: 'Bibliothèque');
    expect((await library.load()).series.single.missing, isEmpty);
  });

  test('loans are extended, and giving back can be undone', () async {
    final id = await add('Livre');
    await library.borrow(id, person: 'Bibliothèque', due: DateTime(2026, 12, 20));
    await library.setDue(id, DateTime(2027, 1, 17));
    expect((await item(id)).due, DateTime(2027, 1, 17));
    await library.giveBack(id);
    await library.setDue(id, DateTime(2027, 2, 1));
    expect((await item(id)).place, ItemPlace.returned);
    await library.undoGiveBack(id);
    expect(((await item(id)).place, (await item(id)).due), (ItemPlace.borrowed, DateTime(2027, 1, 17)));
  });

  test('one reminder per library and date, two days before or the very morning', () async {
    for (final (person, due) in [
      ('Bibliothèque', DateTime(2026, 12, 24)),
      ('Bibliothèque', DateTime(2026, 12, 24)),
      ('Marc', DateTime(2026, 12, 20)),
      ('Late', DateTime(2026, 12, 10)),
    ]) {
      await library.borrow(await add('Livre $person'), person: person, due: due);
    }
    final found = LoanReminder.of((await library.load()).items, DateTime(2026, 12, 19, 12));
    expect([for (final r in found) (r.person, r.count, r.at)],
        [('Marc', 1, DateTime(2026, 12, 20, 9)), ('Bibliothèque', 2, DateTime(2026, 12, 22, 18))]);
    expect(ReminderService.title(found.first, french: true), '1 livre ou jeu à rendre aujourd\'hui');
    expect(ReminderService.title(found.last, french: true), '2 livres ou jeux à rendre jeudi');
  });

  test('expansions follow their game and allow more players', () async {
    final base = await game('Catane', details: const GameDetails(minPlayers: 3, maxPlayers: 4));
    final more = await game('Catane 5-6 joueurs', details: const GameDetails(minPlayers: 3, maxPlayers: 6));
    await library.setExtensionOf(more, 'Catane');
    var data = await library.load();
    final catan = data.items.singleWhere((i) => i.book.id == base);
    expect(data.extensionsOf(catan).single.book.id, more);
    expect(GameDraw.atHand(data.items).map((i) => i.book.id), [base]);
    expect(GameDraw.fits(catan, players: 6), isFalse);
    expect(GameDraw.fits(catan, players: 6, extensions: data.extensionsOf(catan)), isTrue);
    await (db.update(db.books)..where((b) => b.id.equals(base))).write(const BooksCompanion(title: Value('Les Colons')));
    await library.renameGame('Catane', 'Les Colons');
    data = await library.load();
    expect(data.items.singleWhere((i) => i.book.id == more).extensionOf, 'Les Colons');
    await library.setExtensionOf(more, null);
    expect((await item(more)).extensionOf, isNull);
  });

  test('a collection of games is not a numbered series', () async {
    final id = await game('Unlock! Mystery');
    expect(collectionGuess('Unlock! Mystery'), 'Unlock!');
    expect(collectionGuess('Exit : Le jeu'), 'Exit');
    await library.setSeriesOf('Unlock!', {id: null});
    expect((await item(id)).gameCollection, 'Unlock!');
    expect((await library.load()).series, isEmpty);
  });

  test('what is ours is counted, e-books apart', () async {
    await add('A', copies: 2);
    await add('B', format: BookFormat.digital);
    await library.lend(await add('C'), person: 'Marc');
    await library.borrow(await add('D'), person: 'Bibliothèque');
    await library.addWish(await add('E'));
    expect(FamilyData.count((await library.load()).items), (paper: 3, digital: 1));
  });

  test('publishers are grouped, merged, and take over the old label', () async {
    await add('A', publisher: 'Glénat');
    await add('B', publisher: 'GLENAT');
    await add('C', publisher: 'Glénat');
    final id = await add('D');
    final label = await db.tagDao.getOrCreateTag('Dargaud', TagType.imprint);
    await db.bookDao.setBookImprint(id, label);
    await library.adoptImprints();
    Future<List<(String, int)>> groups() async =>
        [for (final g in PublisherGroup.of(await db.select(db.books).get())) (g.name, g.books.length)];
    expect(await groups(), [('Dargaud', 1), ('Glénat', 3)]);
    await library.renamePublisher({'Glénat', 'GLENAT'}, 'Dargaud');
    expect(await groups(), [('Dargaud', 4)]);
  });

  test('AniList only answers for the exact series', () {
    String body(List<Map<String, Object?>> media) => jsonEncode({
          'data': {
            'Page': {'media': media}
          }
        });
    final naruto = {
      'status': 'FINISHED', 'volumes': 72, 'format': 'MANGA',
      'title': {'romaji': 'NARUTO', 'english': 'Naruto', 'native': 'ナルト'}, 'synonyms': <String>[],
    };
    final titan = {
      'status': 'FINISHED', 'volumes': 34, 'format': 'MANGA',
      'title': {'romaji': 'Shingeki no Kyojin', 'english': 'Attack on Titan', 'native': null},
      'synonyms': ['L\'Attaque des Titans'],
    };
    final found = SeriesCheckService.parseAniList(body([titan, naruto]), 'Naruto')!;
    expect((found.over, found.original), (true, 72));
    expect(SeriesCheckService.parseAniList(body([titan]), 'L\'attaque des titans')!.original, 34);
    expect(SeriesCheckService.parseAniList(body([naruto]), 'Naruto Gaiden'), isNull);
  });

  test('the check of a series is careful', () async {
    expect(SeriesCheckService.highest({1, 2, 3, 2004}), 3);
    expect(SeriesCheckService.highest({40, 41}), 41);
    expect(SeriesCheckService.highest({}), isNull);
    final service = SeriesCheckService(
        volumes: (_, _) async => {for (var n = 1; n <= 5; n++) n}, client: MockClient((_) async => http.Response('', 500)));
    final check = await service.check('Cycle', manga: true);
    expect((check.published, check.over, check.finished), (5, null, false));
    expect(SeriesCheckService.total(check, stored: 4, last: 6), 6);
    expect(SeriesCheckService.total(const SeriesCheck(), stored: 4, last: 6), 4);
    final down = SeriesCheckService(volumes: (_, _) => throw const SocketException('down'));
    expect(down.check('Cycle'), throwsA(isA<SocketException>()));
  });

  test('weekly copies: one a week, the old ones go, nothing else is touched', () async {
    await add('Livre');
    var today = DateTime(2026, 12, 1, 10);
    final store = _MemoryStore();
    store.files['openshelf-papa.json'] = [1];
    store.files['sauvegarde-fils-2026-01-01.zip'] = [1];
    final folder = Directory(p.join(root.path, 'sauvegardes'))..createSync();
    final keeper = BackupKeeper(DataMigrationService(db), folder, now: () => today);
    expect(await keeper.keepShared(store, 'Papa'), isTrue);
    expect(await keeper.keepHere(), isTrue);
    today = DateTime(2026, 12, 5);
    expect(await keeper.keepShared(store, 'Papa'), isFalse);
    expect(await keeper.keepHere(), isFalse);
    for (var week = 1; week <= 10; week++) {
      today = DateTime(2026, 12, 1 + 7 * week, 10);
      expect(await keeper.keepShared(store, 'Papa'), isTrue);
      expect(await keeper.keepHere(), isTrue);
    }
    expect(BackupKeeper.sorted(store.files.keys, member: 'Papa').length, BackupKeeper.keptShared);
    expect(store.files.keys, containsAll(['openshelf-papa.json', 'sauvegarde-fils-2026-01-01.zip']));
    expect((await keeper.here()).length, BackupKeeper.keptHere);
  });

  test('the shared copy holds nothing private, and restores the rest', () async {
    final id = await game('Catane', details: const GameDetails(minPlayers: 3, maxPlayers: 4, modes: {'team'}, weight: 2.3));
    await (db.update(db.books)..where((b) => b.id.equals(id))).write(const BooksCompanion(notes: Value('ma note')));
    final secret = await add('Secret');
    await library.setPrivate(secret, true);
    final migration = DataMigrationService(db);
    final file = await migration.createBackupFile(
        includeCovers: false, forFamily: true, target: File(p.join(root.path, 'copie.zip')));
    final archive = ZipDecoder().decodeBytes(await file.readAsBytes());
    final text = [for (final f in archive) utf8.decode(f.content as List<int>)].join('\n');
    expect(text, contains('Catane'));
    expect(text, isNot(contains('Secret')));
    expect(text, isNot(contains('ma note')));

    // Restoring over the same library keeps the note.
    await migration.importFromBackup(file, compress: false);
    expect((await db.bookDao.getBook(id))!.notes, 'ma note');
    final other = AppDatabase(NativeDatabase.memory());
    await DataMigrationService(other).importFromBackup(file, compress: false);
    final restored = (await FamilyLibrary(other).load()).items.single;
    expect((restored.book.title, restored.isGame, restored.game.maxPlayers), ('Catane', true, 4));
    expect((restored.game.modes!.single, restored.game.weight), ('team', 2.3));
    await other.close();
  });

  Future<int> volume(FamilyLibrary library, String series, int n) async {
    final id = await db.bookDao
        .insertBook(BooksCompanion.insert(title: '$series, tome $n', author: 'A', status: ReadingStatus.wantToRead));
    await library.setSeriesOf(series, {id: n});
    return id;
  }

  test('new volumes go to the wish list once, and one taken off does not come back', () async {
    var day = DateTime(2026, 12, 1);
    final library = FamilyLibrary(db, now: () => day);
    for (final n in [1, 2, 4]) {
      await volume(library, 'Cycle', n);
    }
    var out = {1, 2, 3, 4, 5, 6};
    var asked = 0;
    final watch = SeriesWatchService(library, SeriesCheckService(volumes: (_, _) async {
      asked++;
      return out;
    }), pause: Duration.zero);
    Future<SeriesInfo> cycle() async => (await library.load()).series.single;

    // Volume 3 was already missing, 5 and 6 came out since.
    expect(await watch.run(), 3);
    var series = await cycle();
    expect(series.total, 6);
    expect(series.follow.source, 'BnF');
    expect([for (final n in [3, 5, 6]) series.volume(n)!.isNewVolume], [true, true, true]);
    final family = await library.load();
    expect([for (final n in [3, 5, 6]) family.isJustOut(series.volume(n)!)], [false, true, true]);
    expect(series.missing, [3, 5, 6]);

    // Not before a week.
    expect(await watch.run(), 0);
    expect(asked, 1);

    await db.bookDao.deleteBook(series.volume(5)!.book.id, pruneEnabled: false);
    day = DateTime(2026, 12, 9);
    out = {...out, 7};
    expect(await watch.run(), 1);
    series = await cycle();
    expect(series.volume(5), isNull);
    expect(series.volume(7)!.place, ItemPlace.wish);

    // Bought: an ordinary volume.
    await library.markBought(series.volume(6)!.book.id);
    expect((await cycle()).volume(6)!.isNewVolume, isFalse);

    await library.stopFollowing('Cycle');
    day = DateTime(2026, 12, 20);
    out = {...out, 8};
    expect(await watch.run(), 0);
    series = await cycle();
    expect((series.volume(7), series.volume(8)), (null, null));
    expect(series.owned, {1, 2, 4, 6});
  });

  test('older missing volumes are offered without the catalogues, once and for good', () async {
    var day = DateTime(2026, 12, 1);
    final library = FamilyLibrary(db, now: () => day);
    final watch = SeriesWatchService(
        library, SeriesCheckService(volumes: (_, _) async => throw Exception('offline')), pause: Duration.zero);
    Future<SeriesInfo> named(String name) async => (await library.load()).series.singleWhere((s) => s.name == name);
    Set<int> wished(SeriesInfo s) =>
        {for (final MapEntry(:key, :value) in s.volumes.entries) if (value.single.place == ItemPlace.wish) key};

    // Checked this week, and nothing after the last volume.
    for (final n in [1, 2, 6]) {
      await volume(library, 'Cycle', n);
    }
    await library.addWish(await volume(library, 'Cycle', 3));
    await library.setSeries('Cycle', total: 6, finished: true);
    await library.setFollow('Cycle', seen: 6, checked: day, published: 6, source: 'BnF');
    // Only borrowed, no longer followed, private, or a magazine.
    await library.addVolumes('Prêtée', author: 'A', from: 2, to: 3, read: true, borrowedFrom: 'Bibliothèque');
    await library.setSeries('Prêtée', total: 5, finished: false);
    await volume(library, 'Arrêtée', 2);
    await library.setSeries('Arrêtée', total: 3, finished: false);
    await library.setFollow('Arrêtée', stopped: true);
    await library.setPrivate(await volume(library, 'Secrète', 2), true);
    await library.setSeries('Secrète', total: 3, finished: false);
    await volume(library, 'Journal', 500);

    expect(await watch.run(), 2);
    expect(wished(await named('Cycle')), {3, 4, 5});
    expect((await named('Prêtée')).volumes.keys, {2, 3});
    expect((await named('Prêtée')).onlyBorrowed, isTrue);
    expect((await named('Cycle')).onlyBorrowed, isFalse);
    for (final name in ['Arrêtée', 'Secrète', 'Journal']) {
      expect((await named(name)).volumes, hasLength(1), reason: name);
    }

    // Not wanted, even once the trash is empty.
    await db.bookDao.deleteBook((await named('Cycle')).volume(4)!.book.id, pruneEnabled: false);
    await FamilyTrash.empty(db);
    expect(await watch.run(), 0);

    // Thrown away before the app noted what it offers.
    await db.bookDao.deleteBook((await named('Cycle')).volume(5)!.book.id, pruneEnabled: false);
    await db.customStatement('DELETE FROM family_offered');
    await library.setOffered('Cycle', {4});
    expect(await watch.run(), 0);
    await FamilyTrash.empty(db);
    expect(await watch.run(), 0);
    expect(wished(await named('Cycle')), {3});
  });

  test('a volume the catalogue forgot is offered with its neighbours', () async {
    final library = FamilyLibrary(db);
    for (var n = 1; n <= 3; n++) {
      await volume(library, 'Cycle', n);
    }
    final watch = SeriesWatchService(
        library, SeriesCheckService(volumes: (_, _) async => {1, 2, 3, 4, 6}), pause: Duration.zero);
    expect(await watch.run(), 3);
    final family = await library.load();
    expect([for (final n in [4, 5, 6]) family.isJustOut(family.series.single.volume(n)!)], [true, true, true]);
  });

  test('what was typed about a series is never lowered, and a finished one is left alone', () async {
    final library = FamilyLibrary(db);
    await volume(library, 'Cycle', 1);
    await library.setSeries('Cycle', total: 9, finished: false);
    final watch = SeriesWatchService(library, SeriesCheckService(volumes: (_, _) async => {1}), pause: Duration.zero);
    await watch.run();
    expect((await library.load()).series.single.total, 9);
    await library.setSeries('Cycle', total: 9, finished: true);
    expect(SeriesWatchService.isDue((await library.load()).series.single, DateTime(2100)), isFalse);
  });

  test('without a network, the check waits for another day', () async {
    final library = FamilyLibrary(db);
    await volume(library, 'Cycle', 1);
    final watch = SeriesWatchService(
        library, SeriesCheckService(volumes: (_, _) async => throw Exception('offline')), pause: Duration.zero);
    expect(await watch.run(), 0);
    expect((await library.load()).series.single.follow.checked, isNull);
  });

  test('starting a book can be undone, and paused ones keep their place', () async {
    final library = FamilyLibrary(db);
    Future<int> add(ReadingStatus status) =>
        db.bookDao.insertBook(BooksCompanion.insert(title: 'T', author: 'A', status: status));
    final a = await add(ReadingStatus.wantToRead);
    await library.addToPile([a]);
    final undo = await library.startReading(a);
    expect((await db.bookDao.getBook(a))!.status, ReadingStatus.reading);
    expect((await library.load()).pile, isEmpty);
    await undo!();
    final book = (await db.bookDao.getBook(a))!;
    expect((book.status, book.startedAt), (ReadingStatus.wantToRead, null));
    expect((await library.load()).pile.single.book.id, a);
    expect(await db.readHistoryDao.getHistoryForBook(a), isEmpty);

    final b = await add(ReadingStatus.paused), c = await add(ReadingStatus.paused);
    await library.addToPile([b]);
    await library.dropPaused();
    expect((await db.bookDao.getBook(b))!.status, ReadingStatus.wantToRead);
    expect((await db.bookDao.getBook(c))!.status, ReadingStatus.reading);
    expect([for (final i in (await library.load()).pile) i.book.id], containsAll([a, b]));
  });

  test('volumes are sorted by number, not letter by letter', () {
    Book book(int id, String title, {String? series, int? n}) => Book(
        id: id,
        title: title,
        author: 'A',
        status: ReadingStatus.read,
        copies: 1,
        createdAt: DateTime(2026),
        mediaType: MediaType.reading,
        collectionName: series,
        collectionNumber: n);
    final books = [
      book(1, 'Naruto, tome 11'),
      book(2, 'Naruto, tome 2'),
      book(3, 'Naruto, tome 1'),
      book(4, 'Akira : fin', series: 'Akira', n: 10),
      book(5, 'Akira : début', series: 'Akira', n: 9),
    ]..applyLibrarySorting(const DisplayPreferences(sortOrder: ['title']));
    expect([for (final b in books) b.id], [5, 4, 3, 2, 1]);
    expect(titleKey('Tome 2').compareTo(titleKey('Tome 10')), lessThan(0));
  });
}
