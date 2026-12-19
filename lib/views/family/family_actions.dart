import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../controllers/family_library_controller.dart';
import '../../controllers/family_sync_controller.dart';
import '../../controllers/library_grouping_controller.dart';
import '../../services/family_library.dart';
import '../settings/sections/family_section.dart' show familyText;
import 'family_dialogs.dart';

/// Buttons that move an item between the library, loans and the wish list.
class FamilyActions extends ConsumerWidget {
  final FamilyItem item;
  const FamilyActions({super.key, required this.item});

  Future<void> _run(BuildContext context, Future<void> Function() action) async {
    final messenger = ScaffoldMessenger.of(context);
    final failed = familyText(context, 'La modification a échoué.', 'The change failed.');
    try {
      await action();
    } catch (e) {
      debugPrint('Family action failed: $e');
      messenger.showSnackBar(SnackBar(content: Text(failed)));
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final library = ref.read(familyLibraryProvider);
    final id = item.book.id;
    String t(String fr, String en) => familyText(context, fr, en);

    Future<void> loan({required bool lending}) async {
      final people = knownPeople(await library.load(), library: !lending);
      if (!context.mounted) return;
      final answer = await askLoan(
        context,
        title: lending ? t('Prêter', 'Lend') : t('Livre emprunté', 'Borrowed'),
        personLabel: lending ? t('À qui ?', 'To whom?') : t('Prêté par', 'Lent by'),
        suggestions: people,
      );
      if (answer == null || !context.mounted) return;
      await _run(
          context,
          () => lending
              ? library.lend(id, person: answer.$1, due: answer.$2)
              : library.borrow(id, person: answer.$1, due: answer.$2));
    }

    return Wrap(
      spacing: 8,
      runSpacing: 4,
      children: switch (item.place) {
        ItemPlace.borrowed => [
            FilledButton.tonal(
                onPressed: () => _run(context, () => library.giveBack(id)), child: Text(t('Rendu', 'Returned'))),
          ],
        ItemPlace.lent => [
            FilledButton.tonal(
                onPressed: () => _run(context, () => library.recover(id)), child: Text(t('Récupéré', 'Got it back'))),
          ],
        ItemPlace.wish => [
            FilledButton.tonal(
                onPressed: () => _run(context, () => library.markBought(id, home: ref.read(hereProvider))), child: Text(t('Acheté', 'Bought'))),
            OutlinedButton(onPressed: () => loan(lending: false), child: Text(t('Emprunté', 'Borrowed'))),
            TextButton(
                onPressed: () => _run(context, () => library.removeWish(id)),
                child: Text(t('Retirer de la liste', 'Remove from list'))),
          ],
        ItemPlace.returned => [
            OutlinedButton(
                onPressed: () => loan(lending: false), child: Text(t('Emprunté à nouveau', 'Borrowed again'))),
            OutlinedButton(
                onPressed: () => _run(
                    context, () => library.addWish(id, member: ref.read(familySyncProvider).config?.name)),
                child: Text(t('À acheter', 'To buy'))),
          ],
        ItemPlace.gone => [
            OutlinedButton(
                onPressed: () => _run(context, () => library.takeBack(id)),
                child: Text(t('On l\'a toujours', 'We still have it'))),
          ],
        ItemPlace.owned => [
            OutlinedButton(onPressed: () => loan(lending: true), child: Text(t('Prêter', 'Lend'))),
            OutlinedButton(
                onPressed: () async {
                  final people = knownPeople(await library.load());
                  if (!context.mounted) return;
                  final answer = await askParting(context, count: 1, suggestions: people, given: !item.forSale);
                  if (answer == null || !context.mounted) return;
                  await _run(context, () => library.partWith(id, given: answer.given, person: answer.person));
                },
                child: Text(t('On ne l\'a plus', 'We no longer have it'))),
            OutlinedButton(
                onPressed: () => loan(lending: false), child: Text(t('C\'est un emprunt', 'It is borrowed'))),
            OutlinedButton(
                onPressed: () => _run(
                    context, () => library.addWish(id, member: ref.read(familySyncProvider).config?.name)),
                child: Text(t('À acheter', 'To buy'))),
          ],
      },
    );
  }
}
