import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../controllers/books_controller.dart';
import '../../controllers/library_grouping_controller.dart';
import '../../services/family_library.dart';
import '../../utils/book_classes.dart';
import '../settings/sections/family_section.dart' show familyText;

class LibraryGroupingBar extends ConsumerWidget {
  const LibraryGroupingBar({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final homes = <String>[];
    for (final home in ref.watch(bookMarksProvider).value?.homes.values ?? const <String>[]) {
      if (!homes.any((h) => FamilyLibrary.sameLabel(h, home))) homes.add(home);
    }
    homes.sort();
    final selected = ref.watch(homeFilterProvider);
    final classes = ref.watch(classFilterProvider);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SegmentedButton<LibraryGrouping>(
            showSelectedIcon: false,
            segments: [
              ButtonSegment(value: LibraryGrouping.books, label: Text(familyText(context, 'Tout', 'All'))),
              ButtonSegment(value: LibraryGrouping.collections, label: Text(familyText(context, 'Séries', 'Series'))),
              ButtonSegment(value: LibraryGrouping.authors, label: Text(familyText(context, 'Auteurs', 'Authors'))),
            ],
            selected: {ref.watch(libraryGroupingProvider)},
            onSelectionChanged: (v) => ref.read(libraryGroupingProvider.notifier).set(v.first),
          ),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                _ClassMenu(
                  label: 'Type',
                  selected: classes.kind,
                  values: [
                    for (final kind in BookClass.kinds) (kind, kind),
                    (ClassFilterController.unsorted, familyText(context, 'À classer', 'Not sorted yet')),
                  ],
                  onSelected: ref.read(classFilterProvider.notifier).setKind,
                ),
                _ClassMenu(
                  label: 'Genre',
                  selected: classes.genre,
                  values: [
                    for (final genre
                        in BookClass.genresOf(ref.watch(bookMarksProvider).value?.classes.values ?? const []))
                      (genre, genre),
                  ],
                  onSelected: ref.read(classFilterProvider.notifier).setGenre,
                ),
                // Nothing to choose while every book is in the same house.
                if (homes.isNotEmpty || selected != null)
                  for (final home in [null, FamilyLibrary.mainHome, ...homes])
                    Padding(
                      padding: const EdgeInsets.only(right: 8, top: 4),
                      child: ChoiceChip(
                        visualDensity: VisualDensity.compact,
                        label: Text(home ?? familyText(context, 'Partout', 'Everywhere')),
                        selected: selected == home,
                        onSelected: (_) => ref.read(homeFilterProvider.notifier).set(home),
                      ),
                    ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// A chip that opens the list of types or genres.
class _ClassMenu extends StatelessWidget {
  final String label;
  final String? selected;
  final List<(String, String)> values;
  final ValueChanged<String?> onSelected;
  const _ClassMenu({required this.label, required this.selected, required this.values, required this.onSelected});

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(right: 8, top: 4),
        child: MenuAnchor(
          menuChildren: [
            MenuItemButton(onPressed: () => onSelected(null), child: Text(familyText(context, 'Tous', 'All'))),
            for (final (value, text) in values)
              MenuItemButton(
                onPressed: () => onSelected(value),
                trailingIcon: value == selected ? const Icon(Icons.check) : null,
                child: Text(text),
              ),
          ],
          builder: (context, menu, _) => FilterChip(
            visualDensity: VisualDensity.compact,
            showCheckmark: false,
            avatar: const Icon(Icons.arrow_drop_down),
            label: Text(values.where((v) => v.$1 == selected).firstOrNull?.$2 ?? label),
            selected: selected != null,
            onSelected: (_) => menu.isOpen ? menu.close() : menu.open(),
          ),
        ),
      );
}
