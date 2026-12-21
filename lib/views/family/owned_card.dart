import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../controllers/family_library_controller.dart';
import '../../controllers/library_navigation_controller.dart';
import '../../services/family_library.dart';
import '../../utils/book_classes.dart';
import '../settings/sections/family_section.dart' show familyText;

/// What is ours, by type and by house. Lent things count, borrowed ones do
/// not.
class OwnedCard extends ConsumerWidget {
  const OwnedCard({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // This page is built with the app, long before anybody opens it.
    if (ref.watch(libraryNavigationProvider) != 2) return const SizedBox.shrink();
    final items = ref.watch(familyDataProvider).value?.items;
    if (items == null) return const SizedBox.shrink();
    String t(String fr, String en) => familyText(context, fr, en);
    final books = [for (final i in items) if (i.isOwned && !i.isGame) i];
    final games = [for (final i in items) if (i.isOwned && i.isGame && i.extensionOf == null) i];
    final extensions = [for (final i in items) if (i.isOwned && i.isGame && i.extensionOf != null) i];
    final count = FamilyData.count(books);
    final lines = <(String, int)>[
      for (final kind in BookClass.kinds)
        (kind, FamilyData.count(books.where((i) => i.classes.kind == kind)).paper),
      (t('À classer', 'Not sorted'), FamilyData.count(books.where((i) => i.classes.kind == null)).paper),
      (t('Numérique', 'E-books'), count.digital),
      (t('Extensions de jeux', 'Game expansions'), FamilyData.count(extensions).paper),
    ];
    final homes = <String, (List<FamilyItem>, List<FamilyItem>)>{};
    for (final i in [...books, ...games]) {
      final home = i.home;
      if (home == null) continue;
      final entry = homes.putIfAbsent(home, () => ([], []));
      (i.isGame ? entry.$2 : entry.$1).add(i);
    }
    final gameCount = FamilyData.count(games).paper;
    return Card(
      margin: const EdgeInsets.fromLTRB(16, 8, 16, 4),
      clipBehavior: Clip.antiAlias,
      child: ExpansionTile(
        leading: const Icon(Icons.home_outlined),
        title: Text(t('${count.paper} livres et $gameCount jeux à vous', '${count.paper} books and $gameCount games of yours')),
        childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
        children: [
          ConstrainedBox(
            constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.4),
            child: SingleChildScrollView(
              child: Column(
                children: [
                  for (final (label, n) in lines)
                    if (n > 0)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 3),
                        child: Row(children: [Expanded(child: Text(label)), Text('$n')]),
                      ),
                  if (homes.length > 1)
                    for (final MapEntry(:key, :value) in homes.entries)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 3),
                        child: Row(children: [
                          Expanded(child: Text(key)),
                          Text(t('${FamilyData.count(value.$1).paper} livres, ${FamilyData.count(value.$2).paper} jeux',
                              '${FamilyData.count(value.$1).paper} books, ${FamilyData.count(value.$2).paper} games')),
                        ]),
                      ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
