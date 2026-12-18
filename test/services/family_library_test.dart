import 'dart:convert';

import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:openshelf/controllers/undated_reads_controller.dart';
import 'package:openshelf/services/database.dart';
import 'package:openshelf/services/family_library.dart';
import 'package:openshelf/services/game_lookup_service.dart';
import 'package:openshelf/services/supabase_store.dart';
import 'package:openshelf/services/webdav_client.dart';
import 'package:openshelf/utils/book_groups.dart';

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

  test('books are grouped by author and by collection', () async {
    Future<void> insert(String title, String author, {String? collection, int? number}) => db.bookDao.insertBook(
        BooksCompanion.insert(title: title, author: author, status: ReadingStatus.read,
            collectionName: Value(collection), collectionNumber: Value(number)));
    await insert('B', 'Ragnar Jónasson', collection: 'Série', number: 10);
    await insert('A', 'Ragnar Jonasson, Yann', collection: 'série', number: 2);
    await insert('C', '');
    final books = await db.select(db.books).get();
    expect(groupBooks(books, byAuthor: true).map((g) => '${g.name}:${g.books.length}'), ['Ragnar Jónasson:2', 'Yann:1', ':1']);
    final series = groupBooks(books, byAuthor: false);
    expect(series.map((g) => g.name), ['Série', '']);
    expect(series.first.books.map((b) => b.title), ['A', 'B']);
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
}
