import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../controllers/family_library_controller.dart';
import '../../controllers/family_sync_controller.dart';
import '../../controllers/library_grouping_controller.dart';
import '../../controllers/maintenance_controller.dart';
import '../../services/family_library.dart';
import '../../services/reminder_service.dart';
import '../settings/sections/family_section.dart' show familyText;
import 'family_dialogs.dart';
import 'loan_flow.dart' show extendLoans;

/// One thing that can be done from the record of a book or game.
typedef RecordAction = ({IconData icon, String label, VoidCallback run});

/// What moves an item between the library, loans and the wish list. The main
/// ones are shown as buttons, the others are behind "More".
({List<RecordAction> main, List<RecordAction> more}) placeActions(BuildContext context, WidgetRef ref, FamilyItem item) {
  final library = ref.read(familyLibraryProvider);
  final id = item.book.id;
  String t(String fr, String en) => familyText(context, fr, en);

  Future<void> run(Future<void> Function() action) async {
    final messenger = ScaffoldMessenger.of(context);
    final failed = t('La modification a échoué.', 'The change failed.');
    try {
      await action();
    } catch (e) {
      debugPrint('Family action failed: $e');
      messenger.showSnackBar(SnackBar(content: Text(failed)));
    }
  }

  Future<void> loan({required bool lending}) async {
    final data = await library.load();
    if (!context.mounted) return;
    final answer = await askLoan(
      context,
      title: lending ? t('Prêter', 'Lend') : t('Livre emprunté', 'Borrowed'),
      personLabel: lending ? t('À qui ?', 'To whom?') : t('Prêté par', 'Lent by'),
      suggestions: knownPeople(data, library: !lending),
    );
    if (answer == null || !context.mounted) return;
    final extensions = [
      if (lending && item.isGame)
        for (final e in data.extensionsOf(item)) if (e.canBeLent) e,
    ];
    final all = extensions.isNotEmpty &&
        (await showDialog<bool>(
              context: context,
              builder: (context) => AlertDialog(
                title: Text(t('Prêter aussi ses extensions ?', 'Lend its expansions too?')),
                content: Text([for (final e in extensions) e.book.title].join('\n')),
                actions: [
                  TextButton(onPressed: () => Navigator.pop(context, false), child: Text(t('Non', 'No'))),
                  FilledButton(onPressed: () => Navigator.pop(context, true), child: Text(t('Oui, toutes', 'Yes, all'))),
                ],
              ),
            ) ??
            false);
    if (!context.mounted) return;
    await run(() async {
      if (!lending) {
        await library.borrow(id, person: answer.$1, due: answer.$2);
        if (answer.$2 != null && ref.read(remindersProvider)) await ReminderService.askPermission();
        return;
      }
      for (final i in [id, if (all) for (final e in extensions) e.book.id]) {
        await library.lend(i, person: answer.$1, due: answer.$2);
      }
    });
  }

  Future<void> part() async {
    final people = knownPeople(await library.load());
    if (!context.mounted) return;
    final answer = await askParting(context, count: 1, suggestions: people, given: !item.forSale);
    if (answer == null || !context.mounted) return;
    await run(() => library.partWith(id, given: answer.given, person: answer.person));
  }

  final wish = (
    icon: Icons.shopping_cart_outlined,
    label: t('À acheter', 'To buy'),
    run: () => run(() => library.addWish(id, member: ref.read(familySyncProvider).config?.name)),
  );
  RecordAction borrowed(String label) =>
      (icon: Icons.local_library_outlined, label: label, run: () => loan(lending: false));

  return switch (item.place) {
    ItemPlace.borrowed => (
        main: [
          (icon: Icons.assignment_return_outlined, label: t('Rendu', 'Returned'), run: () => run(() => library.giveBack(id))),
          (
            icon: Icons.event_outlined,
            label: t('Prolonger', 'Extend'),
            run: () => run(() => extendLoans(context, ref, [item]))
          ),
        ],
        more: const [],
      ),
    ItemPlace.lent => (
        main: [
          (icon: Icons.assignment_return_outlined, label: t('Récupéré', 'Got it back'), run: () => run(() => library.recover(id))),
        ],
        more: const [],
      ),
    ItemPlace.wish => (
        main: [
          (
            icon: Icons.shopping_bag_outlined,
            label: t('Acheté', 'Bought'),
            run: () => run(() => library.markBought(id, home: ref.read(hereProvider)))
          ),
          borrowed(t('Emprunté', 'Borrowed')),
        ],
        more: [
          (
            icon: Icons.remove_shopping_cart_outlined,
            label: t('Retirer de la liste', 'Remove from list'),
            run: () => run(() => library.removeWish(id))
          ),
        ],
      ),
    ItemPlace.returned => (main: [borrowed(t('Emprunté à nouveau', 'Borrowed again')), wish], more: const []),
    ItemPlace.gone => (
        main: [
          (icon: Icons.undo, label: t('On l\'a toujours', 'We still have it'), run: () => run(() => library.takeBack(id))),
        ],
        more: const [],
      ),
    ItemPlace.owned => (
        main: [
          if (item.canBeLent)
            (icon: Icons.handshake_outlined, label: t('Prêter', 'Lend'), run: () => loan(lending: true)),
        ],
        more: [
          (icon: Icons.outbox_outlined, label: t('On ne l\'a plus', 'We no longer have it'), run: part),
          borrowed(t('C\'est un emprunt', 'It is borrowed')),
          wish,
        ],
      ),
  };
}
