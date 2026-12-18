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

/// Null while loading.
final undatedReadsProvider = Provider<List<Book>?>((ref) {
  final books = ref.watch(statsBooksProvider).value;
  final history = ref.watch(allReadHistoryProvider).value;
  return books == null || history == null ? null : undatedReads(books, history);
});
