import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../controllers/family_sync_controller.dart';
import '../../../services/webdav_client.dart';
import '../widgets/section_header.dart';

/// Texts are kept here, in French and English, so this family edition never
/// conflicts with the translations maintained upstream.
String familyText(BuildContext context, String fr, String en) =>
    Localizations.localeOf(context).languageCode == 'fr' ? fr : en;

class FamilySection extends ConsumerStatefulWidget {
  const FamilySection({super.key});

  @override
  ConsumerState<FamilySection> createState() => _FamilySectionState();
}

class _FamilySectionState extends ConsumerState<FamilySection> {
  final _form = GlobalKey<FormState>();
  final _name = TextEditingController();
  final _folder = TextEditingController();
  final _user = TextEditingController();
  final _password = TextEditingController();

  @override
  void dispose() {
    _name.dispose();
    _folder.dispose();
    _user.dispose();
    _password.dispose();
    super.dispose();
  }

  String _t(String fr, String en) => familyText(context, fr, en);

  String _problem(SyncException e) => switch (e.problem) {
        SyncProblem.network => _t('Pas de connexion. Nouvel essai à la prochaine ouverture.',
            'No connection. It will retry the next time the app opens.'),
        SyncProblem.credentials => _t('Adresse e-mail ou mot de passe refusé.', 'Email or password rejected.'),
        SyncProblem.folder => _t('Dossier introuvable ou accès refusé. Vérifie son adresse.',
            'Folder not found or access denied. Check its address.'),
        SyncProblem.server => _t('La synchronisation a échoué (${e.detail ?? '?'}).', 'Sync failed (${e.detail ?? '?'}).'),
        SyncProblem.badFile => _t('Un fichier de partage est illisible. Mettez les deux téléphones à la même version.',
            'A shared file cannot be read. Install the same version on both phones.'),
        SyncProblem.nameTaken => _t('Ce prénom est déjà utilisé par un autre téléphone. Arrête le partage et choisis-en un autre.',
            'Another phone already uses this name. Stop sharing and pick another one.'),
        SyncProblem.manyDeletions => _t('${e.detail} livres ont été supprimés sur l\'autre téléphone. Rien n\'a été effacé ici.',
            '${e.detail} books were deleted on the other phone. Nothing was removed here.'),
      };

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(familySyncProvider);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SectionHeader(_t('Partage en famille', 'Family sharing')),
        const SizedBox(height: 12),
        Card(
          margin: EdgeInsets.zero,
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: state.config == null ? _setup() : _status(state),
          ),
        ),
      ],
    );
  }

  Widget _setup() {
    String? required(String? v) => (v ?? '').trim().isEmpty ? _t('À remplir', 'Required') : null;
    return Form(
      key: _form,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(_t('Les livres sont mis en commun par un dossier WebDAV. Ton statut de lecture et ta note sont visibles par '
                  'l\'autre, mais tes commentaires et tes statistiques restent sur ce téléphone.',
              'Books are shared through a WebDAV folder. Your reading status and rating are visible to the other person; '
                  'your notes and statistics stay on this phone.')),
          const SizedBox(height: 16),
          TextFormField(
              controller: _name,
              validator: required,
              decoration: InputDecoration(
                  labelText: _t('Ton prénom', 'Your name'),
                  helperText: _t('Différent sur chaque téléphone', 'Different on each phone'))),
          const SizedBox(height: 12),
          TextFormField(
              controller: _folder,
              keyboardType: TextInputType.url,
              autocorrect: false,
              validator: (v) => FamilySyncConfig.parseFolder(v ?? '') == null
                  ? _t('Adresse complète, en https', 'Full https address')
                  : null,
              decoration: InputDecoration(labelText: _t('Adresse WebDAV du dossier', 'WebDAV folder address'))),
          const SizedBox(height: 12),
          TextFormField(
              controller: _user,
              keyboardType: TextInputType.emailAddress,
              autocorrect: false,
              validator: required,
              decoration: InputDecoration(labelText: _t('Adresse e-mail', 'Email'))),
          const SizedBox(height: 12),
          TextFormField(
              controller: _password,
              obscureText: true,
              autocorrect: false,
              enableSuggestions: false,
              validator: required,
              decoration: InputDecoration(labelText: _t('Mot de passe d\'application', 'App password'))),
          const SizedBox(height: 16),
          FilledButton(
            onPressed: () {
              if (!_form.currentState!.validate()) return;
              ref.read(familySyncProvider.notifier).enable(
                  name: _name.text, folder: _folder.text, user: _user.text, password: _password.text);
              _password.clear();
            },
            child: Text(_t('Activer le partage', 'Start sharing')),
          ),
        ],
      ),
    );
  }

  Widget _status(FamilySyncState state) {
    final controller = ref.read(familySyncProvider.notifier);
    final last = state.lastSuccess;
    final postponed = state.result?.postponed ?? 0;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(_t('Partage actif : ${state.config!.name}', 'Sharing as ${state.config!.name}'),
            style: Theme.of(context).textTheme.titleMedium),
        const SizedBox(height: 4),
        if (state.running)
          Text(_t('Synchronisation en cours…', 'Syncing…'))
        else if (last != null)
          Text(_t('Dernière synchronisation à ${TimeOfDay.fromDateTime(last).format(context)}',
              'Last sync at ${TimeOfDay.fromDateTime(last).format(context)}')),
        if (postponed > 0)
          Text(_t('$postponed livre(s) en attente de leur couverture', '$postponed book(s) waiting for their cover')),
        if (state.error case final error?) ...[
          const SizedBox(height: 8),
          Text(_problem(error), style: TextStyle(color: Theme.of(context).colorScheme.error)),
          if (error.problem == SyncProblem.manyDeletions)
            TextButton(
                onPressed: () => controller.sync(acceptDeletions: true),
                child: Text(_t('Les supprimer aussi ici', 'Delete them here too'))),
        ],
        const SizedBox(height: 12),
        FilledButton.tonal(
            onPressed: state.running ? null : () => controller.sync(),
            child: Text(_t('Synchroniser maintenant', 'Sync now'))),
        TextButton(onPressed: controller.disable, child: Text(_t('Arrêter le partage', 'Stop sharing'))),
      ],
    );
  }
}
