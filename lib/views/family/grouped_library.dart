import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../controllers/books_controller.dart';
import '../../controllers/library_grouping_controller.dart';
import '../../services/database.dart';
import '../../utils/book_groups.dart';
import '../../widgets/book_cover.dart';
import '../../widgets/books_list_or_grid.dart';
import '../settings/sections/family_section.dart' show familyText;

String groupName(BuildContext context, BookGroup group, {required bool byAuthor}) => group.key != null
    ? group.name
    : byAuthor
        ? familyText(context, 'Sans auteur', 'No author')
        : familyText(context, 'Sans collection', 'No collection');

class LibraryGroupingBar extends ConsumerWidget {
  const LibraryGroupingBar({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
        child: SizedBox(
          width: double.infinity,
          child: SegmentedButton<LibraryGrouping>(
            showSelectedIcon: false,
            segments: [
              ButtonSegment(value: LibraryGrouping.books, label: Text(familyText(context, 'Livres', 'Books'))),
              ButtonSegment(value: LibraryGrouping.authors, label: Text(familyText(context, 'Auteurs', 'Authors'))),
              ButtonSegment(
                  value: LibraryGrouping.collections, label: Text(familyText(context, 'Collections', 'Collections'))),
            ],
            selected: {ref.watch(libraryGroupingProvider)},
            onSelectionChanged: (v) => ref.read(libraryGroupingProvider.notifier).set(v.first),
          ),
        ),
      );
}

/// One card per author or collection; the books are behind it.
class GroupedLibrary extends StatelessWidget {
  final List<Book> books;
  final bool byAuthor;
  final ScrollController? scrollController;
  const GroupedLibrary({super.key, required this.books, required this.byAuthor, this.scrollController});

  @override
  Widget build(BuildContext context) {
    final groups = groupBooks(books, byAuthor: byAuthor);
    return GridView.builder(
      controller: scrollController,
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 96),
      gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
          maxCrossAxisExtent: 150, mainAxisExtent: 226, crossAxisSpacing: 12, mainAxisSpacing: 12),
      itemCount: groups.length,
      itemBuilder: (context, index) {
        final group = groups[index];
        final name = groupName(context, group, byAuthor: byAuthor);
        return InkWell(
          borderRadius: BorderRadius.circular(8),
          onTap: () => Navigator.push(
              context, MaterialPageRoute<void>(builder: (_) => GroupBooksView(groupKey: group.key, name: name, byAuthor: byAuthor))),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: BookCover(
                    coverPath: group.front.coverPath,
                    coverUrl: group.front.coverUrl,
                    author: group.front.author,
                    borderRadius: BorderRadius.circular(6)),
              ),
              const SizedBox(height: 6),
              Text(name, maxLines: 2, overflow: TextOverflow.ellipsis, style: Theme.of(context).textTheme.titleSmall),
              Text(familyText(context, '${group.books.length} livre(s)', '${group.books.length} book(s)'),
                  style: Theme.of(context).textTheme.bodySmall),
            ],
          ),
        );
      },
    );
  }
}

class GroupBooksView extends ConsumerWidget {
  final String? groupKey;
  final String name;
  final bool byAuthor;
  const GroupBooksView({super.key, required this.groupKey, required this.name, required this.byAuthor});

  @override
  Widget build(BuildContext context, WidgetRef ref) => Scaffold(
        appBar: AppBar(title: Text(name)),
        body: BooksListOrGrid(
          booksAsync: ref.watch(filteredBooksProvider).whenData((books) =>
              groupBooks(books, byAuthor: byAuthor).where((g) => g.key == groupKey).firstOrNull?.books ?? const <Book>[]),
          // Several books are selected from the main list only.
          onLongPress: (_) {},
        ),
      );
}
