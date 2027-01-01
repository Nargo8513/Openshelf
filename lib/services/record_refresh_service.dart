import 'package:flutter/foundation.dart' show debugPrint;
import 'package:drift/drift.dart';

import '../models/app_settings.dart';
import '../models/book_search_result.dart';
import 'bnf_service.dart';
import 'book_search_service.dart';
import 'cover_service.dart';
import 'database.dart';
import 'google_books_service.dart';
import '../utils/book_classes.dart';
import '../utils/text_fold.dart';
import 'family_library.dart';

enum RecordField { title, subtitle, author, publisher, pages, year, language, translator, series, description, format, cover }

/// Looks a stored book up again, in every source, and updates its details.
class RecordRefreshService {
  final AppDatabase db;
  final AppSettings settings;

  /// Replaceable in tests.
  final Future<List<BookSearchResult>> Function(String isbn)? search;
  final Future<String?> Function(String url)? saveCover;
  final Future<List<BookSearchResult>> Function(String title)? searchTitle;
  const RecordRefreshService(this.db, this.settings, {this.search, this.saveCover, this.searchTitle});

  static String _digits(String? isbn) => (isbn ?? '').replaceAll(RegExp(r'[^0-9Xx]'), '').toUpperCase();
  static bool _blank(String? text) => text == null || text.trim().isEmpty;

  static bool isBookCode(String? code) => RegExp(r'^(97[89]\d{10}|\d{9}[\dX])$').hasMatch(_digits(code));

  static bool isIncomplete(Book book) =>
      isBookCode(book.isbn) &&
      (_blank(book.publisher) ||
          (book.totalPages ?? 0) == 0 ||
          _blank(book.description) ||
          book.publishYear == null ||
          book.coverPath == null);

  /// The merged record of this exact edition, or null when no source has it.
  Future<BookSearchResult?> lookup(String isbn) async {
    final wanted = _digits(isbn);
    final results = await (search?.call(wanted) ??
        BookSearchService.searchByIsbn(
          wanted,
          servers: settings.searchServers,
          googleApiKey: settings.googleBooksApiKey,
          preferredLanguage: settings.locale?.languageCode ?? 'fr',
        ));
    for (final result in results) {
      if (_digits(result.isbn) != wanted) continue;
      try {
        return await BnfService.withCycle(result);
      } catch (e) {
        debugPrint('Looking for the cycle failed: $e');
        return result;
      }
    }
    return null;
  }

  static String? _series(String? name, int? number) =>
      name == null ? null : (number == null ? name : '$name, $number');

  /// Every field for which a source has a value, as (stored, found).
  Future<Map<RecordField, (String?, String)>> compare(Book book, BookSearchResult found) async {
    final collections = await db.tagDao.watchCollectionsForBook(book.id).first;
    final stored = collections.isEmpty ? null : _series(collections.first.$1.name, collections.first.$2);
    final pages = book.totalPages ?? 0;
    final author = book.author == 'Unknown Author' ? null : book.author;
    final authors = found.authors.where((a) => a != 'Unknown Author').join(', ');
    final known = found.series == null ? null : await BnfService.knownSeries(db, found.series!);
    final all = <RecordField, (String?, String?)>{
      RecordField.title: (book.title, found.title),
      RecordField.subtitle: (book.subtitle, found.subtitle),
      RecordField.author: (author, authors),
      RecordField.publisher: (book.publisher, found.publisher),
      RecordField.pages: (pages > 0 ? '$pages' : null, (found.pageCount ?? 0) > 0 ? '${found.pageCount}' : null),
      RecordField.year: (book.publishYear?.toString(), found.publishYear?.toString()),
      RecordField.language: (book.language, found.language),
      RecordField.translator: (book.translator, found.translator),
      RecordField.series: (stored, _series(known ?? found.series, found.seriesNumber)),
      RecordField.description: (book.description, found.description),
      RecordField.format: (book.bookFormat?.name, found.format?.name),
      RecordField.cover: (book.coverPath, found.coverUrl),
    };
    return {
      for (final MapEntry(:key, value: (stored, fresh)) in all.entries)
        if (!_blank(fresh)) key: (_blank(stored) ? null : stored, fresh!),
    };
  }

  /// Copies [fields] from [found] to the book.
  Future<void> apply(int bookId, BookSearchResult found, Set<RecordField> fields) async {
    if (fields.isEmpty) return;
    String? cover;
    if (fields.contains(RecordField.cover) && found.coverUrl != null) {
      final save = saveCover;
      cover = await (save != null
          ? save(found.coverUrl!)
          : CoverService.saveCoverFromUrl(found.coverUrl!, shouldCrop: false));
    }
    Value<T> take<T>(RecordField field, T value) => fields.contains(field) ? Value(value) : const Value.absent();

    String? oldCover;
    await db.transaction(() async {
      final current = await db.bookDao.getBook(bookId);
      if (current == null) return;
      var companion = BooksCompanion(
        title: take(RecordField.title, found.title),
        subtitle: take(RecordField.subtitle, found.subtitle),
        author: take(RecordField.author, found.authors.join(', ')),
        publisher: take(RecordField.publisher, found.publisher),
        totalPages: take(RecordField.pages, found.pageCount),
        publishYear: take(RecordField.year, found.publishYear),
        language: take(RecordField.language, found.language),
        translator: take(RecordField.translator, found.translator),
        description: take(RecordField.description, found.description),
        bookFormat: take(RecordField.format, found.format),
        coverPath: cover == null ? const Value.absent() : Value(cover),
        coverUrl: cover == null ? const Value.absent() : Value(found.coverUrl),
      );
      if (cover != null) oldCover = current.coverPath;
      final series = found.series;
      if (fields.contains(RecordField.series) && series != null) {
        final name = await BnfService.knownSeries(db, series) ?? series;
        final id = await db.tagDao.getOrCreateCollection(name);
        for (final (tag, _) in await db.tagDao.watchCollectionsForBook(bookId).first) {
          await db.customStatement('DELETE FROM book_tags WHERE book_id = ? AND tag_id = ?', [bookId, tag.id]);
        }
        await db.customStatement('INSERT OR REPLACE INTO book_tags (book_id, tag_id, collection_number) VALUES (?, ?, ?)',
            [bookId, id, found.seriesNumber]);
        companion = companion.copyWith(
            collectionId: Value(id), collectionName: Value(name), collectionNumber: Value(found.seriesNumber));
      }
      await (db.update(db.books)..where((b) => b.id.equals(bookId))).write(companion);
    });
    db.notifyUpdates({TableUpdate.onTable(db.books), TableUpdate.onTable(db.bookTags)});
    if (oldCover != null) await CoverService.deleteUnreferencedCovers(db, [oldCover]);
  }

  /// Type and genres, only where there is none. What the rest of the series
  /// is counts more than the catalogues.
  Future<bool> classify(int bookId, BookSearchResult found) async {
    final library = FamilyLibrary(db);
    final book = await db.bookDao.getBook(bookId);
    final series = await library.seriesClasses(book?.collectionName);
    return library.fillClasses(bookId, series.completedBy(BookClass.guess(found)));
  }

  /// Tells which edition a stored book is, and fills what is still empty.
  Future<void> identify(Book book, BookSearchResult found, {bool replaceIsbn = false}) async {
    final isbn = found.isbn;
    if (isbn != null && (replaceIsbn || _blank(book.isbn))) {
      await (db.update(db.books)..where((b) => b.id.equals(book.id))).write(BooksCompanion(isbn: Value(isbn)));
    }
    final number = found.seriesNumber;
    // Volumes added in bulk are called "Series, tome 3" until then.
    final provisional = book.collectionName != null &&
        number != null &&
        book.title.trim().toLowerCase() == '${book.collectionName}, tome $number'.toLowerCase();
    await apply(book.id, found, {
      for (final MapEntry(:key, :value) in (await compare(book, found)).entries)
        if (value.$1 == null || (provisional && key == RecordField.title)) key,
    });
    await classify(book.id, found);
  }

  /// Fills the empty fields only. Returns whether something was added.
  Future<bool> complete(Book book) async {
    if (!isBookCode(book.isbn)) return false;
    final found = await lookup(book.isbn!);
    // Read again: it may have been edited during the request.
    var current = await db.bookDao.getBook(book.id);
    if (current == null) return false;
    var changed = false;
    if (found != null) {
      final missing = {
        for (final MapEntry(:key, :value) in (await compare(current, found)).entries)
          if (value.$1 == null) key,
      };
      await apply(book.id, found, missing);
      changed = missing.isNotEmpty;
      if (await classify(book.id, found)) changed = true;
      current = await db.bookDao.getBook(book.id);
      if (current == null) return changed;
    }
    // A translator listed as an author is a mistake, not a choice.
    final authors = authorsOnly(current.author.split(RegExp(r'\s*[,;]\s*')), current.translator).join(', ');
    if (current.translator != null && authors.length < current.author.length) {
      await (db.update(db.books)..where((b) => b.id.equals(book.id))).write(BooksCompanion(author: Value(authors)));
      changed = true;
    }
    if (current.coverPath == null && await _findCover(current)) changed = true;
    return changed;
  }

  /// Looks further for a cover: by ISBN at Open Library, then for a numbered
  /// volume by its series at Google Books.
  Future<bool> _findCover(Book book) async {
    final save = saveCover ?? (String url) => CoverService.saveCoverFromUrl(url, shouldCrop: false);
    final urls = <String>[
      if (settings.searchServers.contains(BookSearchServer.openLibrary))
        'https://covers.openlibrary.org/b/isbn/${_digits(book.isbn)}-L.jpg?default=false',
    ];
    final (name, number) = (book.collectionName, book.collectionNumber);
    if (name != null && number != null && settings.searchServers.contains(BookSearchServer.googleBooks)) {
      final find = searchTitle ??
          (String title) => GoogleBooksService.search(title,
              title: title, apiKey: settings.googleBooksApiKey, preferredLanguage: settings.locale?.languageCode ?? 'fr');
      try {
        urls.addAll([
          for (final result in await find('$name tome $number'))
            if (result.coverUrl != null && isVolume(result, name, number)) result.coverUrl!,
        ].take(1));
      } catch (_) {
        // Only a second chance: the book is complete without it.
      }
    }
    for (final url in urls) {
      final path = await save(url);
      if (path == null) continue;
      await (db.update(db.books)..where((b) => b.id.equals(book.id)))
          .write(BooksCompanion(coverPath: Value(path), coverUrl: Value(url)));
      return true;
    }
    return false;
  }

  /// Whether a title found by name really is this volume, in French.
  static bool isVolume(BookSearchResult result, String series, int number) {
    final title = foldText('${result.title} ${result.subtitle ?? ''}');
    if (result.language != null && !result.language!.toLowerCase().startsWith('fr')) return false;
    final rest = title.replaceFirst(foldText(series), '');
    if (rest.length == title.length) return false;
    final first = RegExp(r'\d+').firstMatch(rest)?.group(0);
    return first != null && int.parse(first) == number;
  }
}
