import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../services/database.dart';
import 'books_controller.dart';
import 'reading_log_controller.dart';

/// Books marked as read without a date, such as volumes added in bulk.
/// They count over all time only: giving them a date would be inventing one.
List<Book> undatedReads(List<Book> books, List<ReadHistoryData> history) {
  final dated = {
    for (final h in history)
      if (h.finishedAt != null) h.bookId,
  };
  return [
    for (final b in books)
      if (b.status == ReadingStatus.read && b.finishedAt == null && !dated.contains(b.id)) b,
  ];
}

/// Pages of those books that the reading history does not hold yet.
int undatedPages(List<Book> undated, List<ReadHistoryData> history) {
  final logged = <int, int>{};
  for (final h in history) {
    logged[h.bookId] = (logged[h.bookId] ?? 0) + h.progress;
  }
  return undated.where((b) => b.mediaType != MediaType.audio).fold(0, (sum, b) {
    final left = (b.totalPages ?? 0) - (logged[b.id] ?? 0);
    return left > 0 ? sum + left : sum;
  });
}

/// Pages of one finished or current read. A book marked as read before its
/// number of pages was known counts in full once it is.
int _pagesOf(ReadHistoryData read, Map<int, Book> books) {
  final book = books[read.bookId];
  final whole = read.finishedAt != null && read.sections == null && read.progress == 0;
  return whole && book != null && book.mediaType != MediaType.audio ? book.totalPages ?? 0 : read.progress;
}

/// Pages read over all time. [games] are left out.
int allPagesRead(List<Book> books, List<ReadHistoryData> history, {Set<int> games = const {}}) {
  final byId = {for (final b in books) b.id: b};
  return history.where((h) => !games.contains(h.bookId)).fold<int>(0, (sum, h) => sum + _pagesOf(h, byId)) +
      undatedPages(undatedReads(books, history), history);
}

/// Pages read during a period: those of the reading log, and the books
/// finished then without any entry there, such as imported ones.
int periodPagesRead(List<Book> books, List<ReadHistoryData> history, List<ReadingLogData> logs,
    bool Function(DateTime) contains, {Set<int> games = const {}}) {
  final byId = {for (final b in books) b.id: b};
  final logged = {
    for (final l in logs)
      if (l.medium == ReadingMedium.text) (l.bookId, l.readNumber),
  };
  final fromLog = logs
      .where((l) => l.medium == ReadingMedium.text && contains(l.date))
      .fold<int>(0, (sum, l) => sum + l.pagesRead);
  return fromLog +
      history
          .where((h) =>
              h.finishedAt != null &&
              h.sections == null &&
              byId[h.bookId]?.mediaType == MediaType.reading &&
              !games.contains(h.bookId) &&
              contains(h.finishedAt!) &&
              !logged.contains((h.bookId, h.readNumber)) &&
              !logged.contains((h.bookId, null)))
          .fold<int>(0, (sum, h) => sum + _pagesOf(h, byId));
}

/// Null while loading.
final undatedReadsProvider = Provider<List<Book>?>((ref) {
  final books = ref.watch(statsBooksProvider).value;
  final history = ref.watch(allReadHistoryProvider).value;
  return books == null || history == null ? null : undatedReads(books, history);
});
