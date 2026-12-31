import 'dart:convert';

import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:openshelf/controllers/undated_reads_controller.dart';
import 'package:openshelf/models/book_search_result.dart';
import 'package:openshelf/services/bgg_service.dart';
import 'package:openshelf/services/daos/book_dao.dart';
import 'package:openshelf/services/database.dart';
import 'package:openshelf/services/family_library.dart';
import 'package:openshelf/services/game_lookup_service.dart';
import 'package:openshelf/services/supabase_store.dart';
import 'package:openshelf/services/webdav_client.dart';
import 'package:openshelf/utils/book_classes.dart';
import 'package:openshelf/utils/book_groups.dart';
import 'package:openshelf/utils/game_draw.dart';
import 'package:openshelf/views/family/volume_picker.dart';

void main() {
  late AppDatabase db;
  late FamilyLibrary library;
  var clock = DateTime(2026, 12, 1);

  setUp(() {
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
    db = AppDatabase(NativeDatabase.memory());
    library = FamilyLibrary(db, now: () => clock = clock.add(const Duration(minutes: 1)));
  });
  tearDown(() => db.close());

  Future<int> add(String title, {String? isbn, OwnershipStatus? ownership}) => db.bookDao.insertBook(BooksCompanion.insert(
      title: title, author: 'A', status: ReadingStatus.wantToRead, isbn: Value(isbn), ownershipStatus: Value(ownership)));
  Future<FamilyItem> item(int id) async => (await library.load()).items.singleWhere((i) => i.book.id == id);

  test('a borrowed book is due, late, then hidden once returned', () async {
    final id = await add('Livre');
    expect((await item(id)).place, ItemPlace.owned);
    await library.borrow(id, person: 'Bibliothèque', due: DateTime(2026, 12, 20));
    final loan = await item(id);
    expect((loan.place, loan.person, loan.due), (ItemPlace.borrowed, 'Bibliothèque', DateTime(2026, 12, 20)));
    expect(loan.isLate(DateTime(2026, 12, 20, 18)), isFalse);
    expect(loan.isLate(DateTime(2026, 12, 21)), isTrue);
    expect(await library.hiddenBookIds(), isEmpty);
    await library.giveBack(id);
    final returned = await item(id);
    expect((returned.place, returned.person, returned.due), (ItemPlace.returned, 'Bibliothèque', null));
    expect(await library.hiddenBookIds(), {id});
  });

  test('a lent book gets its previous status back', () async {
    final id = await add('Livre');
    await library.markBought(id);
    await library.lend(id, person: 'Marc');
    expect(((await item(id)).place, (await item(id)).person), (ItemPlace.lent, 'Marc'));
    await library.recover(id);
    expect((await item(id)).place, ItemPlace.owned);
    expect((await db.bookDao.getBook(id))!.ownershipStatus, OwnershipStatus.bought);
  });

  test('back from a loan, or bought: both can be undone', () async {
    final id = await add('Livre');
    await library.markBought(id);
    await library.lend(id, person: 'Marc', due: DateTime(2027, 1, 5));
    final loan = await item(id);
    final lentAgain = (await library.recover(id))!;
    expect((await item(id)).place, ItemPlace.owned);
    await lentAgain();
    final back = await item(id);
    expect((back.place, back.person, back.due, back.since), (ItemPlace.lent, 'Marc', DateTime(2027, 1, 5), loan.since));
    await lentAgain();
    expect(await db.ownershipDao.watchLogForBook(id).first, hasLength(2));

    final wish = await add('Envie');
    await library.addWish(wish, member: 'Ann');
    await library.addCategory(wish, FamilyLibrary.newVolumeCategory);
    final wanted = await item(wish);
    final undo = await library.markBought(wish, home: 'Chez maman');
    expect(((await item(wish)).place, (await item(wish)).home), (ItemPlace.owned, 'Chez maman'));
    await undo();
    final again = await item(wish);
    expect((again.place, again.home, again.isNewVolume), (ItemPlace.wish, wanted.home, true));
    expect(again.wantedBy, wanted.wantedBy);
    expect((await db.bookDao.getBook(wish))!.ownershipStatus, isNull);
  });

  test('our own book marked as returned stays visible', () async {
    final id = await add('Livre');
    await library.markBought(id);
    await library.borrow(id, person: 'Marc');
    await library.giveBack(id);
    expect((await item(id)).place, ItemPlace.owned);
    expect(await library.hiddenBookIds(), isEmpty);
  });

  test('wish list', () async {
    final id = await add('Catane');
    await library.addCategory(id, FamilyLibrary.gameCategory);
    await library.addWish(id, member: 'Papa');
    await library.setWantedBy(id, 'Fils', true);
    var wish = await item(id);
    expect((wish.place, wish.isGame, wish.wantedBy.join(',')), (ItemPlace.wish, true, 'Fils,Papa'));
    expect(await library.hiddenBookIds(), {id});
    await library.setWantedBy(id, 'Papa', false);
    expect((await item(id)).wantedBy, ['Fils']);
    await library.markBought(id);
    wish = await item(id);
    expect((wish.place, wish.isGame, wish.wantedBy.length), (ItemPlace.owned, true, 0));
    expect(await library.hiddenBookIds(), isEmpty);
  });

  test('series progress', () {
    (int, int?, String) of(List<int> read, {int? total}) {
      final p = SeriesProgress.of(read, total: total);
      return (p.last, p.next, p.gaps.join(','));
    }

    expect(of([]), (0, 1, ''));
    expect(of([1, 2, 3, 4, 6, 7]), (7, 8, '5'));
    expect(of([1, 2], total: 2), (2, null, ''));
    expect(of([1, 2], total: 12), (2, 3, ''));
  });

  test('several volumes at once, without duplicates', () async {
    expect(await library.addVolumes('Thorgal', author: 'Van Hamme', from: 1, to: 7, read: true, borrowedFrom: 'Bibliothèque'), 7);
    expect(await library.addVolumes('Thorgal', author: 'Van Hamme', from: 5, to: 8, read: false), 1);
    await library.setSeries('Thorgal', total: 12, finished: false);
    final series = (await library.load()).series.single;
    expect((series.mine.last, series.mine.next, series.total, series.author), (7, 8, 12, 'Van Hamme'));
    expect(series.volume(1)!.place, ItemPlace.returned);
    expect(series.volume(8)!.place, ItemPlace.owned);
    expect((await library.hiddenBookIds()).length, 7);
    await expectLater(library.addVolumes('X', author: '', from: 3, to: 1, read: true), throwsArgumentError);
  });

  test('volumes read without a date count in the statistics', () async {
    await library.addVolumes('One Piece', author: 'Oda', from: 1, to: 3, read: true);
    await library.addVolumes('Naruto', author: 'Kishimoto', from: 1, to: 2, read: false);
    await (db.update(db.books)).write(const BooksCompanion(totalPages: Value(200)));
    await library.setRead(await add('Daté'), true);
    final books = await db.select(db.books).get();
    final history = await db.readHistoryDao.watchAllHistory().first;
    final undated = undatedReads(books, history);
    expect(undated.length, 3);
    expect(undatedPages(undated, history), 600);
  });

  test('pages found after the reading still count', () async {
    final id = await add('Kobo');
    await library.setRead(id, true, at: DateTime(2024, 5, 6));
    final game = await add('Jeu');
    await library.setRead(game, true, at: DateTime(2024, 5, 6));
    await (db.update(db.books)).write(const BooksCompanion(totalPages: Value(300)));
    final books = await db.select(db.books).get();
    final history = await db.readHistoryDao.watchAllHistory().first;
    expect(allPagesRead(books, history, games: {game}), 300);
    expect(periodPagesRead(books, history, const [], (d) => d.year == 2024, games: {game}), 300);
    expect(periodPagesRead(books, history, const [], (d) => d.year == 2026, games: {game}), 0);
  });

  test('one tap marks as read, another takes it back', () async {
    final id = await add('Livre');
    await library.setRead(id, true);
    var book = (await db.bookDao.getBook(id))!;
    expect((book.status, book.finishedAt != null), (ReadingStatus.read, true));
    expect((await db.readHistoryDao.getHistoryForBook(id)).single.finishedAt, isNotNull);
    await library.setRead(id, true);
    expect((await db.readHistoryDao.getHistoryForBook(id)).length, 1);
    await library.setRead(id, false);
    book = (await db.bookDao.getBook(id))!;
    expect((book.status, book.finishedAt), (ReadingStatus.wantToRead, null));
    expect(await db.readHistoryDao.getHistoryForBook(id), isEmpty);
  });

  test('games have their own details and list', () async {
    final id = await add('Catane');
    await add('Livre');
    await library.addCategory(id, FamilyLibrary.gameCategory);
    await library.setGame(id, const GameDetails(minPlayers: 3, maxPlayers: 4, minutes: 75, age: 10));
    expect(await library.gameIds(), {id});
    final game = (await item(id)).game;
    expect((game.minutes, game.age, game.playableBy(2), game.playableBy(4), game.playableBy(5)), (75, 10, false, true, false));
    expect(const GameDetails().playableBy(2), isFalse);
  });

  test('books are grouped by series and by author', () async {
    Future<void> insert(String title, String author, {String? collection, int? number, String? translator}) =>
        db.bookDao.insertBook(BooksCompanion.insert(
            title: title, author: author, status: ReadingStatus.read, translator: Value(translator),
            collectionName: Value(collection), collectionNumber: Value(number)));
    await insert('Deux millions d\'années', 'Riichirō Inagaki, Boichi', collection: 'Dr. Stone', number: 10);
    await insert('Dr. Stone', 'Riichiro Inagaki, Boichi', collection: 'dr. stone', number: 2);
    await insert('Final battle', 'Riichirō Inagaki', collection: 'Dr. Stone', number: 9);
    await insert('Origin', 'Boichi');
    await insert('La cité des jarres', 'Arnaldur Indridason, Éric Boury', collection: 'Points', translator: 'Éric Boury');
    await insert('Mörk', 'Ragnar Jonasson');
    await insert('Sótt', 'Ragnar Jónasson');
    await insert('1984', '');
    final books = await db.select(db.books).get();

    final mixed = mixedEntries(books)..sort((a, b) => a.key.compareTo(b.key));
    expect(mixed.map((g) => '${g.letter} ${g.name} ${g.books.length}'),
        ['# 1984 1', 'C La cité des jarres 1', 'D Dr. Stone 3', 'M Mörk 1', 'O Origin 1', 'S Sótt 1']);
    expect(mixed[2].books.map((b) => b.collectionNumber), [2, 9, 10]);
    // A filter that leaves one volume still shows the whole series.
    final one = mixedEntries([books.first], all: books);
    expect((one.single.isSeries, one.single.books.length), (true, 3));
    expect(seriesEntries(books).map((g) => g.name), ['Dr. Stone', 'Points']);

    expect(authorEntries(books).map((g) => '${g.name}:${g.books.length}'),
        ['Boichi:1', 'Riichirō Inagaki, Boichi:3', 'Arnaldur Indridason:1', 'Ragnar Jónasson:2', ':1']);
    expect(authorKey('Jean Van Hamme'), 'van hamme jean');
    expect(titleKey('L\'Anomalie'), 'anomalie');
    expect(numberRanges([1, 2, 3, 5, 7, 8]), '1 à 3, 5, 7, 8');
  });

  test('a universe gathers series and single books, and the next volumes follow', () async {
    await library.addVolumes('Le Triangle secret', author: 'A', from: 1, to: 2, read: false);
    await library.addVolumes('INRI', author: 'A', from: 1, to: 2, read: false);
    await library.addVolumes('Autre', author: 'A', from: 1, to: 2, read: false);
    final alone = await add('Hertz');
    int volume(FamilyData d, String series) => d.series.singleWhere((s) => s.name == series).volumes[1]!.single.book.id;
    var data = await library.load();
    Future<List<BookGroup>> cards() async {
      final books = await db.select(db.books).get();
      return withUniverses(mixedEntries(books), books, (await library.load()).universes);
    }

    // One volume is enough for its series. Alone, it keeps its own card.
    await library.setUniverse('Triangle  secret ', [volume(data, 'INRI')]);
    expect((await cards()).map((g) => g.isUniverse), everyElement(isFalse));
    final undo = await library.setUniverse('triangle SECRET', [volume(data, 'Le Triangle secret'), alone]);
    data = await library.load();
    expect(data.universeNames, ['Triangle secret']);
    expect(data.universeSize('Triangle secret'), 3);
    final universe = (await cards()).singleWhere((g) => g.isUniverse);
    expect((await cards()).length, 2);
    expect(universe.parts.map((p) => p.name), ['INRI', 'Le Triangle secret', 'Hertz']);
    expect(universe.books.length, 5);
    expect(FamilyLibrary.isInternal('Univers : Triangle secret'), isTrue);

    await library.addVolumes('INRI', author: 'A', from: 3, to: 3, read: false);
    expect((await cards()).singleWhere((g) => g.isUniverse).books.length, 6);

    // All of it renamed: the series of that name now comes first.
    await library.setUniverse('Le Triangle Secret', data.universes.keys);
    data = await library.load();
    expect(data.universeNames, ['Le Triangle Secret']);
    expect((await cards()).singleWhere((g) => g.isUniverse).parts.first.name, 'Le Triangle secret');

    await undo();
    expect((await library.load()).universes.values.toSet(), {'Le Triangle Secret'});
    expect((await cards()).any((g) => g.isUniverse), isFalse);

    // A single book that becomes a volume keeps its universe, until its
    // series is taken out.
    await library.setUniverse('Le Triangle secret', [alone]);
    await library.setSeriesOf('Hertz', {alone: 1});
    expect((await library.load()).universes[alone], 'Le Triangle Secret');
    await library.setUniverse(null, [alone]);
    expect((await library.load()).universes[alone], isNull);
  });

  test('each book is in one house, and an e-book in none', () async {
    final id = await add('Livre');
    expect((await item(id)).home, 'Chez papa');
    await library.setHome(id, 'Chez maman');
    await library.setHome(id, 'Chez grand-maman');
    expect((await item(id)).home, 'Chez grand-maman');
    expect((await item(id)).categories, {'Chez grand-maman'});
    await library.setHome(id, 'Chez papa');
    expect((await item(id)).categories, isEmpty);
    await (db.update(db.books)).write(const BooksCompanion(bookFormat: Value(BookFormat.digital)));
    expect(((await item(id)).home, (await item(id)).canBeLent), (null, false));
    expect(FamilyLibrary.homeName('chez  Paul'), 'Chez Paul');
    expect(FamilyLibrary.homeName(' '), isNull);
  });

  test('a reading without a date does not invent one', () async {
    final id = await add('Livre');
    await library.setRead(id, true, dated: false);
    final book = (await db.bookDao.getBook(id))!;
    expect((book.status, book.finishedAt), (ReadingStatus.read, null));
    expect(await db.readHistoryDao.getHistoryForBook(id), isEmpty);
    await library.setRead(id, false);
    await library.setRead(id, true, at: DateTime(2024, 5, 6));
    expect((await db.bookDao.getBook(id))!.finishedAt, DateTime(2024, 5, 6));
  });

  test('several records edited at once keep their own categories', () async {
    final id = await add('Livre');
    await library.setHome(id, 'Chez maman');
    final tag = await db.tagDao.getOrCreateCategory('Polar');
    await db.bookDao.bulkUpdateBooks([id], BulkEditData(updateTags: true, tagIds: [tag]), pruneEnabled: false);
    expect((await item(id)).categories, {'Chez maman', 'Polar'});
  });

  test('codes are compared whatever their form', () async {
    await add('Petit Prince', isbn: '2-07-061275-9');
    expect((await library.findByCode('9782070612758'))!.book.title, 'Petit Prince');
    expect(await library.findByCode('9782070612759'), isNull);
    expect(FamilyLibrary.normalizeCode('0019962194719'), '19962194719');
  });

  test('game lookup', () async {
    final service = GameLookupService(client: MockClient((request) async {
      expect(request.url.toString(), 'https://api.gameupc.com/test/upc/019962194719');
      return http.Response(
          jsonEncode({
            'bgg_info': [
              {'name': 'Autre', 'confidence': 20},
              {'name': 'Gloomhaven', 'confidence': 96, 'image_url': 'https://cf.geekdo-images.com/a.jpg'},
              {'id': 3},
            ],
          }),
          200);
    }));
    final found = await service.find('0019962194719');
    expect(found.map((g) => g.name), ['Gloomhaven', 'Autre']);
    expect(found.first.imageUrl, 'https://cf.geekdo-images.com/a.jpg');
    expect(GameLookupService.parse('{"status":"ok"}'), isEmpty);
  });

  test('the copy of this house is found first, and a purchase goes there', () async {
    await add('A', isbn: '9782070612758');
    final other = await add('A', isbn: '9782070612758');
    await library.setHome(other, 'Chez maman');
    expect((await library.findByCode('9782070612758', home: 'Chez maman'))!.book.id, other);
    expect((await library.findByCode('9782070612758', home: 'Chez papa'))!.book.id, isNot(other));
    final wish = await add('B');
    await library.addWish(wish);
    await library.markBought(wish, home: 'Chez maman');
    expect(((await item(wish)).place, (await item(wish)).home), (ItemPlace.owned, 'Chez maman'));
  });

  test('the list to sell empties itself once sold', () async {
    final id = await add('A');
    await library.setForSale(id, true);
    expect(((await item(id)).forSale, (await item(id)).place), (true, ItemPlace.owned));
    expect(await library.hiddenBookIds(), isEmpty);
    await library.partWith(id, given: false, person: 'Léa');
    await library.takeBack(id);
    expect((await item(id)).forSale, isFalse);
    await library.setForSale(id, true);
    await library.setForSale(id, false);
    expect((await item(id)).forSale, isFalse);
  });

  test('sold or given away, then back', () async {
    final id = await add('Vieux livre');
    await library.setRead(id, true, at: DateTime(2024, 5, 6));
    await library.partWith(id, given: true, person: 'Léa');
    final gone = await item(id);
    expect((gone.place, gone.given, gone.person, gone.readByMe), (ItemPlace.gone, true, 'Léa', true));
    expect(await library.hiddenBookIds(), {id});
    await library.takeBack(id);
    expect((await item(id)).place, ItemPlace.owned);
    await library.partWith(id, given: false);
    expect(((await item(id)).place, (await item(id)).given), (ItemPlace.gone, false));
  });

  test('the pile is first in, first out, and a started book leaves it', () async {
    final a = await add('A'), b = await add('B'), c = await add('C');
    await library.addToPile([b]);
    await library.addToPile([a, c]);
    await library.addToPile([b]);
    Future<List<String>> pile() async => [for (final i in (await library.load()).pile) i.book.title];
    expect(await pile(), ['B', 'A', 'C']);
    await library.startReading(a);
    expect(await pile(), ['B', 'C']);
    expect((await item(a)).book.status, ReadingStatus.reading);
    expect((await db.readHistoryDao.getHistoryForBook(a)).single.finishedAt, isNull);
    await library.setRead(b, true);
    await library.removeFromPile(c);
    expect(await pile(), isEmpty);
    expect((await item(c)).isUnread, isTrue);
    await library.addToPile([c]);
    expect(await pile(), ['C']);
  });

  test('the volumes to lend are those of this house first', () async {
    Future<int> volume(int n, {String? home, bool lent = false}) async {
      final id = await add('S $n');
      await library.setVolume(id, 'S', n);
      if (home != null) await library.setHome(id, home);
      if (lent) await library.lend(id, person: 'Léa');
      return id;
    }

    final first = await volume(1);
    await volume(2, home: 'Chez maman');
    final second = await volume(2);
    final away = await volume(3, home: 'Chez maman');
    await volume(4, lent: true);
    final volumes = volumesOf((await library.load()).series.single, 'Chez papa');
    expect(volumes.map((v) => v.$1), [1, 2, 3, 4]);
    expect(volumes.take(3).map((v) => v.$2.book.id), [first, second, away]);
    expect(volumes.last.$2.canBeLent, isFalse);
  });

  test('a game saved as a book can be moved, and back', () async {
    final id = await add('Dixit');
    await library.addCategory(id, 'Cadeau');
    await library.setClasses(id, const BookClass('Roman'));
    await library.setIsGame(id, true);
    expect((await item(id)).categories, {'Cadeau', FamilyLibrary.gameCategory});
    expect((await item(id)).isGame, isTrue);
    await library.setIsGame(id, false);
    expect((await item(id)).categories, {'Cadeau'});
  });

  test('a game is drawn among those that fit', () async {
    Future<int> game(String title, GameDetails details) async {
      final id = await add(title);
      await library.addCategory(id, FamilyLibrary.gameCategory);
      await library.setGame(id, details);
      return id;
    }

    final short = await game('Court', const GameDetails(minPlayers: 2, maxPlayers: 4, minutes: 20));
    final other = await game('Autre', const GameDetails(minPlayers: 2, maxPlayers: 5, minutes: 30));
    await game('Long', const GameDetails(minPlayers: 2, maxPlayers: 4, minutes: 120));
    final blank = await game('Inconnu', const GameDetails());
    final lent = await game('Prêté', const GameDetails(minPlayers: 2, maxPlayers: 4, minutes: 20));
    await library.lend(lent, person: 'Léa');
    final away = await game('Ailleurs', const GameDetails(minPlayers: 2, maxPlayers: 4, minutes: 20));
    await library.setHome(away, 'Chez maman');
    await add('Un livre');

    final items = (await library.load()).items;
    expect(GameDraw.atHand(items).map((g) => g.book.id), isNot(contains(lent)));
    final near = GameDraw.atHand(items, home: 'Chez papa');
    expect(near.map((g) => g.book.id), isNot(contains(away)));
    final fitting = [for (final g in near) if (GameDraw.fits(g, players: 3, minutes: 30)) g];
    expect(fitting.map((g) => g.book.id).toSet(), {short, other});
    expect([for (final g in near) if (GameDraw.lacksDetails(g, players: 3)) g.book.id], [blank]);

    final draw = GameDraw();
    final first = draw.next(fitting);
    final second = draw.next(fitting, current: first);
    final third = draw.next(fitting, current: second);
    expect({first!.book.id, second!.book.id}, {short, other});
    expect(third!.book.id, isNot(second.book.id));
    expect(draw.next(const []), isNull);
  });

  test('type and genres follow the series', () async {
    final first = await add('Naruto 1');
    await library.setVolume(first, 'Naruto', 1);
    await library.addCategory(first, 'Cadeau');
    await library.setClasses(first, const BookClass('Manga', {'Humour', 'Aventure'}));
    expect((await item(first)).classes.label, 'Manga · Aventure, Humour');
    final second = await add('Naruto 2');
    await library.setVolume(second, 'Naruto', 2);
    await library.setClasses(second, const BookClass('BD'));
    final third = await add('Naruto 3');
    await library.setVolume(third, 'Naruto', 3);
    // Nothing chosen by hand is replaced.
    expect(await library.spreadClasses(), 2);
    expect((await item(second)).classes.kind, 'BD');
    expect((await item(second)).classes.genres, {'Aventure', 'Humour'});
    expect((await item(third)).classes.genres, {'Aventure', 'Humour'});
    expect(await library.spreadClasses(), 0);
    await library.setClasses(first, const BookClass('Roman'));
    expect((await item(first)).categories, {'Cadeau', 'Roman'});
  });

  test('a genre added by the family', () async {
    final id = await add('Mon potager');
    final genre = BookClass.newGenre(' jardinage ', BookClass.allGenres)!;
    expect(genre, 'Jardinage');
    await library.setClasses(id, BookClass('Documentaire', {genre, 'Cuisine'}));
    expect((await item(id)).categories, {'Documentaire', 'Cuisine', 'Genre : Jardinage'});
    final stored = (await item(id)).classes;
    expect(stored.label, 'Documentaire · Cuisine, Jardinage');
    final genres = BookClass.genresOf([stored]);
    expect(genres.last, 'Jardinage');
    // Typed again, it is the same one.
    expect(BookClass.newGenre('JARDINAGE', genres), 'Jardinage');
    expect(BookClass.newGenre('policier', genres), 'Policier');
    expect(BookClass.newGenre('  ', genres), isNull);
    await library.setClasses(id, const BookClass('Documentaire'));
    expect((await item(id)).categories, {'Documentaire'});
  });

  test('type and genres from the catalogues', () {
    expect(BookClass.guess(const BookSearchResult(title: 'T', authors: [], source: 'BnF', categories: ['Cuisine (légumes)'])).label,
        'Documentaire · Cuisine');
    BookClass guess(List<String> categories, {String? publisher, String? language}) => BookClass.guess(BookSearchResult(
        title: 'T', authors: const [], source: 'BnF', publisher: publisher, originalLanguage: language, categories: categories));
    expect(guess(['roman', 'Points', 'policier']).label, 'Roman · Policier');
    expect(guess(['Bandes dessinées'], language: 'ja').kind, 'Manga');
    expect(guess(['Bandes dessinées'], language: 'fr').kind, 'BD');
    expect(guess([], publisher: 'Ki-oon').kind, 'Manga');
    expect(guess(['Fiction / Science Fiction / Space Opera']).label, 'Roman · SF');
    expect(guess(['Juvenile Nonfiction']).kind, 'Jeunesse');
    expect(guess(['Nouvelles aventures']).kind, isNull);
    expect(guess(['Fiction / Romance']).label, 'Roman · Romance');
    expect(guess([]).isEmpty, isTrue);
  });

  test('BoardGameGeek fills the missing details only', () async {
    const search = '<items total="2"><item type="boardgame" id="13"><name type="alternate" value="Les Colons &amp; Cie"/>'
        '</item><item type="boardgame" id="99"><name type="primary" value="Les Colons &amp; Cie 2"/></item></items>';
    const things = '<items><item type="boardgame" id="13"><thumbnail>https://x/t.jpg</thumbnail>'
        '<name type="primary" sortindex="1" value="Catan" /><yearpublished value="1995" />'
        '<minplayers value="3" /><maxplayers value="4" /><playingtime value="120" /><minage value="0" />'
        '<link type="boardgamedesigner" id="11" value="Klaus Teuber" /></item></items>';
    final calls = <String>[];
    final service = BggService('secret', pause: Duration.zero, client: MockClient((request) async {
      expect(request.url.host, 'boardgamegeek.com');
      expect(request.headers['Authorization'], 'Bearer secret');
      calls.add(request.url.path);
      return http.Response(request.url.path.endsWith('search') ? search : things, 200);
    }));
    final found = await service.search('Les colons & cie');
    expect(found.map((g) => g.id), [13, 99]);
    expect((found.first.name, found.first.designers, found.first.year), ('Les Colons & Cie', 'Klaus Teuber', 1995));
    expect(found.first.details.age, isNull);

    final id = await add('Les Colons & Cie');
    await library.addCategory(id, FamilyLibrary.gameCategory);
    await library.setGame(id, const GameDetails(minutes: 75));
    final unknown = await add('Autre');
    await library.addCategory(unknown, FamilyLibrary.gameCategory);
    calls.clear();
    final games = (await library.load()).items.where(BggService.isIncomplete).toList();
    expect(await service.complete(library, games), 1);
    expect(calls, ['/xmlapi2/search', '/xmlapi2/search', '/xmlapi2/thing']);
    final game = (await item(id)).game;
    expect((game.minPlayers, game.maxPlayers, game.minutes), (3, 4, 75));
    expect((await item(unknown)).game.isEmpty, isTrue);

    final refused = BggService('x', client: MockClient((_) async => http.Response('', 401)));
    await expectLater(refused.search('a'), throwsA(isA<BggTokenException>()));
  });

  test('folders are listed without the current one', () async {
    final client = WebDavClient(Uri.parse('https://1.connect.kdrive.infomaniak.com/'),
        user: 'a', password: 'b', client: MockClient((_) async => http.Response('''
<d:multistatus xmlns:d="DAV:">
<d:response><d:href>/</d:href><d:propstat><d:prop><d:resourcetype><d:collection/></d:resourcetype></d:prop></d:propstat></d:response>
<d:response><d:href>/Livres/</d:href><d:propstat><d:prop><d:resourcetype><d:collection/></d:resourcetype></d:prop></d:propstat></d:response>
<d:response><d:href>/Common%20documents/</d:href><d:propstat><d:prop><d:resourcetype><d:collection/></d:resourcetype></d:prop></d:propstat></d:response>
<d:response><d:href>/photo.jpg</d:href><d:propstat><d:prop><d:resourcetype/></d:prop></d:propstat></d:response>
</d:multistatus>''', 207)));
    expect(await client.subfolders(), [['Common documents'], ['Livres']]);
    expect(await client.list(), {'Livres', 'Common documents', 'photo.jpg'});
  });

  test('Supabase storage', () async {
    final files = <String, List<int>>{};
    final store = SupabaseStore(Uri.parse('https://abc.supabase.co'),
        apiKey: 'sb_publishable_x', user: 'a@b.ch', password: 'ok', client: MockClient((request) async {
      expect(request.headers['apikey'], 'sb_publishable_x');
      final path = request.url.path;
      if (path == '/auth/v1/token') {
        return jsonDecode(request.body)['password'] == 'ok'
            ? http.Response('{"access_token":"jwt"}', 200)
            : http.Response('{}', 400);
      }
      expect(request.headers['Authorization'], 'Bearer jwt');
      if (path == '/storage/v1/object/list/livres') {
        return http.Response(jsonEncode([for (final n in files.keys) {'name': n}]), 200);
      }
      final name = request.url.pathSegments.last;
      if (request.method == 'POST') {
        expect(path, '/storage/v1/object/livres/$name');
        expect(request.headers['x-upsert'], 'true');
        files[name] = request.bodyBytes;
        return http.Response('{}', 200);
      }
      expect(path, '/storage/v1/object/authenticated/livres/$name');
      return files.containsKey(name) ? http.Response.bytes(files[name]!, 200) : http.Response('{}', 400);
    }));
    expect(await store.get('a.json'), isNull);
    await store.put('a.json', [1, 2], contentType: 'application/json');
    expect(await store.list(), {'a.json'});
    expect(await store.get('a.json'), [1, 2]);
  });

  test('volumes said to be ours leave the wish list, and those here stay as they are', () async {
    await library.addVolumes('Cycle', author: 'A', from: 2, to: 3, read: false, wish: true);
    await library.addVolumes('Cycle', author: 'A', from: 1, to: 1, read: false);
    await library.addVolumes('Cycle', author: 'A', from: 5, to: 5, read: true, borrowedFrom: 'Bibliothèque');
    final added = await library.receiveVolumes('cycle', {1, 2, 4, 5},
        author: 'A', arrival: const Arrival(ItemPlace.owned, read: true));
    expect((added.all.length, added.changed), (4, 3));
    final series = (await library.load()).series.single;
    expect(series.owned, {1, 2, 4, 5});
    expect(series.volume(3)!.place, ItemPlace.wish);
    expect(series.volume(1)!.readByMe, isFalse);
    expect(series.volume(2)!.readByMe, isTrue);
    expect(series.volumes.values.every((v) => v.length == 1), isTrue);
  });

  test('a box set is known by its own barcode, and its category stays hidden', () async {
    final added = await library.receiveVolumes('Cycle', {1, 2},
        author: '', arrival: Arrival(ItemPlace.borrowed, person: 'Bibliothèque', due: DateTime(2027, 1, 20)));
    for (final id in added.all) {
      await library.setBox(id, '3-558380-000001');
    }
    final items = (await library.load()).items;
    expect(FamilyLibrary.inBox(items, '3558380000001'), hasLength(2));
    expect(FamilyLibrary.inBox(items, '3558380000002'), isEmpty);
    expect(items.every((i) => i.place == ItemPlace.borrowed && i.due == DateTime(2027, 1, 20)), isTrue);
    expect(items.first.categories.where((c) => !FamilyLibrary.isInternal(c)), isEmpty);
  });
}
