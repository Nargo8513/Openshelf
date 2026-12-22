import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../controllers/family_sync_controller.dart';
import '../../services/webdav_client.dart';
import '../settings/sections/family_section.dart' show familyText;
import '../settings/settings_view.dart';

/// What went wrong, and what to do about it.
String syncProblemText(BuildContext context, SyncException e) {
  String t(String fr, String en) => familyText(context, fr, en);
  return switch (e.problem) {
    SyncProblem.network => t('Pas de connexion. Nouvel essai à la prochaine ouverture.',
        'No connection. It will retry the next time the app opens.'),
    SyncProblem.credentials => t('Adresse e-mail ou mot de passe refusé.', 'Email or password rejected.'),
    SyncProblem.folder => t('Dossier introuvable ou accès refusé. Vérifie son adresse.',
        'Folder not found or access denied. Check its address.'),
    SyncProblem.server => t('La synchronisation a échoué (${e.detail ?? '?'}).', 'Sync failed (${e.detail ?? '?'}).'),
    SyncProblem.badFile => t('Un fichier de partage est illisible. Mettez les deux téléphones à la même version.',
        'A shared file cannot be read. Install the same version on both phones.'),
    SyncProblem.damagedFile => t('Le fichier de l\'autre téléphone est abîmé. Il se répare quand ce téléphone synchronise à son tour.',
        'The file of the other phone is damaged. It is repaired when that phone syncs.'),
    SyncProblem.nameTaken => t('Ce prénom est déjà utilisé par un autre téléphone. Arrête le partage et choisis-en un autre.',
        'Another phone already uses this name. Stop sharing and pick another one.'),
    SyncProblem.manyDeletions => t('${e.detail} livres ont été supprimés sur l\'autre téléphone. Rien n\'a été effacé ici.',
        '${e.detail} books were deleted on the other phone. Nothing was removed here.'),
  };
}

/// Runs the sync now and says how it went.
Future<void> syncNow(BuildContext context, WidgetRef ref) async {
  final messenger = ScaffoldMessenger.of(context);
  final controller = ref.read(familySyncProvider.notifier);
  final container = ProviderScope.containerOf(context, listen: false);
  void say(String text) {
    if (!messenger.mounted) return;
    messenger.hideCurrentSnackBar();
    messenger.showSnackBar(SnackBar(content: Text(text)));
  }

  if (container.read(familySyncProvider).config == null) {
    return say(familyText(context, 'Le partage n\'est pas activé (Plus > Réglages).',
        'Sharing is off (More > Settings).'));
  }
  final fine = familyText(context, 'À jour', 'Up to date');
  if (!container.read(familySyncProvider).running) {
    await controller.sync();
  } else {
    // Already on its way: only waits for the end.
    for (var i = 0; i < 300 && container.read(familySyncProvider).running; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 200));
    }
  }
  final state = container.read(familySyncProvider);
  if (!messenger.mounted) return;
  say(state.error == null ? fine : syncProblemText(messenger.context, state.error!));
}

/// Pull down to sync. The list inside must always scroll.
class PullToSync extends ConsumerWidget {
  final Widget child;
  const PullToSync({super.key, required this.child});

  @override
  Widget build(BuildContext context, WidgetRef ref) =>
      RefreshIndicator(onRefresh: () => syncNow(context, ref), child: child);
}

/// A crossed-out cloud while the last sync failed; nothing otherwise.
class SyncAlert extends ConsumerWidget {
  const SyncAlert({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final failed = ref.watch(familySyncProvider.select((s) => s.config != null && s.error != null));
    if (!failed) return const SizedBox.shrink();
    String t(String fr, String en) => familyText(context, fr, en);
    return IconButton(
      icon: Icon(Icons.cloud_off, color: Theme.of(context).colorScheme.error),
      tooltip: t('Le partage ne passe pas', 'Sharing does not work'),
      onPressed: () {
        final state = ref.read(familySyncProvider);
        final error = state.error;
        if (error == null) return;
        final last = state.lastSuccess;
        showDialog<void>(
          context: context,
          builder: (dialog) => AlertDialog(
            title: Text(t('Le partage ne passe pas', 'Sharing does not work')),
            content: Text([
              syncProblemText(context, error),
              if (last != null)
                t('Dernière réussite à ${TimeOfDay.fromDateTime(last).format(context)}.',
                    'Last success at ${TimeOfDay.fromDateTime(last).format(context)}.'),
              t('Tes changements restent sur ce téléphone et partiront au prochain essai réussi.',
                  'Your changes stay on this phone and leave with the next successful attempt.'),
            ].join('\n\n')),
            actions: [
              TextButton(
                  onPressed: () {
                    Navigator.pop(dialog);
                    SettingsView.show(context);
                  },
                  child: Text(t('Réglages', 'Settings'))),
              FilledButton(
                  onPressed: () {
                    Navigator.pop(dialog);
                    syncNow(context, ref);
                  },
                  child: Text(t('Réessayer', 'Try again'))),
            ],
          ),
        );
      },
    );
  }
}
