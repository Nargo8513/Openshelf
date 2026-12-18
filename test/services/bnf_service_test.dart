import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:openshelf/services/bnf_service.dart';
import 'package:openshelf/services/book_search_service.dart';
import 'package:openshelf/models/book_search_result.dart';
import 'package:openshelf/models/app_settings.dart';
import 'package:openshelf/services/database.dart';
import 'package:openshelf/services/record_refresh_service.dart';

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
    final service = RecordRefreshService(db, const AppSettings(), search: (isbn) async {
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
}
