import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../controllers/family_sync_controller.dart';
import '../../controllers/library_navigation_controller.dart';
import '../../l10n/l10n_extension.dart';
import '../settings/sections/family_section.dart' show familyText;
import '../settings/settings_view.dart';
import 'add_scan_view.dart' show scanAndCheck;
import 'backups_view.dart';
import 'here_switch.dart';
import 'sync_status.dart';
import 'trash_view.dart';

/// Goes back from the shelves or the statistics to the page that opens them.
class BackToMore extends ConsumerWidget {
  final Color? color;
  const BackToMore({super.key, this.color});

  @override
  Widget build(BuildContext context, WidgetRef ref) => BackButton(
      color: color, onPressed: () => ref.read(libraryNavigationProvider.notifier).setIndex(5));
}

/// What is not needed every day.
class MoreView extends ConsumerWidget {
  const MoreView({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    String t(String fr, String en) => familyText(context, fr, en);
    final sync = ref.watch(familySyncProvider);
    final last = sync.lastSuccess;
    void page(Widget view) => Navigator.push(context, MaterialPageRoute<void>(builder: (_) => view));
    void tab(int index) => ref.read(libraryNavigationProvider.notifier).setIndex(index);
    Widget tile(IconData icon, String title, String subtitle, VoidCallback onTap) => ListTile(
        leading: Icon(icon),
        title: Text(title),
        subtitle: Text(subtitle),
        trailing: const Icon(Icons.chevron_right),
        onTap: onTap);
    return Scaffold(
      appBar: AppBar(title: Text(t('Plus', 'More')), actions: const [SyncAlert(), SizedBox(width: 8)]),
      body: PullToSync(
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          children: [
            tile(Icons.help_outline, t('Je l\'ai déjà ?', 'Do we have it?'),
                t('Scanne en magasin : oui ou non, sans rien ajouter', 'Scan in the shop: yes or no, nothing is added'),
                () => scanAndCheck(Navigator.of(context, rootNavigator: true))),
            const Divider(height: 1),
            tile(Icons.bookmarks_outlined, context.l10n.navShelves,
                t('Étagères, catégories, éditeurs, « Lu par »', 'Shelves, categories, publishers, "Read by"'), () => tab(1)),
            tile(Icons.bar_chart_outlined, context.l10n.navStats, t('Ce que vous avez et ce que tu lis', 'What you have and read'),
                () => tab(2)),
            const Divider(height: 1),
            ListTile(
              leading: const Icon(Icons.home_outlined),
              title: Text(t('Ce téléphone est', 'This phone is')),
              subtitle: const Align(alignment: Alignment.centerLeft, child: HereSwitch()),
            ),
            tile(
                sync.error == null ? Icons.sync : Icons.cloud_off,
                t('Synchroniser', 'Sync'),
                sync.config == null
                    ? t('Le partage n\'est pas activé', 'Sharing is off')
                    : sync.running
                        ? t('En cours…', 'Running…')
                        : last == null
                            ? t('Pas encore faite', 'Not done yet')
                            : t('Dernière fois à ${TimeOfDay.fromDateTime(last).format(context)}',
                                'Last time at ${TimeOfDay.fromDateTime(last).format(context)}'),
                () => syncNow(context, ref)),
            tile(Icons.settings_outlined, context.l10n.settingsTitle, t('Partage, recherche, apparence', 'Sharing, search, appearance'),
                () => SettingsView.show(context)),
            tile(Icons.inventory_2_outlined, t('Sauvegardes', 'Backups'), t('Une copie par semaine', 'One copy a week'),
                () => page(const BackupsView())),
            tile(Icons.delete_outline, t('Corbeille', 'Trash'), t('Fiches supprimées depuis 30 jours', 'Records deleted in the last 30 days'),
                () => page(const TrashView())),
          ],
        ),
      ),
    );
  }
}
