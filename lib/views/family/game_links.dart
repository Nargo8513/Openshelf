import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../controllers/family_library_controller.dart';
import '../../services/family_library.dart';
import '../../utils/text_fold.dart';
import '../settings/sections/family_section.dart' show familyText;
import 'family_actions.dart' show RecordAction;

/// The collection and the base game of a board game, as short texts.
List<String> gameLinkFacts(BuildContext context, FamilyData? data, FamilyItem item) {
  final extensions = data?.extensionsOf(item) ?? const <FamilyItem>[];
  return [
    if (item.extensionOf case final base?) familyText(context, 'extension de $base', 'expansion of $base'),
    if (item.gameCollection case final name?) familyText(context, 'collection $name', '$name collection'),
    if (extensions.isNotEmpty)
      familyText(context, 'avec ${[for (final e in extensions) e.book.title].join(', ')}',
          'with ${[for (final e in extensions) e.book.title].join(', ')}'),
  ];
}

/// Asks which game an expansion completes, those named like [title] first.
/// A null base means that it is a game of its own. Null when cancelled.
Future<({String? base})?> askBaseGame(BuildContext context, FamilyLibrary library,
    {String title = '', String? current, int? except}) async {
  final name = foldText(title);
  int rank(FamilyItem g) => name.startsWith(foldText(g.book.title)) ? 0 : 1;
  final bases = [
    for (final i in (await library.load()).items)
      if (i.isGame && i.book.id != except && i.extensionOf == null) i,
  ]..sort((a, b) {
      final byName = rank(a).compareTo(rank(b));
      return byName != 0 ? byName : foldText(a.book.title).compareTo(foldText(b.book.title));
    });
  if (!context.mounted) return null;
  return showDialog<({String? base})>(context: context, builder: (_) => _BaseDialog(bases, current: current));
}

List<RecordAction> gameLinkActions(BuildContext context, WidgetRef ref, FamilyItem item) {
  final library = ref.read(familyLibraryProvider);
  String t(String fr, String en) => familyText(context, fr, en);
  Future<List<FamilyItem>> games() async => [
        for (final i in (await library.load()).items)
          if (i.isGame && i.book.id != item.book.id) i,
      ]..sort((a, b) => foldText(a.book.title).compareTo(foldText(b.book.title)));
  return [
    (
      icon: Icons.extension_outlined,
      label: item.extensionOf == null ? t('C\'est une extension de…', 'It is an expansion of…') : t('Changer le jeu de base', 'Change the base game'),
      run: () async {
        final chosen = await askBaseGame(context, library,
            title: item.book.title, current: item.extensionOf, except: item.book.id);
        if (chosen != null) await library.setExtensionOf(item.book.id, chosen.base);
      },
    ),
    (
      icon: Icons.collections_bookmark_outlined,
      label: t('Collection de jeux', 'Collection of games'),
      run: () async {
        final others = await games();
        if (!context.mounted) return;
        final chosen = await showDialog<({String name, Set<int> ids, Set<int> out})>(
            context: context, builder: (_) => _CollectionDialog(item, others));
        if (chosen == null) return;
        if (chosen.out.isNotEmpty) await library.setSeriesOf(null, {for (final id in chosen.out) id: null});
        if (chosen.ids.isNotEmpty) await library.setSeriesOf(chosen.name, {for (final id in chosen.ids) id: null});
      },
    ),
  ];
}

class _BaseDialog extends StatefulWidget {
  final List<FamilyItem> games;
  final String? current;
  const _BaseDialog(this.games, {this.current});

  @override
  State<_BaseDialog> createState() => _BaseDialogState();
}

class _BaseDialogState extends State<_BaseDialog> {
  String _query = '';

  @override
  Widget build(BuildContext context) {
    final words = foldText(_query).split(' ').where((w) => w.isNotEmpty);
    final shown = [for (final g in widget.games) if (words.every(foldText(g.book.title).contains)) g];
    return AlertDialog(
      title: Text(familyText(context, 'Extension de quel jeu ?', 'Expansion of which game?')),
      content: SizedBox(
        width: double.maxFinite,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              decoration: InputDecoration(
                  prefixIcon: const Icon(Icons.search), hintText: familyText(context, 'Chercher un jeu', 'Search a game')),
              onChanged: (v) => setState(() => _query = v),
            ),
            Flexible(
              child: ListView(
                shrinkWrap: true,
                children: [
                  for (final g in shown)
                    ListTile(
                      title: Text(g.book.title),
                      trailing: widget.current != null && foldText(widget.current!) == foldText(g.book.title)
                          ? const Icon(Icons.check)
                          : null,
                      onTap: () => Navigator.pop(context, (base: g.book.title)),
                    ),
                  if (shown.isEmpty)
                    Padding(
                      padding: const EdgeInsets.all(16),
                      child: Text(familyText(context, 'Ajoute d\'abord le jeu de base.', 'Add the base game first.')),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
      actions: [
        if (widget.current != null)
          TextButton(
              onPressed: () => Navigator.pop(context, (base: null)),
              child: Text(familyText(context, 'Ce n\'est pas une extension', 'Not an expansion'))),
        TextButton(onPressed: () => Navigator.pop(context), child: Text(familyText(context, 'Annuler', 'Cancel'))),
      ],
    );
  }
}

/// What comes before ":" or "!" in a title: "Unlock! Mystery" gives "Unlock!".
String collectionGuess(String title) {
  final bang = title.indexOf('!');
  if (bang > 0 && bang < title.length - 1) return title.substring(0, bang + 1).trim();
  final cut = RegExp(r'\s*(?::| [-–] )').firstMatch(title);
  return (cut == null || cut.start == 0 ? title : title.substring(0, cut.start)).trim();
}

class _CollectionDialog extends StatefulWidget {
  final FamilyItem item;
  final List<FamilyItem> others;
  const _CollectionDialog(this.item, this.others);

  @override
  State<_CollectionDialog> createState() => _CollectionDialogState();
}

class _CollectionDialogState extends State<_CollectionDialog> {
  late final _name = TextEditingController(text: widget.item.gameCollection ?? collectionGuess(widget.item.book.title));
  late Set<int> _ticked = _matching();

  /// Those already in it, and those whose title starts with its name.
  Set<int> _matching() {
    final name = foldText(_name.text);
    return {
      widget.item.book.id,
      for (final g in widget.others)
        if (name.isNotEmpty &&
            (foldText(g.gameCollection ?? '') == name ||
                (g.gameCollection == null && g.extensionOf == null && foldText('${g.book.title} ').startsWith(name))))
          g.book.id,
    };
  }

  bool _inside(FamilyItem g) => g.gameCollection != null && foldText(g.gameCollection!) == foldText(_name.text);

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final games = [widget.item, ...widget.others]
      ..sort((a, b) {
        final byTick = (_ticked.contains(a.book.id) ? 0 : 1).compareTo(_ticked.contains(b.book.id) ? 0 : 1);
        return byTick != 0 ? byTick : foldText(a.book.title).compareTo(foldText(b.book.title));
      });
    final name = _name.text.trim();
    return AlertDialog(
      title: Text(familyText(context, 'Collection de jeux', 'Collection of games')),
      content: SizedBox(
        width: double.maxFinite,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: _name,
              decoration: InputDecoration(labelText: familyText(context, 'Nom, par exemple Unlock!', 'Name, e.g. Unlock!')),
              onChanged: (_) => setState(() => _ticked = _matching()),
            ),
            const SizedBox(height: 8),
            Flexible(
              child: ListView(
                shrinkWrap: true,
                children: [
                  for (final g in games)
                    CheckboxListTile(
                      key: ValueKey(g.book.id),
                      dense: true,
                      controlAffinity: ListTileControlAffinity.leading,
                      contentPadding: EdgeInsets.zero,
                      title: Text(g.book.title),
                      value: _ticked.contains(g.book.id),
                      onChanged: (on) => setState(() =>
                          _ticked = {..._ticked.where((id) => id != g.book.id), if (on ?? false) g.book.id}),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: Text(familyText(context, 'Annuler', 'Cancel'))),
        FilledButton(
          onPressed: name.isEmpty
              ? null
              : () => Navigator.pop(context, (
                    name: name,
                    ids: _ticked,
                    out: {
                      for (final g in games)
                        if (!_ticked.contains(g.book.id) && (_inside(g) || g.book.id == widget.item.book.id && g.gameCollection != null))
                          g.book.id,
                    },
                  )),
          child: Text(familyText(context, 'Enregistrer', 'Save')),
        ),
      ],
    );
  }
}
