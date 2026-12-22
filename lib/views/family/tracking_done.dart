import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../controllers/database_provider.dart';
import '../../controllers/family_library_controller.dart';
import '../../controllers/library_grouping_controller.dart';
import '../../services/family_library.dart';
import '../settings/sections/family_section.dart' show familyText;

/// What ends the wait for an item: given back, got back or bought. Null when
/// it waits for nothing.
({IconData icon, String label})? trackingDone(BuildContext context, ItemPlace place, {bool several = false}) {
  String t(String fr, String en) => familyText(context, fr, en);
  return switch (place) {
    ItemPlace.borrowed => (
        icon: Icons.assignment_return_outlined,
        label: several ? t('Rendus', 'Returned') : t('Rendu', 'Returned')
      ),
    ItemPlace.lent => (
        icon: Icons.assignment_turned_in_outlined,
        label: several ? t('Récupérés', 'Got them back') : t('Récupéré', 'Got it back')
      ),
    ItemPlace.wish => (icon: Icons.shopping_bag_outlined, label: t('Acheté', 'Bought')),
    _ => null,
  };
}

/// Does it for [items], all in the same place, then says so for a moment with
/// a way to take it back.
Future<void> finishTracking(BuildContext context, WidgetRef ref, List<FamilyItem> items) async {
  final done = trackingDone(context, items.first.place, several: items.length > 1);
  if (done == null) return;
  final library = ref.read(familyLibraryProvider);
  final db = ref.read(databaseProvider);
  final home = ref.read(hereProvider);
  final messenger = ScaffoldMessenger.of(context);
  final what = items.length == 1 ? items.single.book.title : '${items.length}';
  final text = familyText(context, '${done.label} : $what', '${done.label}: $what');
  final undo = familyText(context, 'Annuler', 'Undo');
  final failed = familyText(context, 'La modification a échoué.', 'The change failed.');

  Future<bool> attempt(Future<void> Function() change) async {
    try {
      await db.transaction(change);
      return true;
    } catch (e) {
      debugPrint('Tracking change failed: $e');
      if (messenger.mounted) messenger.showSnackBar(SnackBar(content: Text(failed)));
      return false;
    }
  }

  final undos = <Future<void> Function()>[];
  final saved = await attempt(() async {
    for (final i in items) {
      final id = i.book.id;
      switch (i.place) {
        case ItemPlace.borrowed:
          await library.giveBack(id);
          undos.add(() => library.undoGiveBack(id));
        case ItemPlace.lent:
          if (await library.recover(id) case final back?) undos.add(back);
        case ItemPlace.wish:
          undos.add(await library.markBought(id, home: home));
        default:
      }
    }
  });
  if (!saved || !messenger.mounted) return;
  messenger.hideCurrentSnackBar();
  messenger.showSnackBar(SnackBar(
      content: Text(text, maxLines: 1, overflow: TextOverflow.ellipsis),
      duration: const Duration(seconds: 6),
      persist: false,
      action: SnackBarAction(
          label: undo,
          onPressed: () => attempt(() async {
                for (final back in undos) {
                  await back();
                }
              }))));
}

/// The button for it in the lists: the same colour and an icon everywhere, so
/// that it does not look like a status.
class TrackingButton extends ConsumerWidget {
  final List<FamilyItem> items;
  const TrackingButton(this.items, {super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final done = trackingDone(context, items.first.place, several: items.length > 1);
    if (done == null) return const SizedBox.shrink();
    return FilledButton.tonalIcon(
      style: FilledButton.styleFrom(padding: const EdgeInsets.symmetric(horizontal: 12)),
      onPressed: () => finishTracking(context, ref, items),
      icon: Icon(done.icon, size: 18),
      label: Text(done.label),
    );
  }
}
