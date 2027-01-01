import 'dart:convert';

import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:openshelf/services/bnf_service.dart';
import 'package:openshelf/services/book_search_service.dart';
import 'package:openshelf/models/book_search_result.dart';
import 'package:openshelf/models/app_settings.dart';
import 'package:openshelf/services/database.dart';
import 'package:openshelf/services/family_library.dart';
import 'package:openshelf/services/record_refresh_service.dart';
import 'package:openshelf/utils/text_fold.dart';

String field(String tag, Map<String, String> subs, {String ind2 = ' '}) =>
    '<mxc:datafield tag="$tag" ind1=" " ind2="$ind2">'
    '${subs.entries.map((e) => '<mxc:subfield code="${e.key}">${e.value}</mxc:subfield>').join()}</mxc:datafield>';

String response(List<String> fields) =>
    '<srw:searchRetrieveResponse xmlns:srw="x"><srw:records><srw:record><srw:recordData>'
    '<mxc:record format="Unimarc" type="Bibliographic" xmlns:mxc="y"><mxc:leader>x</mxc:leader>${fields.join('\n')}</mxc:record>'
    '</srw:recordData></srw:record></srw:records></srw:searchRetrieveResponse>';

final essay = response([
  field('010', {'a': '978-2-213-73644-0', 'b': 'br', 'd': '20,90 EUR'}),
  field('101', {'a': 'fre'}),
  field('200', {'a': 'Je jure de dire toute la vérité'}),
  field('210', {'a': 'Paris', 'c': 'Fayard', 'd': 'DL 2026'}),
  field('215', {'a': '1 volume/312 pages', 'd': '22 cm'}),
  field('330', {'a': 'Présentation &amp; résumé'}),
  field('702', {'a': 'Alloncle', 'b': 'Charles', 'c': 'Auteur du texte'}, ind2: '|'),
]);

void main() {
  test('a recent book', () {
    final b = BnfService.parse(essay, '9782213736440')!;
    expect((b.title, b.authors.single, b.publisher, b.publishYear, b.pageCount, b.language, b.description, b.series),
        ('Je jure de dire toute la vérité', 'Charles Alloncle', 'Fayard', 2026, 312, 'fr', 'Présentation & résumé', null));
    expect(b.format, BookFormat.paperback);
  });

  test('a manga with its volume and translator', () {
    final b = BnfService.parse(
        response([
          field('200', {'a': 'One Piece', 'h': '56', 'f': 'Eiichiro Oda'}),
          field('210', {'c': 'Glénat', 'd': '2011'}),
          field('215', {'a': '1 vol. (non paginé [208 p.])'}),
          field('461', {'t': 'One piece', 'v': '56'}, ind2: '0'),
          field('700', {'a': 'Oda', 'b': 'Eiichirō', '4': '070'}, ind2: '|'),
          field('702', {'a': 'Chollet', 'b': 'Sylvain', '4': '730'}, ind2: '|'),
        ]),
        '9782723478991')!;
    expect((b.title, b.series, b.seriesNumber, b.pageCount, b.translator, b.authors.join()),
        ('One Piece, tome 56', 'One piece', 56, 208, 'Sylvain Chollet', 'Eiichirō Oda'));
  });

  test('a comic in a numbered series, with the recent imprint field', () {
    final b = BnfService.parse(
        response([
          field('200', {'a': '\u0088L\'\u0089île'}),
          field('214', {'c': 'le Lombard', 'd': 'DL 2018'}, ind2: '0'),
          field('214', {'c': 'Impr. Pollina'}, ind2: '3'),
          field('225', {'a': 'Thorgal', 'v': '36'}, ind2: '9'),
        ]),
        '9782803672172')!;
    expect((b.title, b.publisher, b.publishYear, b.series, b.seriesNumber), ('L\'île', 'le Lombard', 2018, 'Thorgal', 36));
  });

  test('a pocket collection is not a series', () {
    final b = BnfService.parse(
        response([
          field('200', {'a': 'Titre'}),
          field('225', {'a': 'Folio junior', 'v': '100'}),
        ]),
        '9782070000000')!;
    expect((b.series, b.seriesNumber), (null, null));
    expect(BnfService.parse('<srw:numberOfRecords>0</srw:numberOfRecords>', '1'), isNull);
  });

  test('empty fields are filled, the others are kept', () async {
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    final found = BnfService.parse(essay, '9782213736440')!.copyWith(series: 'One piece', seriesNumber: 3);
    final service = RecordRefreshService(db, const AppSettings(), saveCover: (_) async => null, searchTitle: (_) async => const [],
        search: (isbn) async {
      expect(isbn, '9782213736440');
      return [
        const BookSearchResult(title: 'Autre édition', authors: [], isbn: '9782757869536', source: 'X'),
        found,
      ];
    });
    await db.tagDao.getOrCreateCollection('One Piece');
    final id = await db.bookDao.insertBook(BooksCompanion.insert(
        title: 'Mon titre', author: 'Moi', status: ReadingStatus.read, isbn: const Value('978-2-213-73644-0'), publishYear: const Value(1999)));
    final before = (await db.bookDao.getBook(id))!;
    expect(RecordRefreshService.isIncomplete(before), isTrue);
    expect(await service.complete(before), isTrue);
    final after = (await db.bookDao.getBook(id))!;
    expect((after.title, after.author, after.publishYear, after.publisher, after.totalPages, after.status),
        ('Mon titre', 'Moi', 1999, 'Fayard', 312, ReadingStatus.read));
    final (collection, number) = (await db.tagDao.watchCollectionsForBook(id).first).single;
    expect((collection.name, number), ('One Piece', 3));
    expect(await service.complete(after), isFalse);

    await service.apply(id, found, {RecordField.title, RecordField.year});
    final replaced = (await db.bookDao.getBook(id))!;
    expect((replaced.title, replaced.author, replaced.publishYear), ('Je jure de dire toute la vérité', 'Moi', 2026));
  });

  test('a paperback numbered by its publisher has no series', () {
    final b = BnfService.parse(
        response([
          field('101', {'a': 'fre', 'b': 'eng', 'c': 'ice'}),
          field('200', {'a': 'Mörk', 'e': 'roman'}),
          field('214', {'c': 'Points', 'd': 'DL 2018'}, ind2: '0'),
          field('215', {'a': '1 vol. (284 p.)'}),
          field('225', {'a': 'Points', 'e': 'policier', 'v': 'P4757'}),
          field('700', {'a': 'Ragnar Jónasson', '4': '070'}, ind2: '|'),
        ]),
        '9782757869536')!;
    expect((b.title, b.subtitle, b.pageCount, b.series, b.authors.single), ('Mörk', null, 284, null, 'Ragnar Jónasson'));
  });

  test('the series survives the merge with another source', () {
    final merged = BookSearchService.mergeResults(const [
      BookSearchResult(title: 'Aniel', authors: ['Yann'], isbn: '1', source: 'Google', coverUrl: 'https://x/c.jpg'),
      BookSearchResult(title: 'Aniel', authors: ['Yann'], isbn: '1', source: 'BnF', series: 'Thorgal', seriesNumber: 36, pageCount: 48),
          BookSearchResult(title: 'Aniel', authors: ['Yânn'], isbn: '1', source: 'OL', pageCount: 0, publisher: 'Autre'),
    ], query: '1', isIsbn: true)!;
    expect(merged.authors, ['Yann']);
    expect(merged.sources, ['Google', 'BnF', 'OL']);
    expect((merged.series, merged.seriesNumber, merged.pageCount, merged.coverUrl), ('Thorgal', 36, 48, 'https://x/c.jpg'));
  });

  String volume(String isbn, String title, int number, String publisher, int year,
          {String series = 'One piece', String extent = '1 vol. (200 p.)'}) =>
      RegExp(r'<mxc:record.*</mxc:record>', dotAll: true)
          .firstMatch(response([
            field('010', {'a': isbn}),
            field('200', {'a': title}),
            field('210', {'c': publisher, 'd': '$year'}),
            field('215', {'a': extent}),
            field('461', {'t': series, 'v': '$number'}),
          ]))!
          .group(0)!;

  test('the volumes of a series, page after page', () async {
    final queries = <Uri>[];
    final client = MockClient((request) async {
      queries.add(request.url);
      final first = request.url.queryParameters['startRecord'] == '1';
      final page = first
          ? [
              volume('2-7234-4153-9', 'L\'instinct', 14, 'Glénat', 2002, extent: 'Non paginé [ca 208] p.'),
              volume('978-2-344-05834-3', 'Coffret', 14, 'Glénat', 2023, extent: '8 vol.'),
              volume('978-2-7234-9999-9', 'Autre série', 2, 'Glénat', 2002, series: 'One piece party'),
            ].join()
          : volume('978-2-7234-7899-1', 'Tome', 56, 'Glénat', 2011);
      return http.Response.bytes(utf8.encode('<srw:numberOfRecords>101</srw:numberOfRecords>$page'), 200);
    });
    final volumes = await BnfService.getSeries('One Piece', publisher: 'Éditions Glénat', author: 'Oda', client: client);
    expect(volumes.keys, [14, 56]);
    expect((volumes[14]!.single.title, volumes[14]!.single.isbn, volumes[14]!.single.pageCount),
        ('L\'instinct', '9782723441537', 208));
    expect(queries.length, 2);
    expect(queries.first.queryParameters['query'], 'bib.title all "One Piece" and bib.publisher all "glenat" and bib.doctype any "a"');
  });

  test('editions close to the scanned one are preferred', () {
    BookSearchResult edition(String isbn, int year, {String publisher = 'Glénat'}) =>
        BookSearchResult(title: 'T', authors: const [], isbn: isbn, source: 'BnF', publisher: publisher, publishYear: year);
    final volumes = {
      1: [edition('a', 2000), edition('b', 2013), edition('c', 2011, publisher: 'Autre')],
      60: [edition('d', 2011), edition('e', 2016)],
    };
    Map<int, String?> pick(BookSearchResult? like) =>
        BnfService.pickEditions(volumes, like: like).map((k, v) => MapEntry(k, v.isbn));
    expect(pick(edition('x', 2011).copyWith(seriesNumber: 56)), {1: 'a', 60: 'd'});
    expect(pick(edition('x', 2013).copyWith(seriesNumber: 3)), {1: 'b', 60: 'e'});
    expect(pick(null), {1: 'b', 60: 'e'});
  });

  test('a volume added in bulk gets its edition', () async {
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    final library = FamilyLibrary(db);
    await library.addVolumes('Thorgal', author: '', from: 36, to: 36, read: true);
    final book = (await library.load()).series.single.volume(36)!.book;
    await RecordRefreshService(db, const AppSettings()).identify(
        book,
        const BookSearchResult(
            title: 'Aniel', authors: ['Yann'], isbn: '9782803672172', source: 'BnF', series: 'Thorgal', seriesNumber: 36, pageCount: 48));
    final after = (await db.bookDao.getBook(book.id))!;
    expect((after.title, after.author, after.isbn, after.totalPages, after.status, after.collectionNumber),
        ('Aniel', 'Yann', '9782803672172', 48, ReadingStatus.read, 36));
    expect((await library.load()).series.single.volumes.keys, [36]);
  });

  test('a cover found by name must be the right volume', () {
    BookSearchResult result(String title, {String? subtitle, String? language}) =>
        BookSearchResult(title: title, subtitle: subtitle, authors: const [], source: 'Google', language: language);
    bool ok(BookSearchResult r) => RecordRefreshService.isVolume(r, 'Dr. Stone', 12);
    expect(ok(result('Dr. Stone - Tome 12')), isTrue);
    expect(ok(result('Dr Stone', subtitle: 'Vol. 12', language: 'fr')), isTrue);
    expect(ok(result('Dr. Stone, Vol. 12', language: 'en')), isFalse);
    expect(ok(result('Dr. Stone - Tome 2')), isFalse);
    expect(ok(result('One Piece 12')), isFalse);
  });

  test('a translator is not an author', () {
    expect(authorsOnly(['Arnaldur Indridason', 'Eric Boury'], 'Éric Boury'), ['Arnaldur Indridason']);
    expect(authorsOnly(['Éric Boury'], 'Éric Boury'), ['Éric Boury']);
    expect(authorsOnly(['A', 'B'], null), ['A', 'B']);
  });

  test('books are found by title or author, a volume by its number', () async {
    final queries = <String>[];
    String body(List<int> volumes) => response([]).replaceFirst(
        RegExp(r'<srw:record>.*</srw:record>', dotAll: true),
        [
          for (final n in volumes)
            '<mxc:record format="Unimarc" type="Bibliographic" xmlns:mxc="y">'
                '${field('200', {'a': 'Naruto', 'h': '$n'})}${field('700', {'a': 'Kishimoto', 'b': 'Masashi'})}</mxc:record>',
        ].join());
    final client = MockClient((request) async {
      queries.add(request.url.queryParameters['query']!);
      return http.Response.bytes(utf8.encode(body([2, 3])), 200);
    });
    final all = await BnfService.search(title: 'kishimoto', client: client);
    expect(all, hasLength(2));
    expect(queries.last, contains('bib.author all "kishimoto"'));
    final third = await BnfService.search(title: 'Naruto tome 3', author: 'Kishimoto', client: client);
    expect(third.single.seriesNumber, 3);
    expect(queries.last, contains('bib.title all "Naruto" and bib.author all "Kishimoto"'));
    expect(await BnfService.search(publisher: 'Kana', client: client), isEmpty);
  });

  String part(String title, int number, {String? cycle}) => RegExp(r'<mxc:record.*</mxc:record>', dotAll: true)
      .firstMatch(response([
        field('200', {'a': title}),
        field('225', {'a': 'Paradis perdu', 'e': ?cycle, 'v': '$number'}),
        field('461', {'t': 'Paradis perdu', 'v': '$number'}),
      ]))!
      .group(0)!;
  MockClient answering(List<String> records, [List<String>? queries]) => MockClient((request) async {
        queries?.add(request.url.queryParameters['query']!);
        return http.Response.bytes(
            utf8.encode('<srw:numberOfRecords>${records.length}</srw:numberOfRecords>${records.join()}'), 200);
      });

  test('two cycles with the same numbers are told apart', () async {
    final queries = <String>[];
    final client = answering([
      part('Fins', 2, cycle: 'psaume 2'),
      part('Enfer', 1),
      part('Jacob', 1, cycle: 'psaume 2'),
      part('Purgatoire', 2),
    ], queries);
    final cycles = await BnfService.getCycles('Paradis perdu', client: client);
    expect(cycles.keys, ['Paradis perdu', 'Paradis perdu, psaume 2']);
    expect(cycles.values.last[1]!.single.title, 'Jacob');
    expect((await BnfService.getSeries('Paradis perdu', client: client))[1]!.single.title, 'Enfer');
    expect((await BnfService.getSeries('Paradis perdu, Psaume 2', client: client))[2]!.single.title, 'Fins');
    expect(queries.last, startsWith('bib.title all "Paradis perdu" and'));
    const found = BookSearchResult(
        title: 'Jacob', authors: [], source: 'BnF', series: 'Paradis perdu', seriesNumber: 1, cycle: 'psaume 2');
    expect((await BnfService.withCycle(found, client: client)).series, 'Paradis perdu, psaume 2');
  });

  test('a cycle that goes on with the numbers stays in the series', () async {
    final client = answering([part('A', 1), part('B', 2), part('C', 3, cycle: 'cycle 2'), part('D', 1, cycle: 'action')]);
    final cycles = await BnfService.getCycles('Paradis perdu', client: client);
    expect(cycles.keys, ['Paradis perdu']);
    expect(cycles.values.single.keys, unorderedEquals([1, 2, 3]));
  });

  test('a book is also searched by its old ISBN', () async {
    final queries = <String>[];
    await BnfService.getByIsbn('9782723434980', client: answering(const [], queries));
    await BnfService.getByIsbn('9782845657519', client: answering(const [], queries));
    await BnfService.getByIsbn('9791032700000', client: answering(const [], queries));
    expect(queries, [
      'bib.isbn adj "9782723434980" or bib.isbn adj "2723434982"',
      'bib.isbn adj "9782845657519" or bib.isbn adj "284565751X"',
      'bib.isbn adj "9791032700000"',
    ]);
  });
}
