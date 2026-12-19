import 'dart:io';

import 'package:drift/drift.dart';
import 'package:drift/native.dart';

import '../utils/text_fold.dart';
import 'bnf_service.dart';
import 'database.dart';
import 'family_library.dart';
import 'ignored_books.dart';

/// One book of a Kobo e-reader.
class KoboBook {
  final String title;
  final String author;
  final String? description;
  final String? publisher;
  final String? series;
  final int? seriesNumber;
  final String? isbn;
  final String? language;
  final ReadingStatus status;
  final DateTime? readAt;

  /// From the shop, or worked out from the number of words.
  final int? pages;
  const KoboBook(
      {required this.title,
      required this.author,
      this.description,
      this.publisher,
      this.series,
      this.seriesNumber,
      this.isbn,
      this.language,
      required this.status,
      this.readAt,
      this.pages});
}

/// What importing a book would do.
enum KoboAction {
  /// Adds an electronic book.
  add,

  /// The family has it on paper: only the reading is recorded there.
  paper,

  /// Already imported: read since, or its pages are now known.
  update,
}

class KoboCandidate {
  final KoboBook book;
  final KoboAction action;

  /// The stored book, unless it is new.
  final int? bookId;

  /// Entries of [IgnoredBooks] that match it: it must not be offered.
  final List<int> ignoredBy;
  const KoboCandidate(this.book, this.action, {this.bookId, this.ignoredBy = const []});

  bool get ignored => ignoredBy.isNotEmpty;
}

class _NoMigration implements QueryExecutorUser {
  @override
  int get schemaVersion => 1;
  @override
  Future<void> beforeOpen(QueryExecutor executor, OpeningDetails details) async {}
}

/// Reads `KoboReader.sqlite`, copied from the hidden `.kobo` folder of the
/// e-reader. Only the list of books is read: the file also holds the account's
/// access keys and the annotations, which are left alone.
class KoboImportService {
  final AppDatabase db;
  final FamilyLibrary library;
  KoboImportService(this.db) : library = FamilyLibrary(db);

  static const _columns = [
    'Title', 'Attribution', 'Description', 'Publisher', 'Series', 'SeriesNumber', 'ISBN', 'Language', 'ReadStatus',
    'DateLastRead', 'LastTimeFinishedReading', 'StorePages',
  ];

  /// Throws when the file is not a Kobo database.
  static Future<List<KoboBook>> read(File file) async {
    // Opening the file could write to it: a temporary copy is used.
    final folder = await Directory.systemTemp.createTemp('kobo');
    final copy = await file.copy('${folder.path}/kobo.sqlite');
    final executor = NativeDatabase(copy);
    try {
      await executor.ensureOpen(_NoMigration());
      final known = {
        for (final row in await executor.runSelect('PRAGMA table_info(content)', const [])) row['name'] as String,
      };
      if (!known.containsAll(const ['ContentID', 'ContentType', 'Title', 'ReadStatus'])) {
        throw const FormatException('not a Kobo database');
      }
      // The reader also lists shop suggestions and extracts. Its own books
      // are those of the account, and the files copied by hand.
      final own = known.contains('Accessibility') ? "(Accessibility = 1 OR ContentID LIKE 'file:%')" : '1 = 1';
      final rows = await executor.runSelect(
          "SELECT ContentID, ${_columns.where(known.contains).join(', ')} FROM content "
          "WHERE CAST(ContentType AS INTEGER) = 6 AND $own ORDER BY Title",
          const []);
      // Words are counted for the chapters that were opened at least once.
      final words = {
        if (known.containsAll(const ['BookID', 'WordCount']))
          for (final row in await executor.runSelect(
              'SELECT BookID, SUM(WordCount) AS words, '
              'SUM(CASE WHEN WordCount > 0 THEN 0 ELSE 1 END) AS unknown FROM content '
              'WHERE CAST(ContentType AS INTEGER) = 9 GROUP BY BookID',
              const []))
            if (row['unknown'] == 0) row['BookID']: row['words'] as int,
      };
      return [for (final row in rows) ?_parse(row, words[row['ContentID']])];
    } finally {
      await executor.close();
      await folder.delete(recursive: true);
    }
  }

  /// About what the Kobo shop uses.
  static const _wordsPerPage = 272;

  static KoboBook? _parse(Map<String, Object?> row, int? words) {
    String? text(String column) {
      final value = row[column]?.toString().trim();
      return value == null || value.isEmpty ? null : value;
    }

    final title = text('Title');
    if (title == null) return null;
    final status = switch (row['ReadStatus']) {
      1 => ReadingStatus.reading,
      2 => ReadingStatus.read,
      _ => ReadingStatus.wantToRead,
    };
    final isbn = text('ISBN')?.replaceAll(RegExp(r'\D'), '');
    // "Tome 7, partie 2" is not a volume number. Without one, the name is
    // usually a publisher's collection.
    final number = int.tryParse(text('SeriesNumber') ?? '');
    final store = row['StorePages'];
    return KoboBook(
      title: title,
      pages: store is int && store > 0
          ? store
          : words != null && words > _wordsPerPage
              ? (words / _wordsPerPage).round()
              : null,
      author: (text('Attribution') ?? '').split(',').map((a) => a.trim()).where((a) => a.isNotEmpty).join(', '),
      description: _plain(text('Description')),
      publisher: text('Publisher'),
      series: number == null || number < 1 ? null : text('Series'),
      seriesNumber: number == null || number < 1 ? null : number,
      // Kobo also uses internal numbers starting with 1230.
      isbn: isbn != null && RegExp(r'^97[89]\d{10}$').hasMatch(isbn) ? isbn : null,
      language: text('Language'),
      status: status,
      readAt: status == ReadingStatus.read ? _date(text('LastTimeFinishedReading')) ?? _date(text('DateLastRead')) : null,
    );
  }

  static DateTime? _date(String? text) {
    final date = text == null ? null : DateTime.tryParse(text)?.toLocal();
    return date == null || date.year < 2000 ? null : date;
  }

  /// Descriptions are written in HTML.
  static String? _plain(String? html) {
    if (html == null) return null;
    const entities = {
      '&nbsp;': ' ', '&quot;': '"', '&#39;': "'", '&apos;': "'", '&rsquo;': '’', '&laquo;': '«', '&raquo;': '»',
      '&hellip;': '…', '&lt;': '<', '&gt;': '>', '&amp;': '&',
    };
    var text = html
        .replaceAll(RegExp(r'<\s*(br|/p|/div|/li)\s*/?>', caseSensitive: false), '\n')
        .replaceAll(RegExp(r'<[^>]*>'), '');
    for (final MapEntry(:key, :value) in entities.entries) {
      text = text.replaceAll(key, value);
    }
    text = text.replaceAll(RegExp(r'[ \t]+'), ' ').replaceAll(RegExp(r' ?\n ?'), '\n').replaceAll(RegExp(r'\n{3,}'), '\n\n').trim();
    return text.isEmpty ? null : text;
  }

  static bool _sameAuthor(String a, String b) {
    Set<String> names(String s) => {for (final n in s.split(RegExp('[,;]'))) foldText(n)}..remove('');
    final (x, y) = (names(a), names(b));
    return x.isEmpty || y.isEmpty || x.any(y.contains);
  }

  /// Leaves out what is already there and up to date. Those refused earlier
  /// are marked.
  Future<List<KoboCandidate>> candidates(List<KoboBook> books) async {
    final items = [
      for (final i in (await library.load()).items)
        if (!i.isGame) (i, foldText(i.book.title), FamilyLibrary.normalizeCode(i.book.isbn)),
    ];
    final refused = [for (final i in await IgnoredBooks.all(db)) (i, foldText(i.title))];
    final result = <KoboCandidate>[];
    final seen = <String>{};
    for (final book in books) {
      // The same classic is often there twice, in two free editions.
      final title = foldText(book.title);
      if (!seen.add('$title|${foldText(book.author)}|${book.isbn}')) continue;
      FamilyItem? digital, paper;
      for (final (item, storedTitle, code) in items) {
        final stored = item.book;
        final isDigital = stored.bookFormat == BookFormat.digital;
        final sameIsbn = book.isbn != null && code == book.isbn;
        final sameTitle = storedTitle == title && _sameAuthor(stored.author, book.author);
        if (!sameIsbn && !sameTitle) continue;
        if (isDigital) {
          digital ??= item;
        } else {
          paper ??= item;
        }
      }
      final stored = digital ?? paper;
      final ignoredBy = [
        // Still in the library: it was only a double.
        if (digital == null)
          for (final (entry, name) in refused)
            if ((book.isbn != null && FamilyLibrary.normalizeCode(entry.isbn) == book.isbn) ||
                (name == title && _sameAuthor(entry.author, book.author)))
              entry.id,
      ];
      if (stored == null) {
        result.add(KoboCandidate(book, KoboAction.add, ignoredBy: ignoredBy));
      } else if ((book.status == ReadingStatus.read && !stored.readByMe) ||
          (digital != null && book.pages != null && (digital.book.totalPages ?? 0) == 0)) {
        result.add(KoboCandidate(book, digital == null ? KoboAction.paper : KoboAction.update, bookId: stored.book.id, ignoredBy: ignoredBy));
      }
    }
    return result;
  }

  /// Never offers these books again, until [restore].
  Future<void> ignore(Iterable<KoboCandidate> refused) => db.transaction(() async {
        for (final c in refused) {
          await IgnoredBooks.add(db, title: c.book.title, author: c.book.author, isbn: c.book.isbn);
        }
      });

  Future<void> restore(KoboCandidate candidate) => IgnoredBooks.remove(db, candidate.ignoredBy);

  /// Everything or nothing. [private] holds the books kept on this phone.
  Future<void> import(Iterable<KoboCandidate> chosen, {Set<KoboCandidate> private = const {}}) async {
    await FamilyLibrary.createTables(db);
    await db.transaction(() async {
      for (final candidate in chosen) {
        final book = candidate.book;
        final read = book.status == ReadingStatus.read;
        if (candidate.bookId case final id?) {
          if (candidate.action == KoboAction.update && book.pages != null) {
            await (db.update(db.books)..where((b) => b.id.equals(id) & (b.totalPages.isNull() | b.totalPages.equals(0))))
                .write(BooksCompanion(totalPages: Value(book.pages)));
          }
          if (read) await library.setRead(id, true, at: book.readAt, dated: book.readAt != null);
          continue;
        }
        final id = await db.bookDao.insertBook(BooksCompanion.insert(
          title: book.title,
          author: book.author,
          // Reading adds the history below.
          status: read ? ReadingStatus.wantToRead : book.status,
          isbn: Value(book.isbn),
          description: Value(book.description),
          publisher: Value(book.publisher),
          language: Value(book.language),
          totalPages: Value(book.pages),
          bookFormat: const Value(BookFormat.digital),
        ));
        if (private.contains(candidate)) await library.setPrivate(id, true);
        if (book.series case final series?) {
          await library.setVolume(id, await BnfService.knownSeries(db, series) ?? series, book.seriesNumber!);
        }
        if (read) await library.setRead(id, true, at: book.readAt, dated: book.readAt != null);
      }
    });
  }
}
