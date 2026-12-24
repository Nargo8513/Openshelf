import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../controllers/books_controller.dart';
import '../../controllers/library_grouping_controller.dart';
import '../../controllers/search_filters_controller.dart';
import '../../l10n/l10n_extension.dart';
import '../../services/database.dart';
import '../../services/family_library.dart';
import '../../utils/book_classes.dart';
import '../settings/sections/family_section.dart' show familyText;

/// One filter that can be put on the library.
class _Filter {
  final String title;

  /// The texts of the choices, with what each one does.
  final List<(String, bool, VoidCallback)> choices;
  final VoidCallback clear;
  const _Filter(this.title, this.choices, this.clear);

  String? get chosen => choices.where((c) => c.$2).firstOrNull?.$1;
}

List<_Filter> _filters(BuildContext context, WidgetRef ref) {
  String t(String fr, String en) => familyText(context, fr, en);
  final status = ref.watch(searchFiltersProvider.select((f) => f.status));
  final classes = ref.watch(classFilterProvider);
  final marks = ref.watch(bookMarksProvider).value;
  final home = ref.watch(homeFilterProvider);
  final homes = <String>[];
  for (final name in marks?.homes.values ?? const <String>[]) {
    if (!homes.any((h) => FamilyLibrary.sameLabel(h, name))) homes.add(name);
  }
  homes.sort();
  final (search, kinds, houses) = (
    ref.read(searchFiltersProvider.notifier),
    ref.read(classFilterProvider.notifier),
    ref.read(homeFilterProvider.notifier),
  );
  return [
    _Filter(t('Lecture', 'Reading'), [
      for (final (value, label) in [
        (ReadingStatus.reading, context.l10n.statusReading),
        (ReadingStatus.read, context.l10n.statusRead),
        (ReadingStatus.abandoned, context.l10n.statusAbandoned),
        // Set by a shelf made with an older version.
        if (status == ReadingStatus.wantToRead) (ReadingStatus.wantToRead, context.l10n.statusWantToRead),
        if (status == ReadingStatus.paused) (ReadingStatus.paused, context.l10n.statusPaused),
      ])
        (label, status == value, () => search.setStatus(status == value ? null : value)),
    ], () => search.setStatus(null)),
    _Filter('Type', [
      for (final (value, label) in [
        for (final kind in BookClass.kinds) (kind, kind),
        (ClassFilterController.unsorted, t('À classer', 'Not sorted yet')),
      ])
        (label, classes.kind == value, () => kinds.setKind(classes.kind == value ? null : value)),
    ], () => kinds.setKind(null)),
    _Filter('Genre', [
      for (final genre in BookClass.genresOf(marks?.classes.values ?? const []))
        (genre, classes.genre == genre, () => kinds.setGenre(classes.genre == genre ? null : genre)),
    ], () => kinds.setGenre(null)),
    // Nothing to choose while every book is in the same house.
    if (homes.isNotEmpty || home != null)
      _Filter(t('Maison', 'House'), [
        for (final name in {FamilyLibrary.mainHome, ...homes, ?home})
          (name, home == name, () => houses.set(home == name ? null : name)),
      ], () => houses.set(null)),
  ];
}

/// How the library is grouped, the number of books, and what limits it.
class LibraryGroupingBar extends ConsumerWidget {
  /// Shown on the left of the second line.
  final Widget? count;
  final VoidCallback? onSort;

  /// Draws a book to read.
  final VoidCallback? onDraw;
  const LibraryGroupingBar({super.key, this.count, this.onSort, this.onDraw});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final active = [for (final f in _filters(context, ref)) if (f.chosen != null) f];
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 8, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(children: [
              for (final (value, label) in [
                (LibraryGrouping.books, familyText(context, 'Tout', 'All')),
                (LibraryGrouping.collections, familyText(context, 'Séries', 'Series')),
                (LibraryGrouping.authors, familyText(context, 'Auteurs', 'Authors')),
              ])
                Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: ChoiceChip(
                    label: Text(label),
                    selected: ref.watch(libraryGroupingProvider) == value,
                    onSelected: (_) => ref.read(libraryGroupingProvider.notifier).set(value),
                  ),
                ),
            ]),
          ),
          Row(
            children: [
              Expanded(child: count ?? const SizedBox.shrink()),
              if (onDraw != null)
                IconButton(
                    icon: const Icon(Icons.casino_outlined),
                    tooltip: familyText(context, 'On lit quoi ?', 'What do we read?'),
                    onPressed: onDraw),
              if (onSort != null)
                IconButton(
                    icon: const Icon(Icons.sort), tooltip: familyText(context, 'Trier', 'Sort'), onPressed: onSort),
              TextButton.icon(
                onPressed: () => showModalBottomSheet<void>(
                    context: context, isScrollControlled: true, showDragHandle: true, builder: (_) => const _FilterSheet()),
                icon: const Icon(Icons.filter_list),
                label: Text(active.isEmpty
                    ? familyText(context, 'Filtres', 'Filters')
                    : familyText(context, 'Filtres (${active.length})', 'Filters (${active.length})')),
              ),
            ],
          ),
          if (active.isNotEmpty)
            Align(
              alignment: Alignment.centerLeft,
              child: Wrap(spacing: 8, children: [
                for (final f in active)
                  InputChip(
                    visualDensity: VisualDensity.compact,
                    label: Text(f.chosen!),
                    deleteButtonTooltipMessage: familyText(context, 'Enlever', 'Remove'),
                    onDeleted: f.clear,
                  ),
              ]),
            ),
        ],
      ),
    );
  }
}

class _FilterSheet extends ConsumerWidget {
  const _FilterSheet();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final filters = _filters(context, ref);
    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (final f in filters)
              if (f.choices.isNotEmpty) ...[
                Text(f.title, style: Theme.of(context).textTheme.titleSmall),
                Wrap(spacing: 6, children: [
                  for (final (label, selected, pick) in f.choices)
                    FilterChip(
                        visualDensity: VisualDensity.compact,
                        label: Text(label),
                        selected: selected,
                        onSelected: (_) => pick()),
                ]),
                const SizedBox(height: 12),
              ],
            Row(children: [
              if (filters.any((f) => f.chosen != null))
                TextButton(
                    onPressed: () {
                      for (final f in filters) {
                        f.clear();
                      }
                    },
                    child: Text(familyText(context, 'Tout effacer', 'Clear all'))),
              const Spacer(),
              FilledButton(onPressed: () => Navigator.pop(context), child: Text(familyText(context, 'Voir', 'Show'))),
            ]),
          ],
        ),
      ),
    );
  }
}
