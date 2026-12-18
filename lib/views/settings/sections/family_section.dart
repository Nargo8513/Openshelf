import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../controllers/books_controller.dart';
import '../../../controllers/family_sync_controller.dart';
import '../../../controllers/library_grouping_controller.dart';
import '../../../services/webdav_client.dart';
import '../../family/bulk_actions.dart' show askHome;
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
  final _apiKey = TextEditingController();
  bool _supabase = false;
  bool _browsing = false;

  @override
  void dispose() {
    _name.dispose();
    _folder.dispose();
    _user.dispose();
    _password.dispose();
    _apiKey.dispose();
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
        const SizedBox(height: 12),
        Card(
          margin: EdgeInsets.zero,
          child: ListTile(
            leading: const Icon(Icons.home_outlined),
            title: Text(_t('Ce téléphone est : ${ref.watch(hereProvider).toLowerCase()}', 'This phone is: ${ref.watch(hereProvider)}')),
            subtitle: Text(_t('Les livres scannés y sont rangés. À changer quand tu es dans l\'autre maison.',
                'Scanned books are put there. Change it when you are in the other house.')),
            trailing: const Icon(Icons.chevron_right),
            onTap: () async {
              final here = ref.read(hereProvider);
              final chosen = await askHome(context,
                  known: [...?ref.read(bookMarksProvider).value?.homes.values, here], current: here);
              if (chosen != null && mounted) ref.read(hereProvider.notifier).set(chosen);
            },
          ),
        ),
      ],
    );
  }

  /// Lists the folders this account can really reach, one level at a time.
  Future<void> _browse() async {
    final messenger = ScaffoldMessenger.of(context);
    var folder = FamilySyncConfig.parseFolder(_folder.text);
    if (folder == null || _user.text.trim().isEmpty || _password.text.isEmpty) {
      messenger.showSnackBar(SnackBar(
          content: Text(_t('Remplis d\'abord l\'e-mail, le mot de passe et le numéro du kDrive.',
              'Fill in the email, password and kDrive number first.'))));
      return;
    }
    folder = folder.replace(pathSegments: const []);
    setState(() => _browsing = true);
    try {
      while (true) {
        final client = WebDavClient(folder!, user: _user.text.trim(), password: _password.text);
        final List<List<String>> children;
        try {
          children = await client.subfolders();
        } finally {
          client.close();
        }
        if (!mounted) return;
        final here = folder.pathSegments.where((s) => s.isNotEmpty).toList();
        final path = await showDialog<List<String>>(
          context: context,
          builder: (context) => SimpleDialog(
            title: Text(here.isEmpty ? 'kDrive' : here.last),
            children: [
              if (here.isNotEmpty)
                SimpleDialogOption(
                    onPressed: () => Navigator.pop(context, here),
                    child: Text(_t('Utiliser « ${here.last} »', 'Use "${here.last}"'),
                        style: const TextStyle(fontWeight: FontWeight.bold))),
              for (final child in children)
                SimpleDialogOption(
                    onPressed: () => Navigator.pop(context, child),
                    child: Row(children: [
                      const Icon(Icons.folder_outlined),
                      const SizedBox(width: 12),
                      Expanded(child: Text(child.last)),
                    ])),
              if (children.isEmpty && here.isEmpty)
                Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 24),
                    child: Text(_t('Ce compte ne voit aucun dossier.', 'This account sees no folder.'))),
            ],
          ),
        );
        if (path == null || !mounted) return;
        folder = folder.replace(pathSegments: path);
        if (identical(path, here)) {
          _folder.text = Uri.decodeFull(folder.toString());
          return;
        }
      }
    } on SyncException catch (e) {
      if (mounted) messenger.showSnackBar(SnackBar(content: Text(_problem(e))));
    } finally {
      if (mounted) setState(() => _browsing = false);
    }
  }

  Widget _setup() {
    String? required(String? v) => (v ?? '').trim().isEmpty ? _t('À remplir', 'Required') : null;
    return Form(
      key: _form,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(_t('Les livres sont mis en commun par un dossier partagé. Ton statut de lecture et ta note sont visibles par '
                  'l\'autre, mais tes commentaires et tes statistiques restent sur ce téléphone.',
              'Books are shared through a common folder. Your reading status and rating are visible to the other person; '
                  'your notes and statistics stay on this phone.')),
          const SizedBox(height: 16),
          TextFormField(
              controller: _name,
              validator: required,
              decoration: InputDecoration(
                  labelText: _t('Ton prénom', 'Your name'),
                  helperText: _t('Différent sur chaque téléphone', 'Different on each phone'))),
          const SizedBox(height: 12),
          SegmentedButton<bool>(
            segments: [
              const ButtonSegment(value: false, label: Text('kDrive / WebDAV')),
              const ButtonSegment(value: true, label: Text('Supabase')),
            ],
            selected: {_supabase},
            onSelectionChanged: (v) => setState(() => _supabase = v.first),
          ),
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
              decoration: InputDecoration(
                  labelText: _supabase ? _t('Mot de passe', 'Password') : _t('Mot de passe d\'application', 'App password'))),
          const SizedBox(height: 12),
          TextFormField(
              controller: _folder,
              keyboardType: TextInputType.url,
              autocorrect: false,
              validator: (v) => FamilySyncConfig.parseFolder(v ?? '') == null
                  ? _t('Adresse complète, en https', 'Full https address')
                  : null,
              decoration: InputDecoration(
                  labelText: _supabase
                      ? _t('Adresse du projet Supabase', 'Supabase project address')
                      : _t('Numéro du kDrive ou adresse du dossier', 'kDrive number or folder address'))),
          if (_supabase) ...[
            const SizedBox(height: 12),
            TextFormField(
                controller: _apiKey,
                autocorrect: false,
                validator: (v) {
                  final key = (v ?? '').trim();
                  if (key.isEmpty) return _t('À remplir', 'Required');
                  // The secret key would give full access to anyone holding the phone.
                  return key.startsWith('sb_secret_')
                      ? _t('C\'est la clé secrète : prends la clé « publishable »', 'This is the secret key: use the publishable one')
                      : null;
                },
                decoration: InputDecoration(labelText: _t('Clé publique (publishable)', 'Publishable key'))),
          ] else ...[
            const SizedBox(height: 8),
            OutlinedButton.icon(
              onPressed: _browsing ? null : _browse,
              icon: const Icon(Icons.folder_open_outlined),
              label: Text(_browsing ? _t('Recherche…', 'Looking…') : _t('Choisir le dossier', 'Choose the folder')),
            ),
          ],
          const SizedBox(height: 16),
          FilledButton(
            onPressed: () {
              if (!_form.currentState!.validate()) return;
              ref.read(familySyncProvider.notifier).enable(
                  name: _name.text, folder: _folder.text, user: _user.text, password: _password.text,
                  apiKey: _supabase ? _apiKey.text : null);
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
