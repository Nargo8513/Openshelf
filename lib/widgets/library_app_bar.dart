import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../controllers/display_preferences_controller.dart';
import '../models/display_preferences.dart';
import '../l10n/l10n_extension.dart';
import '../views/family/sync_status.dart' show SyncAlert;
import '../views/settings/sections/family_section.dart' show familyText;
import '../views/book_form/add_book_modal.dart';
import '../views/family/here_switch.dart';
import 'display_settings_menu.dart';

class LibraryAppBar extends ConsumerWidget implements PreferredSizeWidget {
  final bool searchVisible;
  final VoidCallback onSearchToggle;

  const LibraryAppBar({
    super.key,
    required this.searchVisible,
    required this.onSearchToggle,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final viewMode = ref.watch(displayPreferencesProvider.select((p) => p.viewMode));
    final controller = ref.read(displayPreferencesProvider.notifier);

    return AppBar(
      title: FittedBox(
        fit: BoxFit.scaleDown,
        alignment: Alignment.centerLeft,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(context.l10n.libraryTitle),
            const SizedBox(height: 4),
            const HereSwitch(),
          ],
        ),
      ),
      toolbarHeight: _height,
      actions: [
        const SyncAlert(),
        HeaderIconButton(
          icon: Icons.search,
          tooltip: familyText(context, 'Chercher', 'Search'),
          isActive: searchVisible,
          onPressed: onSearchToggle,
        ),
        HeaderIconButton(
          icon: viewMode == LibraryViewMode.list
              ? Icons.grid_view
              : Icons.view_list,
          tooltip: viewMode == LibraryViewMode.list
              ? familyText(context, 'Afficher en grille', 'Show as a grid')
              : familyText(context, 'Afficher en liste', 'Show as a list'),
          onPressed: controller.toggleViewMode,
        ),
        HeaderIconButton(
          icon: Icons.tune,
          tooltip: familyText(context, 'Affichage', 'Display'),
          onPressed: () => DisplaySettingsMenu.show(context),
        ),
        const AddMenuButton(),
        const SizedBox(width: 4),
      ],
    );
  }

  static const _height = 76.0;

  @override
  Size get preferredSize => const Size.fromHeight(_height);
}

/// Opens every way to add something. Scanning, by far the most used, has the
/// floating button.
class AddMenuButton extends StatelessWidget {
  const AddMenuButton({super.key});

  @override
  Widget build(BuildContext context) => HeaderIconButton(
      icon: Icons.add, tooltip: context.l10n.addBook, onPressed: () => AddBookModal.show(context));
}

/// The icons at the top of every screen: bare, with the accent when what they
/// open is shown.
class HeaderIconButton extends StatelessWidget {
  final IconData icon;
  final VoidCallback onPressed;
  final bool isActive;

  /// Read aloud, and shown after a long press.
  final String? tooltip;

  const HeaderIconButton({
    super.key,
    this.tooltip,
    required this.icon,
    required this.onPressed,
    this.isActive = false,
  });

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return IconButton(
      icon: Icon(icon),
      tooltip: tooltip,
      // Four of them and the title have to fit on a narrow phone.
      constraints: const BoxConstraints.tightFor(width: 44, height: 48),
      padding: EdgeInsets.zero,
      onPressed: () {
        HapticFeedback.selectionClick();
        onPressed();
      },
      color: isActive ? colorScheme.primary : colorScheme.onSurface,
    );
  }
}
