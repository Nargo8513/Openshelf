import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../controllers/database_provider.dart';
import '../../services/database.dart';
import '../../services/kobo_import_service.dart';
import '../../utils/text_fold.dart';
import '../settings/sections/family_section.dart' show familyText;
import 'family_dialogs.dart';

/// Chooses which books of a Kobo e-reader join the library.
class KoboImportView extends ConsumerStatefulWidget {
  const KoboImportView({super.key});

  @override
  ConsumerState<KoboImportView> createState() => _KoboImportViewState();
}

class _KoboImportViewState extends ConsumerState<KoboImportView> {
  List<KoboCandidate>? _found;
  final _chosen = <KoboCandidate>{};
  final _private = <KoboCandidate>{};
  final _query = TextEditingController();
  bool _busy = false;
  String? _error;

  String _t(String fr, String en) => familyText(context, fr, en);

  @override
  void dispose() {
    _query.dispose();
    super.dispose();
  }

  Future<void> _pick() async {
    final picked = await FilePicker.pickFiles();
    final path = picked?.files.single.path;
    if (path == null || !mounted) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final service = KoboImportService(ref.read(databaseProvider));
      final found = await service.candidates(await KoboImportService.read(File(path)));
      if (!mounted) return;
      setState(() {
        _found = found;
        _private.clear();
        _chosen
          ..clear()
          // Free classics never opened would only fill the library.
          ..addAll(found.where((c) => !c.ignored && c.book.status != ReadingStatus.wantToRead));
      });
    } catch (e) {
      debugPrint('Reading the Kobo file failed: $e');
      if (mounted) {
        setState(() => _error = _t('Ce fichier n\'est pas celui d\'une liseuse Kobo. Choisis « KoboReader.sqlite ».',
            'This is not a Kobo file. Choose "KoboReader.sqlite".'));
      }
    } finally {
      if (path.contains('/cache/')) {
        // The picker leaves a copy, which also holds the account's keys.
        try {
          await File(path).delete();
        } catch (_) {}
      }
      if (mounted) setState(() => _busy = false);
    }
  }

  /// Refuses books for good, or takes one back.
  Future<void> _setIgnored(List<KoboCandidate> books, bool ignored) async {
    final service = KoboImportService(ref.read(databaseProvider));
    final offered = [for (final c in _found!) c.book];
    if (ignored) {
      await service.ignore(books);
    } else {
      await service.restore(books.single);
    }
    final found = await service.candidates(offered);
    if (!mounted) return;
    // New objects for the same books: the ticks are carried over.
    Set<KoboCandidate> same(Set<KoboCandidate> old) {
      final kept = {for (final c in old) c.book};
      return {for (final c in found) if (!c.ignored && kept.contains(c.book)) c};
    }

    final (chosen, private) = (same(_chosen), same(_private));
    setState(() {
      _found = found;
      _chosen
        ..clear()
        ..addAll(chosen);
      _private
        ..clear()
        ..addAll(private);
    });
  }

  Future<void> _import() async {
    final messenger = ScaffoldMessenger.of(context);
    final navigator = Navigator.of(context);
    final done = _t('${_chosen.length} livre(s) importé(s). Pour les couvertures : Réglages, « Compléter toutes les fiches ».',
        '${_chosen.length} book(s) imported. For the covers: Settings, "Complete all records".');
    final failed = _t('L\'import a échoué. Rien n\'a été ajouté.', 'The import failed. Nothing was added.');
    setState(() => _busy = true);
    try {
      await KoboImportService(ref.read(databaseProvider)).import(_chosen, private: _private);
      messenger.showSnackBar(SnackBar(content: Text(done), duration: const Duration(seconds: 8)));
      navigator.pop();
    } catch (e) {
      debugPrint('Kobo import failed: $e');
      messenger.showSnackBar(SnackBar(content: Text(failed)));
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final found = _found;
    return Scaffold(
      appBar: AppBar(title: Text(_t('Importer depuis Kobo', 'Import from Kobo'))),
      bottomNavigationBar: found == null || found.isEmpty
          ? null
          : SafeArea(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: FilledButton(
                  onPressed: _busy || _chosen.isEmpty ? null : _import,
                  child: Text(_t('Importer ${_chosen.length} livre(s)', 'Import ${_chosen.length} book(s)')),
                ),
              ),
            ),
      body: _busy
          ? const Center(child: CircularProgressIndicator())
          : found == null
              ? _intro()
              : _list(found),
    );
  }

  Widget _intro() => ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Text(_t(
              '1. Branche la liseuse à un ordinateur.\n'
                  '2. Affiche les fichiers cachés (Ctrl + H sur Ubuntu) et ouvre le dossier « .kobo ».\n'
                  '3. Copie « KoboReader.sqlite » sur ce téléphone, puis choisis-le ici.\n\n'
                  'Ce fichier contient aussi les clés de ton compte Kobo : ne le mets pas dans le dossier partagé '
                  'et supprime-le ensuite. L\'app ne lit que la liste des livres.',
              '1. Plug the e-reader into a computer.\n'
                  '2. Show hidden files and open the ".kobo" folder.\n'
                  '3. Copy "KoboReader.sqlite" to this phone, then choose it here.\n\n'
                  'This file also holds the keys of your Kobo account: keep it out of the shared folder and delete it '
                  'afterwards. The app only reads the list of books.')),
          if (_error case final error?)
            Padding(
                padding: const EdgeInsets.only(top: 16),
                child: Text(error, style: TextStyle(color: Theme.of(context).colorScheme.error))),
          const SizedBox(height: 24),
          FilledButton.icon(
              onPressed: _pick,
              icon: const Icon(Icons.file_open_outlined),
              label: Text(_t('Choisir le fichier', 'Choose the file'))),
        ],
      );

  Widget _list(List<KoboCandidate> found) {
    if (found.isEmpty) {
      return Center(child: Text(_t('Rien de nouveau sur la liseuse.', 'Nothing new on the e-reader.')));
    }
    final words = foldText(_query.text).split(' ').where((w) => w.isNotEmpty);
    final matching = [
      for (final c in found)
        if (foldText('${c.book.title} ${c.book.author}') case final text when words.every(text.contains)) c,
    ];
    final sections = [
      for (final (status, label) in [
        (ReadingStatus.read, _t('Lus', 'Read')),
        (ReadingStatus.reading, _t('En cours', 'Reading')),
        (ReadingStatus.wantToRead, _t('Jamais ouverts', 'Never opened')),
      ])
        (label, [for (final c in matching) if (!c.ignored && c.book.status == status) c]),
    ];
    final refused = [for (final c in matching) if (c.ignored) c];
    final unticked = [
      for (final c in matching)
        if (!c.ignored && c.action != KoboAction.update && !_chosen.contains(c)) c,
    ];
    // One flat list, so that only the visible rows are built.
    final rows = <Object>[
      for (final section in sections)
        if (section.$2.isNotEmpty) ...[section, ...section.$2],
      if (refused.isNotEmpty) ...[
        _t('Ignorés, plus proposés (${refused.length})', 'Ignored, no longer offered (${refused.length})'),
        ...refused,
      ],
    ];
    return ListView.builder(
      itemCount: rows.length + 1,
      itemBuilder: (context, index) {
        if (index == 0) {
          return Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(_t(
                    'La bibliothèque est commune : les livres cochés seront visibles par tous. Touche le cadenas pour en garder un sur ce téléphone.',
                    'The library is shared: everyone will see the ticked books. Tap the lock to keep one on this phone.')),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(_t('Garder tous ces livres pour moi', 'Keep all these books to myself')),
                  value: _chosen.isNotEmpty && _chosen.where(_canBePrivate).every(_private.contains),
                  onChanged: (v) => setState(() => v
                      ? _private.addAll(_chosen.where(_canBePrivate))
                      : _private.clear()),
                ),
                TextField(
                  controller: _query,
                  onChanged: (_) => setState(() {}),
                  decoration: InputDecoration(
                      prefixIcon: const Icon(Icons.search), hintText: _t('Chercher un livre', 'Search a book')),
                ),
                if (unticked.isNotEmpty)
                  TextButton.icon(
                    onPressed: () => _confirmIgnore(unticked),
                    icon: const Icon(Icons.visibility_off_outlined),
                    label: Text(_t('Ne plus jamais proposer les ${unticked.length} livres décochés',
                        'Never offer the ${unticked.length} unticked books again')),
                  ),
              ],
            ),
          );
        }
        return switch (rows[index - 1]) {
          (final String label, final List<KoboCandidate> books) => CheckboxListTile(
              tristate: true,
              title: Text('$label (${books.length})', style: Theme.of(context).textTheme.titleMedium),
              value: books.every(_chosen.contains)
                  ? true
                  : books.any(_chosen.contains)
                      ? null
                      : false,
              onChanged: (_) => setState(() =>
                  books.every(_chosen.contains) ? _chosen.removeAll(books) : _chosen.addAll(books)),
            ),
          final String title => Padding(
              padding: const EdgeInsets.fromLTRB(16, 24, 16, 8),
              child: Text(title, style: Theme.of(context).textTheme.titleMedium)),
          final KoboCandidate candidate => candidate.ignored
              ? ListTile(
                  title: Text(candidate.book.title),
                  subtitle: candidate.book.author.isEmpty ? null : Text(candidate.book.author),
                  trailing: TextButton(
                      onPressed: () => _setIgnored([candidate], false), child: Text(_t('Reprendre', 'Take back'))),
                )
              : _row(candidate),
          _ => const SizedBox.shrink(),
        };
      },
    );
  }

  Future<void> _confirmIgnore(List<KoboCandidate> books) async {
    final sure = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(_t('Ignorer ${books.length} livre(s) ?', 'Ignore ${books.length} book(s)?')),
        content: Text(_t(
            'Les prochains imports ne les proposeront plus, même si tu les lis un jour. Tu peux les reprendre en bas de cette liste.',
            'The next imports will not offer them, even if you read them one day. You can take them back at the bottom of this list.')),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: Text(_t('Annuler', 'Cancel'))),
          FilledButton(onPressed: () => Navigator.pop(context, true), child: Text(_t('Ignorer', 'Ignore'))),
        ],
      ),
    );
    if (sure == true && mounted) await _setIgnored(books, true);
  }

  static bool _canBePrivate(KoboCandidate c) => c.action == KoboAction.add;

  Widget _row(KoboCandidate candidate) {
    final book = candidate.book;
    final day = book.readAt;
    final private = _private.contains(candidate);
    return CheckboxListTile(
      controlAffinity: ListTileControlAffinity.leading,
      value: _chosen.contains(candidate),
      onChanged: (v) => setState(() => v == true ? _chosen.add(candidate) : _chosen.remove(candidate)),
      title: Text(book.title),
      subtitle: Text([
        if (book.author.isNotEmpty) book.author,
        if (day != null) _t('Lu le ${formatDay(context, day)}', 'Read on ${formatDay(context, day)}'),
        if (candidate.action == KoboAction.paper)
          _t('Vous l\'avez sur papier : la lecture y sera notée.', 'You have it on paper: the reading is recorded there.'),
        if (candidate.action == KoboAction.update) _t('Déjà importé, à mettre à jour.', 'Already imported, to be updated.'),
      ].join('\n')),
      secondary: !_canBePrivate(candidate)
          ? null
          : Row(mainAxisSize: MainAxisSize.min, children: [
              IconButton(
                icon: const Icon(Icons.visibility_off_outlined),
                tooltip: _t('Ne plus proposer', 'Do not offer again'),
                onPressed: () => _setIgnored([candidate], true),
              ),
              IconButton(
              icon: Icon(private ? Icons.lock : Icons.lock_open),
              tooltip: _t('Garder pour moi', 'Keep to myself'),
              onPressed: () => setState(() {
                if (private) {
                  _private.remove(candidate);
                } else {
                  _private.add(candidate);
                  _chosen.add(candidate);
                }
              }),
            ),
            ]),
    );
  }
}
