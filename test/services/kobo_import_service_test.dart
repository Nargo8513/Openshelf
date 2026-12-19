import 'dart:io';

import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:openshelf/services/database.dart';
import 'package:openshelf/services/family_library.dart';
import 'package:openshelf/services/kobo_import_service.dart';

class _User implements QueryExecutorUser {
  @override
  int get schemaVersion => 1;
  @override
  Future<void> beforeOpen(QueryExecutor executor, OpeningDetails details) async {}
}

void main() {
  late Directory folder;
  late AppDatabase db;

  setUp(() async {
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
    folder = await Directory.systemTemp.createTemp('kobo_test');
    db = AppDatabase(NativeDatabase.memory());
  });
  tearDown(() async {
    await db.close();
    await folder.delete(recursive: true);
  });

  /// Same column types as a real e-reader: ContentType is text.
  Future<File> kobo(List<List<Object?>> rows) async {
    final file = File('${folder.path}/KoboReader.sqlite');
    final executor = NativeDatabase(file);
    await executor.ensureOpen(_User());
    await executor.runCustom(
        'CREATE TABLE content (ContentID TEXT, ContentType TEXT, Title TEXT, Attribution TEXT, Description TEXT, '
        'Publisher TEXT, Series TEXT, SeriesNumber TEXT, ISBN TEXT, Language TEXT, ReadStatus INTEGER, '
        'DateLastRead TEXT, LastTimeFinishedReading TEXT, Accessibility INTEGER, BookID TEXT, WordCount INTEGER, '
        'StorePages INTEGER)', const []);
    await executor.runCustom("INSERT INTO content (ContentID, ContentType, BookID, WordCount) VALUES "
        "('2!a', '9', '2', 27200), ('2!b', '9', '2', 27200), ('4!a', '9', '4', 900), ('4!b', '9', '4', 0)", const []);
    for (final row in rows) {
      await executor.runInsert(
          'INSERT INTO content (ContentID, ContentType, Title, Attribution, Description, Series, SeriesNumber, ISBN, '
          'ReadStatus, DateLastRead, LastTimeFinishedReading, Accessibility) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)',
          row);
    }
    await executor.runCustom("UPDATE content SET StorePages = 310 WHERE ContentID = '1'", const []);
    await executor.close();
    return file;
  }

  final rows = [
    ['1', '6', 'Le Dernier Voeu', 'Andrzej Sapkowski,Laurence Dyèvre', '<p>Un <b>résumé</b> &amp; plus</p>',
      'Sorceleur', '1', '9782811205065', 2, '2024-03-02T10:00:00Z', '2024-03-01T10:00:00Z', 1],
    ['2', '6', 'Mansfield Park', 'Jane Austen', null, 'Les Classiques Kobo', null, '1230000123456', 1,
      '2023-01-01T10:00:00.123', null, 1],
    ['3', '6', 'Suggestion', 'X', null, null, null, null, 0, null, null, -1],
    ['file:///mnt/onboard/a.epub', '6', 'Copié', 'Christie, Agatha', null, null, null, null, 0, null, null, -1],
    ['1!chapitre', '9', 'Chapitre', null, null, null, null, null, 0, null, null, 1],
    ['4', '6', 'Mörk', 'Ragnar Jónasson', null, null, null, null, 2, '2025-01-01T10:00:00Z', null, 1],
  ];

  test('only the own books of the e-reader are read', () async {
    final books = await KoboImportService.read(await kobo(rows));
    expect(books.map((b) => b.title), ['Copié', 'Le Dernier Voeu', 'Mansfield Park', 'Mörk']);
    // From the shop, from the words, then unknown: a chapter was not counted.
    expect(books.map((b) => b.pages), [null, 310, 200, null]);
    final wish = books[1];
    expect((wish.author, wish.description, wish.series, wish.seriesNumber, wish.isbn, wish.status, wish.readAt?.toUtc()),
        ('Andrzej Sapkowski, Laurence Dyèvre', 'Un résumé & plus', 'Sorceleur', 1, '9782811205065', ReadingStatus.read,
            DateTime.utc(2024, 3, 1, 10)));
    expect((books[2].series, books[2].isbn, books[2].status, books[2].readAt), (null, null, ReadingStatus.reading, null));
  });

  test('another file is refused', () async {
    final file = File('${folder.path}/x.sqlite')..writeAsStringSync('pas une base');
    await expectLater(KoboImportService.read(file), throwsA(anything));
  });

  test('new books are added once, paper ones only get the reading', () async {
    final library = FamilyLibrary(db);
    final paper = await db.bookDao.insertBook(
        BooksCompanion.insert(title: 'Mork', author: 'Ragnar Jonasson', status: ReadingStatus.wantToRead));
    final service = KoboImportService(db);
    final books = await KoboImportService.read(await kobo(rows));
    final found = await service.candidates(books);
    expect(found.map((c) => c.action), [KoboAction.add, KoboAction.add, KoboAction.add, KoboAction.paper]);
    await service.import(found.skip(1), private: {found[1]});

    final items = {for (final i in (await library.load()).items) i.book.title: i};
    expect(items.keys.toSet(), {'Mork', 'Le Dernier Voeu', 'Mansfield Park'});
    expect((items['Mork']!.book.id, items['Mork']!.readByMe, items['Mork']!.home), (paper, true, 'Chez papa'));
    final wish = items['Le Dernier Voeu']!;
    expect((wish.isPrivate, wish.readByMe, wish.home, wish.book.collectionName, wish.book.collectionNumber),
        (true, true, null, 'Sorceleur', 1));
    expect((await db.readHistoryDao.getHistoryForBook(wish.book.id)).single.finishedAt?.toUtc(), DateTime.utc(2024, 3, 1, 10));
    expect(items['Mansfield Park']!.isPrivate, isFalse);

    expect((await service.candidates(books)).map((c) => c.book.title), ['Copié']);

    // Imported by an earlier version, without its pages.
    await (db.update(db.books)).write(const BooksCompanion(totalPages: Value(null)));
    final again = await service.candidates(books);
    expect(again.map((c) => (c.book.title, c.action)),
        [('Copié', KoboAction.add), ('Le Dernier Voeu', KoboAction.update), ('Mansfield Park', KoboAction.update)]);
    await service.import(again.skip(1));
    expect((await db.bookDao.getBook(wish.book.id))!.totalPages, 310);
  });

  test('refused or deleted books are not offered again', () async {
    final service = KoboImportService(db);
    final books = await KoboImportService.read(await kobo(rows));
    final found = await service.candidates(books);
    KoboCandidate named(List<KoboCandidate> list, String title) => list.singleWhere((c) => c.book.title == title);
    await service.ignore([named(found, 'Copié')]);
    await service.import([named(found, 'Mansfield Park'), named(found, 'Mörk')]);
    final stored = (await db.select(db.books).get()).singleWhere((b) => b.title == 'Mansfield Park');
    await db.bookDao.deleteBook(stored.id, pruneEnabled: false);

    final again = await service.candidates(books);
    expect({for (final c in again) if (c.ignored) c.book.title}, {'Copié', 'Mansfield Park'});
    expect({for (final c in again) if (!c.ignored) c.book.title}, {'Le Dernier Voeu'});
    await service.restore(named(again, 'Copié'));
    expect(named(await service.candidates(books), 'Copié').ignored, isFalse);
  });
}
