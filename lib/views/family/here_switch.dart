import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../controllers/books_controller.dart';
import '../../controllers/library_grouping_controller.dart';
import '../../services/family_library.dart';
import '../settings/sections/family_section.dart' show familyText;
import 'bulk_actions.dart' show askHome;

/// Says in which house this phone is. One tap goes to the other house; a long
/// press, or more than two houses, gives the whole choice.
class HereSwitch extends ConsumerWidget {
  const HereSwitch({super.key});

  Future<void> _change(BuildContext context, WidgetRef ref, {required bool choose}) async {
    HapticFeedback.selectionClick();
    final here = ref.read(hereProvider);
    final homes = <String>[];
    for (final home in [
      FamilyLibrary.mainHome,
      FamilyLibrary.otherHome,
      ...?ref.read(bookMarksProvider).value?.homes.values,
      here,
    ]) {
      if (!homes.any((h) => FamilyLibrary.sameLabel(h, home))) homes.add(home);
    }
    final controller = ref.read(hereProvider.notifier);
    if (homes.length == 2 && !choose) {
      controller.set(homes.firstWhere((h) => !FamilyLibrary.sameLabel(h, here)));
      return;
    }
    final chosen = await askHome(context, known: homes, current: here);
    if (chosen != null) controller.set(chosen);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final here = ref.watch(hereProvider);
    final colors = Theme.of(context).colorScheme;
    // The other house stands out, so that it is not left on by mistake.
    final away = !FamilyLibrary.sameLabel(here, FamilyLibrary.mainHome);
    final foreground = away ? colors.onPrimaryContainer : colors.onSurfaceVariant;
    return Semantics(
      button: true,
      label: familyText(context, 'Maison de ce téléphone', 'House of this phone'),
      child: Material(
        color: away ? colors.primaryContainer : colors.surfaceContainerHighest.withValues(alpha: 0.5),
        borderRadius: BorderRadius.circular(16),
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: () => _change(context, ref, choose: false),
          onLongPress: () => _change(context, ref, choose: true),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.home_outlined, size: 16, color: foreground),
                const SizedBox(width: 6),
                Text(here,
                    maxLines: 1,
                    style: TextStyle(fontSize: 13, height: 1.2, fontWeight: FontWeight.w600, color: foreground)),
                const SizedBox(width: 6),
                Icon(Icons.swap_horiz, size: 16, color: foreground),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
