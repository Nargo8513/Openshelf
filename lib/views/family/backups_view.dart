import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../controllers/app_settings_controller.dart';
import '../../controllers/database_provider.dart';
import '../../controllers/family_sync_controller.dart';
import '../../controllers/import_controller.dart';
import '../../controllers/maintenance_controller.dart';
import '../../services/backup_keeper.dart';
import '../../services/data_migration_service.dart';
import '../settings/sections/family_section.dart' show familyText;
import 'family_dialogs.dart';

/// The weekly copies, on this phone and in the shared folder.
class BackupsView extends ConsumerStatefulWidget {
  const BackupsView({super.key});

  @override
  ConsumerState<BackupsView> createState() => _BackupsViewState();
}

class _BackupsViewState extends ConsumerState<BackupsView> {
  List<StoredBackup>? _here;

  /// Null while loading, or when the folder cannot be reached.
  List<StoredBackup>? _shared;
  bool _sharedFailed = false;
  bool _busy = false;

  String _t(String fr, String en) => familyText(context, fr, en);

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final keeper = await ref.read(backupKeeperProvider.future);
    final here = await keeper.here();
    if (!mounted) return;
    setState(() => _here = here);
    final config = ref.read(familySyncProvider).config;
    final store = config?.openStore();
    if (config == null || store == null) return;
    try {
      final shared = BackupKeeper.sorted(await store.list(), member: config.name);
      if (mounted) {
        setState(() {
          _shared = shared;
          _sharedFailed = false;
        });
      }
    } catch (e) {
      debugPrint('Listing the shared copies failed: $e');
      if (mounted) setState(() => _sharedFailed = true);
    } finally {
      store.close();
    }
  }

  Future<void> _run(String done, Future<void> Function() work) async {
    final messenger = ScaffoldMessenger.of(context);
    final failed = _t('Cela n\'a pas marché. Rien n\'a été perdu.', 'It did not work. Nothing was lost.');
    setState(() => _busy = true);
    try {
      await work();
      messenger.showSnackBar(SnackBar(content: Text(done)));
    } catch (e) {
      debugPrint('Backup failed: $e');
      messenger.showSnackBar(SnackBar(content: Text(failed)));
    }
    if (!mounted) return;
    setState(() => _busy = false);
    await _load();
  }

  Future<void> _now() => _run(_t('Copie faite', 'Copy made'), () async {
        final keeper = await ref.read(backupKeeperProvider.future);
        await keeper.keepHere(force: true);
        final config = ref.read(familySyncProvider).config;
        final store = config?.openStore();
        if (config == null || store == null) return;
        try {
          await keeper.keepShared(store, config.name, force: true);
        } finally {
          store.close();
        }
      });

  Future<void> _restore(StoredBackup backup) async {
    final day = formatDay(context, backup.day);
    final sure = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(_t('Reprendre la copie du $day ?', 'Go back to the copy of $day?')),
        content: Text([
          _t('Les livres supprimés depuis reviennent, et les autres reprennent leurs informations de ce jour-là. Les livres ajoutés depuis restent.',
              'Books deleted since then come back, and the others get their details of that day. Books added since then stay.'),
          _t('Une copie d\'aujourd\'hui est faite avant, au cas où.', 'A copy of today is made first, just in case.'),
          _t('Pour un seul livre effacé, la corbeille est plus simple.', 'For a single deleted book, the trash is easier.'),
        ].join('\n\n')),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: Text(_t('Annuler', 'Cancel'))),
          FilledButton(onPressed: () => Navigator.pop(context, true), child: Text(_t('Reprendre', 'Go back'))),
        ],
      ),
    );
    if (sure != true || !mounted) return;
    await _run(_t('La copie du $day est reprise', 'Back to the copy of $day'), () async {
      final keeper = await ref.read(backupKeeperProvider.future);
      var file = backup.file;
      if (file == null) {
        final store = ref.read(familySyncProvider).config!.openStore()!;
        try {
          file = await keeper.fetch(store, backup);
        } finally {
          store.close();
        }
      }
      if (file == null) throw StateError('missing copy');
      // Today's copy would replace the one being restored if it has its name.
      final source = await file.copy('${file.path}.tmp.zip');
      await keeper.keepHere(force: true);
      try {
        await DataMigrationService(ref.read(databaseProvider))
            .importFromBackup(source, compress: ref.read(appSettingsProvider).compressImages);
      } finally {
        await source.delete();
      }
      if (mounted) ImportController.refreshAll(ref);
    });
  }

  List<Widget> _section(String title, String about, List<StoredBackup> copies) => [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 20, 16, 4),
          child: Text(title, style: Theme.of(context).textTheme.titleMedium),
        ),
        Padding(padding: const EdgeInsets.symmetric(horizontal: 16), child: Text(about)),
        if (copies.isEmpty)
          Padding(padding: const EdgeInsets.all(16), child: Text(_t('Aucune copie pour l\'instant.', 'No copy yet.'))),
        for (final copy in copies)
          ListTile(
            leading: const Icon(Icons.inventory_2_outlined),
            title: Text(formatDay(context, copy.day)),
            trailing: TextButton(onPressed: _busy ? null : () => _restore(copy), child: Text(_t('Reprendre', 'Go back'))),
          ),
      ];

  @override
  Widget build(BuildContext context) {
    final here = _here;
    final sharing = ref.watch(familySyncProvider.select((s) => s.config != null));
    return Scaffold(
      appBar: AppBar(title: Text(_t('Sauvegardes', 'Backups'))),
      body: here == null
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.only(bottom: 32),
              children: [
                if (_busy) const LinearProgressIndicator(),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
                  child: Text(_t('Une copie se fait toute seule chaque semaine, à l\'ouverture de l\'app.',
                      'A copy is made by itself every week, when the app opens.')),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
                  child: FilledButton.tonalIcon(
                      onPressed: _busy ? null : _now,
                      icon: const Icon(Icons.save_outlined),
                      label: Text(_t('Faire une copie maintenant', 'Make a copy now'))),
                ),
                ..._section(
                    _t('Sur ce téléphone', 'On this phone'),
                    _t('Complètes, sans les images. Les ${BackupKeeper.keptHere} dernières sont gardées.',
                        'Complete, without the pictures. The last ${BackupKeeper.keptHere} are kept.'),
                    here),
                if (sharing)
                  ..._section(
                      _t('Dans le dossier partagé', 'In the shared folder'),
                      _sharedFailed
                          ? _t('Le dossier ne répond pas pour l\'instant.', 'The folder cannot be reached right now.')
                          : _t(
                              'Utiles si le téléphone est perdu. Les notes personnelles, le journal de lecture et les livres gardés pour toi n\'y sont pas. Les ${BackupKeeper.keptShared} dernières sont gardées.',
                              'Useful if the phone is lost. Personal notes, the reading diary and the books kept to yourself are not in them. The last ${BackupKeeper.keptShared} are kept.'),
                      _shared ?? const []),
              ],
            ),
    );
  }
}
