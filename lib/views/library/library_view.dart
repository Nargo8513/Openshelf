import 'dart:math' show max;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../book_form/add_book_modal.dart';
import '../shelves/shelves_view.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../models/search_filters.dart';
import '../../services/database.dart';
import '../../controllers/display_preferences_controller.dart';
import '../../controllers/fab_visibility_controller.dart';
import '../../controllers/books_controller.dart';
import '../../controllers/search_filters_controller.dart';
import '../../widgets/sort_bottom_sheet.dart';
import '../../widgets/scrollable_selection_bar.dart';
import '../../widgets/books_list_or_grid.dart';
import '../../l10n/l10n_extension.dart';
import '../../widgets/add_entity_fab.dart';
import '../../widgets/library_app_bar.dart';
import '../../widgets/search_panel.dart';

import '../../controllers/library_navigation_controller.dart';
import '../../controllers/shelf_creation_buffer_controller.dart';
import '../../controllers/book_selection_controller.dart';
import '../../widgets/selection_app_bar.dart';
import '../stats/stats_view.dart';
import '../family/family_view.dart';
import '../family/games_view.dart';
import '../family/library_browser.dart';
import '../family/library_filters.dart';
import '../../services/family_library.dart';
import '../../utils/book_classes.dart';
import '../../utils/book_groups.dart';
import '../../controllers/library_grouping_controller.dart';
import '../settings/sections/family_section.dart' show familyText;

/// Main container for the library, featuring a navigation bar for the three main sections.
class LibraryView extends ConsumerStatefulWidget {
  const LibraryView({super.key});

  @override
  ConsumerState<LibraryView> createState() => _LibraryViewState();
}

class _LibraryViewState extends ConsumerState<LibraryView> {
  final List<Widget> _screens = const [
    _LibraryScreen(),
    ShelvesScreen(),
    StatsView(),
  ];

  /// Order on screen. Screens keep their number, which other parts use.
  static const _order = [0, 4, 1, 2, 3];

  @override
  Widget build(BuildContext context) {
    final currentIndex = ref.watch(libraryNavigationProvider);

    return PopScope(
      canPop: currentIndex == 0,
      onPopInvokedWithResult: (didPop, result) {
        if (didPop) return;
        
        // If not on the first tab, go back to it
        if (currentIndex != 0) {
          HapticFeedback.lightImpact();
          ref.read(libraryNavigationProvider.notifier).setIndex(0);
        }
      },
      child: Scaffold(
        body: IndexedStack(
          index: currentIndex,
          children: [
            ..._screens,
            // Built only when opened: it watches several tables.
            if (currentIndex == 3) const FamilyView() else const SizedBox.shrink(),
            if (currentIndex == 4) const GamesView() else const SizedBox.shrink(),
          ],
        ),
        bottomNavigationBar: NavigationBarTheme(
          // Five labels have to fit on a narrow phone.
          data: NavigationBarTheme.of(context)
              .copyWith(labelTextStyle: const WidgetStatePropertyAll(TextStyle(fontSize: 11))),
          child: NavigationBar(
          selectedIndex: max(0, _order.indexOf(currentIndex)),
          onDestinationSelected: (position) {
            final index = _order[position];
            HapticFeedback.selectionClick();
            ref.read(bookSelectionProvider.notifier).clear();
            ref.read(libraryNavigationProvider.notifier).setIndex(index);
          },
          destinations: [
            NavigationDestination(
              icon: const Icon(Icons.menu_book_outlined),
              selectedIcon: const Icon(Icons.menu_book),
              label: context.l10n.navLibrary,
            ),
            NavigationDestination(
              icon: const Icon(Icons.casino_outlined),
              selectedIcon: const Icon(Icons.casino),
              label: familyText(context, 'Ludothèque', 'Games'),
            ),
            NavigationDestination(
              icon: const Icon(Icons.bookmarks_outlined),
              selectedIcon: const Icon(Icons.bookmarks),
              label: context.l10n.navShelves,
            ),
            NavigationDestination(
              icon: const Icon(Icons.bar_chart_outlined),
              selectedIcon: const Icon(Icons.bar_chart),
              label: context.l10n.navStats,
            ),
            NavigationDestination(
              icon: const Icon(Icons.checklist_outlined),
              selectedIcon: const Icon(Icons.checklist),
              label: familyText(context, 'Suivi', 'Tracking'),
            ),
          ],
        )),
      ),
    );
  }
}

/// The main library view showing either a list or a grid of books with advanced filtering.
class _LibraryScreen extends ConsumerStatefulWidget {
  const _LibraryScreen();

  @override
  ConsumerState<_LibraryScreen> createState() => _LibraryScreenState();
}

class _LibraryScreenState extends ConsumerState<_LibraryScreen> {
  bool _searchVisible = false;
  late final ScrollController _scrollController;

  @override
  void initState() {
    super.initState();
    _scrollController = ScrollController();
    _scrollController.addListener(_scrollListener);
  }

  void _closeSearch() {
    setState(() => _searchVisible = false);
    ref.read(searchFiltersProvider.notifier).clearAll();
  }

  void _openShelfCreation(SearchFilters filters) {
    setState(() => _searchVisible = false);
    ref.read(shelfCreationBufferProvider.notifier).set(filters);
    ref.read(libraryNavigationProvider.notifier).setIndex(1);
  }

  @override
  void dispose() {
    _scrollController.removeListener(_scrollListener);
    _scrollController.dispose();
    super.dispose();
  }

  void _scrollListener() {
    ref.read(fabVisibilityProvider.notifier).handleScroll(_scrollController);
  }

  @override
  Widget build(BuildContext context) {
    final isFabVisible = ref.watch(fabVisibilityProvider);
    final filters = ref.watch(searchFiltersProvider);
    final booksAsync = ref.watch(filteredBooksProvider);
    final grouping = ref.watch(libraryGroupingProvider);
    final home = ref.watch(homeFilterProvider);
    final marks = ref.watch(bookMarksProvider).value;
    final homes = marks?.homes ?? const <int, String>{};
    final classFilter = ref.watch(classFilterProvider);
    final sorting = ref.watch(displayPreferencesProvider.select((p) => (p.sortOrder.first, p.sortDirections['title'])));
    final complete = ref.watch(libraryBooksProvider).value;
    // The plain view also handles loading, errors and the empty library. A
    // search shows every single book it finds.
    final loaded = booksAsync.value;
    bool matches(Book b) =>
        (home == null ||
            (b.bookFormat != BookFormat.digital &&
                FamilyLibrary.sameLabel(homes[b.id] ?? FamilyLibrary.mainHome, home))) &&
        ClassFilterController.matches(classFilter, marks?.classes[b.id] ?? const BookClass());
    final matching = booksAsync.whenData((books) => books.where(matches).toList());
    final List<Book>? shown = loaded == null || loaded.isEmpty || !filters.isEmpty ? null : matching.value;
    final shownIds = {for (final b in shown ?? const <Book>[]) b.id};
    final byTitle = sorting.$1 == 'title' && (sorting.$2 ?? true);
    final groups = shown == null
        ? null
        : switch (grouping) {
            LibraryGrouping.books => mixedEntries(shown, all: complete),
            LibraryGrouping.collections => seriesEntries(shown, all: complete),
            // Built from every book, so that a filter does not change the cards.
            LibraryGrouping.authors => authorEntries(complete ?? shown)
              ..removeWhere((g) => !g.books.any(shownIds.contains)),
          };
    if (grouping == LibraryGrouping.books && byTitle) groups?.sort((a, b) => a.key.compareTo(b.key));
    final selectedIds = ref.watch(bookSelectionProvider);
    final isSelecting = selectedIds.isNotEmpty;

    final visibleBookIds = [
      if (groups == null)
        for (final b in matching.value ?? const <Book>[]) b.id
      else
        ...{for (final g in groups) for (final b in g.books) b.id},
    ];

    final isEmpty = booksAsync.maybeWhen(
      data: (list) => list.isEmpty && filters.isEmpty && filters.status == null,
      orElse: () => false,
    );

    return PopScope(
      canPop: !isSelecting && !_searchVisible,
      onPopInvokedWithResult: (didPop, result) {
        if (didPop) return;
        if (isSelecting) {
          ref.read(bookSelectionProvider.notifier).clear();
          return;
        }
        if (_searchVisible) {
          _closeSearch();
        }
      },
      child: Scaffold(
        appBar: isSelecting
            ? SelectionAppBar(visibleBookIds: visibleBookIds)
            : LibraryAppBar(
                searchVisible: _searchVisible,
                onSearchToggle: () => _searchVisible ? _closeSearch() : setState(() => _searchVisible = true),
              ),
        body: Column(
          children: [
            // Next to the magnifying glass that opens it.
            if (_searchVisible)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: SearchPanel(
                  filters: filters,
                  onChanged: (f) =>
                      ref.read(searchFiltersProvider.notifier).setFilters(f),
                  onSaveAsShelf: () => _openShelfCreation(filters),
                  onClose: _closeSearch,
                ),
              ),
            ScrollableSelectionBar<ReadingStatus?>(
              items: [
                SelectionItem(value: null, label: context.l10n.shelfAllBooks),
                SelectionItem(value: ReadingStatus.reading, label: context.l10n.statusReading, color: Colors.blue),
                SelectionItem(value: ReadingStatus.wantToRead, label: context.l10n.statusWantToRead, color: Colors.orange),
                SelectionItem(value: ReadingStatus.read, label: context.l10n.statusRead, color: Colors.green),
                SelectionItem(value: ReadingStatus.paused, label: context.l10n.statusPaused, color: const Color(0xFFB39DDB)),
                SelectionItem(value: ReadingStatus.abandoned, label: context.l10n.statusAbandoned, color: Colors.red),
              ],
              selectedValue: filters.status,
              onSelected: (status) {
                ref.read(searchFiltersProvider.notifier).setStatus(status);
              },
              onSortTap: () {
                final controller = ref.read(displayPreferencesProvider.notifier);
                final l10n = context.l10n;

                SortBottomSheet.show(
                  context,
                  title: l10n.sortTitle,
                  orderSelector: (p) => p.sortOrder,
                  directionsSelector: (p) => p.sortDirections,
                  labels: {
                    'title': l10n.fieldTitle,
                    'author': l10n.fieldAuthor,
                    'publisher': l10n.fieldPublisher,
                    'collection': l10n.fieldCollection,
                    'publishYear': l10n.fieldYear,
                    'createdAt': l10n.bookDetailFieldAdded,
                    'finishedAt': l10n.bookDetailFieldFinished,
                    'rating': l10n.fieldRating,
                  },
                  onReorder: controller.reorderSort,
                  onToggleDirection: controller.toggleFieldSortDirection,
                  showEmptyToggle: true,
                  emptyAtEndSelector: (p) => p.emptyAtEnd,
                  onToggleEmpty: controller.toggleEmptyAtEnd,
                );
              },
            ),
            const LibraryGroupingBar(),
            if (filters.query.isEmpty && (matching.value?.isNotEmpty ?? false)) _OwnedLine(matching.value!),
            Expanded(
              child: Container(
                color: Theme.of(context).scaffoldBackgroundColor,
                child: groups != null
                    ? groups.isEmpty
                        ? Center(
                            child: Text(grouping == LibraryGrouping.collections
                                ? familyText(context, 'Aucune série ici.', 'No series here.')
                                : familyText(context, 'Aucun livre ici.', 'No books here.')))
                        : LibraryBrowser(
                            key: ValueKey(grouping),
                            groups: groups,
                            letters: grouping != LibraryGrouping.books || byTitle,
                            byAuthor: grouping == LibraryGrouping.authors,
                            scrollController: _scrollController,
                          )
                    : BooksListOrGrid(
                        booksAsync: matching,
                        scrollController: _scrollController,
                        filters: filters,
                        onAddPressed: () => AddBookModal.show(context),
                      ),
              ),
            ),
          ],
        ),
        floatingActionButton: isEmpty ? null : AddEntityFab(visible: isFabVisible),
      ),
    );
  }
}

/// How many of the books shown are ours. Those we only borrow do not count.
class _OwnedLine extends StatelessWidget {
  final List<Book> books;
  const _OwnedLine(this.books);

  @override
  Widget build(BuildContext context) {
    var paper = 0, digital = 0;
    for (final b in books) {
      if (b.ownershipStatus == OwnershipStatus.borrowed) continue;
      b.bookFormat == BookFormat.digital ? digital++ : paper += max(1, b.copies);
    }
    return Align(
      alignment: Alignment.centerLeft,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 2, 16, 4),
        child: Text(
            [
              familyText(context, '$paper livre(s) à vous', '$paper book(s) of yours'),
              if (digital > 0) familyText(context, '$digital en numérique', '$digital e-book(s)'),
            ].join(' · '),
            style: Theme.of(context).textTheme.bodySmall),
      ),
    );
  }
}
