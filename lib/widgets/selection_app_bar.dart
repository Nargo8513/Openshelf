import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../controllers/book_selection_controller.dart';
import '../controllers/database_provider.dart';
import '../l10n/l10n_extension.dart';
import '../views/family/bulk_actions.dart';
import '../views/settings/sections/family_section.dart' show familyText;
import 'library_app_bar.dart';
import '../controllers/app_settings_controller.dart';

/// Contextual Top App Bar displayed when books are selected in multi-select mode.
class SelectionAppBar extends ConsumerWidget implements PreferredSizeWidget {
  final List<int> visibleBookIds;

  const SelectionAppBar({
    super.key,
    required this.visibleBookIds,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final selectedIds = ref.watch(bookSelectionProvider);
    final selectionController = ref.read(bookSelectionProvider.notifier);
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final l10n = context.l10n;

    final isAllSelected = visibleBookIds.isNotEmpty &&
        visibleBookIds.every((id) => selectedIds.contains(id));

    return AppBar(
      scrolledUnderElevation: 0,
      backgroundColor: colorScheme.surfaceContainerHighest,
      leading: BoxedIconButton(
        icon: Icons.close,
        tooltip: familyText(context, 'Terminer', 'Done'),
        onPressed: () => selectionController.clear(),
      ),
      title: Text(
        l10n.bulkSelectionCount(selectedIds.length),
        style: theme.textTheme.titleMedium?.copyWith(
          fontWeight: FontWeight.bold,
        ),
      ),
      toolbarHeight: 64,
      actions: [
        // Select All / Deselect All
        BoxedIconButton(
          icon: isAllSelected ? Icons.deselect : Icons.select_all,
          tooltip: isAllSelected
              ? familyText(context, 'Tout décocher', 'Select none')
              : familyText(context, 'Tout cocher', 'Select all'),
          onPressed: () {
            selectionController.toggleAll(visibleBookIds);
          },
        ),
        const SizedBox(width: 8),

        // Lend, move, mark as read, or edit the records
        BoxedIconButton(
          icon: Icons.checklist,
          tooltip: familyText(context, 'Que faire avec la sélection', 'What to do with the selection'),
          onPressed: () => showBulkActions(context, selectedIds),
        ),
        const SizedBox(width: 8),

        // Mark as read: the quick way to update the library
        FilledButton.tonal(
          style: FilledButton.styleFrom(
              minimumSize: const Size(40, 40),
              padding: const EdgeInsets.symmetric(horizontal: 12),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10))),
          onPressed: selectedIds.isEmpty ? null : () => showBulkActions(context, selectedIds, read: true),
          child: Text(familyText(context, 'Lu', 'Read')),
        ),
        const SizedBox(width: 8),

        // Bulk Delete Action
        BoxedIconButton(
          icon: Icons.delete_outline,
          tooltip: l10n.delete,
          onPressed: () => _confirmBulkDelete(context, ref, selectedIds.toList()),
        ),
        const SizedBox(width: 16),
      ],
    );
  }

  Future<void> _confirmBulkDelete(BuildContext context, WidgetRef ref, List<int> bookIds) async {
    if (bookIds.isEmpty) return;
    final l10n = context.l10n;
    final count = bookIds.length;
    final messenger = ScaffoldMessenger.of(context);

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(l10n.bulkDeleteTitle),
        content: Text(familyText(
            ctx,
            'Supprimer les $count fiches choisies ? Elles restent 30 jours dans la corbeille (Réglages > Corbeille).',
            'Delete the $count selected records? They stay in the trash for 30 days (Settings > Trash).')),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(l10n.cancel),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: Theme.of(ctx).colorScheme.error,
              foregroundColor: Theme.of(ctx).colorScheme.onError,
            ),
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(l10n.delete),
          ),
        ],
      ),
    );

    if (confirmed == true && context.mounted) {
      final settings = ref.read(appSettingsProvider);
      await ref.read(databaseProvider).bookDao.bulkDeleteBooks(
        bookIds,
        pruneEnabled: settings.pruneOrphanCategories,
        excludedIds: settings.excludedCategoriesFromPruning,
      );
      ref.read(bookSelectionProvider.notifier).clear();
      messenger.showSnackBar(
        SnackBar(content: Text(l10n.bulkDeleteSuccess(count))),
      );
    }
  }

  @override
  Size get preferredSize => const Size.fromHeight(64);
}
