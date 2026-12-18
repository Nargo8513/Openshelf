import '../services/database.dart';
import 'text_fold.dart';

/// Books behind one author or one collection. [key] is null for the books
/// without any.
class BookGroup {
  final String? key;
  final String name;
  final List<Book> books;
  const BookGroup(this.key, this.name, this.books);

  Book get front => books.firstWhere((b) => b.coverPath != null || b.coverUrl != null, orElse: () => books.first);
}

/// A book with two authors is listed under both. Names that only differ by
/// accents or capitals share one group.
List<BookGroup> groupBooks(List<Book> books, {required bool byAuthor}) {
  final names = <String, String>{};
  final members = <String?, List<Book>>{};
  for (final book in books) {
    final labels = byAuthor ? book.author.split(RegExp(r'\s*[,;]\s*')) : [book.collectionName ?? ''];
    final keys = <String>{};
    for (final label in labels) {
      final key = foldText(label);
      if (key.isEmpty || key == 'unknown author') continue;
      names.putIfAbsent(key, () => label.trim());
      keys.add(key);
    }
    for (final key in <String?>[if (keys.isEmpty) null, ...keys]) {
      members.putIfAbsent(key, () => []).add(book);
    }
  }
  if (!byAuthor) {
    for (final MapEntry(:key, :value) in members.entries) {
      if (key == null) continue;
      value.sort((a, b) => (a.collectionNumber ?? 1 << 30).compareTo(b.collectionNumber ?? 1 << 30));
    }
  }
  final groups = [
    for (final MapEntry(:key, :value) in members.entries)
      if (key != null) BookGroup(key, names[key]!, value),
  ]..sort((a, b) => a.key!.compareTo(b.key!));
  final others = members[null];
  return [...groups, if (others != null) BookGroup(null, '', others)];
}
