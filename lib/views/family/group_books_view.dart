import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../controllers/book_selection_controller.dart';
import '../../controllers/books_controller.dart';
import '../../controllers/family_library_controller.dart';
import '../../services/database.dart';
import '../../services/family_library.dart';
import '../../utils/book_groups.dart';
import '../../utils/text_fold.dart';
import '../../widgets/selection_app_bar.dart';
import '../settings/sections/family_section.dart' show familyText;
import 'bulk_actions.dart';
import 'library_browser.dart';
import 'series_check.dart' show SeriesFinished, SeriesMenu;
import 'universe_dialog.dart';

/// A page with its own list of books, where several can be selected.
class _SelectionPage extends ConsumerWidget {
  final String title;
  final List<int> ids;
  final List<Widget> actions;
  final Widget body;
  const _SelectionPage({required this.title, required this.ids, this.actions = const [], required this.body});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final selecting = ref.watch(bookSelectionProvider.select((s) => s.isNotEmpty));
    return PopScope(
      canPop: !selecting,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) ref.read(bookSelectionProvider.notifier).clear();
      },
      child: Scaffold(
        appBar: selecting ? SelectionAppBar(visibleBookIds: ids) : AppBar(title: Text(title), actions: actions),
        body: body,
      ),
    );
  }
}

/// The volumes of a series in order, and what is missing.
class SeriesBooksView extends ConsumerWidget {
  final String name;
  const SeriesBooksView({super.key, required this.name});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    String t(String fr, String en) => familyText(context, fr, en);
    final books = ref.watch(libraryBooksProvider).value;
    final homes = ref.watch(bookMarksProvider).value?.homes ?? const <int, String>{};
    final group = books == null
        ? null
        : seriesEntries(books).where((g) => foldText(g.name) == foldText(name)).firstOrNull;
    final volumes = group?.books ?? const <Book>[];
    final info = ref
        .watch(familyDataProvider)
        .value
        ?.series
        .where((s) => foldText(s.name) == foldText(name))
        .firstOrNull;
    final numbers = {for (final b in volumes) ?b.collectionNumber};
    final last = numbers.isEmpty ? 0 : numbers.reduce((a, b) => a > b ? a : b);
    final missing = [for (var n = 1; n < last; n++) if (!numbers.contains(n)) n];
    final read = {
      for (final b in volumes)
        if (b.status == ReadingStatus.read) ?b.collectionNumber,
    };
    // Only worth saying when the volumes are in several houses.
    final places = <String, Set<int>>{};
    for (final b in volumes) {
      final number = b.collectionNumber;
      if (number == null || b.bookFormat == BookFormat.digital) continue;
      places.putIfAbsent(homes[b.id] ?? FamilyLibrary.mainHome, () => {}).add(number);
    }
    final to = t(' à ', ' to ');
    final lines = [
      if (read.isNotEmpty) t('Lus : ', 'Read: ') + numberRanges(read, to: to),
      if (missing.isNotEmpty) t('Il manque : ', 'Missing: ') + numberRanges(missing, to: to),
      if (places.length > 1)
        for (final MapEntry(:key, :value) in places.entries) '$key : ${numberRanges(value, to: to)}',
    ];
    return _SelectionPage(
      title: group?.name ?? name,
      ids: [for (final b in volumes) b.id],
      actions: [
        if (numbers.length > 1)
          TextButton.icon(
            onPressed: () async {
              final range = await askRange(context, numbers);
              if (range == null || !context.mounted) return;
              await showBulkActions(context, {
                for (final b in volumes)
                  if (b.collectionNumber case final n? when n >= range.$1 && n <= range.$2) b.id,
              });
            },
            icon: const Icon(Icons.checklist),
            label: Text(t('Plusieurs tomes', 'Several volumes')),
          ),
      ],
      body: books == null
          ? const Center(child: CircularProgressIndicator())
          : Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (lines.isNotEmpty)
                  Padding(padding: const EdgeInsets.fromLTRB(16, 4, 16, 0), child: Text(lines.join('\n'))),
                if (info != null)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 0, 4, 4),
                    child: Row(children: [Expanded(child: SeriesFinished(info)), SeriesMenu(info)]),
                  ),
                Expanded(
                  child: LibraryBrowser(
                      groups: [for (final b in volumes) BookGroup(titleKey(b.title), b.title, [b])], numbered: true),
                ),
              ],
            ),
    );
  }
}

/// The series and the single books of one universe.
class UniverseBooksView extends ConsumerWidget {
  final String name;
  const UniverseBooksView({super.key, required this.name});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    String t(String fr, String en) => familyText(context, fr, en);
    final books = ref.watch(libraryBooksProvider).value;
    final family = ref.watch(familyDataProvider).value;
    final universes = family?.universes ?? const <int, String>{};
    final parts = books == null ? const <BookGroup>[] : universeParts(name, books, universes);
    return _SelectionPage(
      title: name,
      ids: [for (final p in parts) for (final b in p.books) b.id],
      actions: [
        IconButton(
          tooltip: t('Renommer ou défaire l\'univers', 'Rename or undo the universe'),
          icon: const Icon(Icons.edit_outlined),
          onPressed: () async {
            final navigator = Navigator.of(context);
            // Also what is not in the library, such as the wish list.
            final all = {
              for (final MapEntry(:key, :value) in universes.entries)
                if (foldText(value) == foldText(name)) key,
            };
            if (await chooseUniverse(context, ref.read(familyLibraryProvider), all, whole: true) && navigator.mounted) {
              navigator.pop();
            }
          },
        ),
      ],
      body: books == null || family == null
          ? const Center(child: CircularProgressIndicator())
          : parts.isEmpty
              ? Center(child: Text(t('Plus rien dans cet univers.', 'Nothing left in this universe.')))
              : LibraryBrowser(groups: parts),
    );
  }
}

/// The books of one author, series grouped.
class AuthorBooksView extends ConsumerWidget {
  /// Null for one person, whoever they worked with.
  final String? authorKey;
  final String name;
  const AuthorBooksView({super.key, required String this.authorKey, required this.name});
  const AuthorBooksView.person(this.name, {super.key}) : authorKey = null;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final all = ref.watch(libraryBooksProvider).value;
    final books = all == null
        ? const <Book>[]
        : authorKey == null
            ? booksBy(name, all)
            : authorEntries(all).where((g) => g.key == authorKey && g.name == name).firstOrNull?.books ?? const <Book>[];
    final entries = mixedEntries(books)..sort((a, b) => a.key.compareTo(b.key));
    return _SelectionPage(
      title: name.isEmpty ? familyText(context, 'Sans auteur', 'No author') : name,
      ids: [for (final b in books) b.id],
      body: all == null
          ? const Center(child: CircularProgressIndicator())
          : books.isEmpty
              ? Center(
                  child: Padding(
                      padding: const EdgeInsets.all(32),
                      child: Text(
                          familyText(context, 'Aucun livre de $name dans la bibliothèque.', 'No book by $name in the library.'),
                          textAlign: TextAlign.center)))
              : LibraryBrowser(groups: entries, letters: entries.length >= 12),
    );
  }
}
