import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../controllers/books_controller.dart';
import '../../controllers/library_grouping_controller.dart';
import '../../services/family_library.dart';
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
          // Nothing to choose while every book is in the same house.
          if (homes.isNotEmpty || selected != null)
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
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
