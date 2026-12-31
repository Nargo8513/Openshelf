import 'package:flutter/material.dart';

import '../../services/family_library.dart';
import '../../utils/text_fold.dart';
import '../settings/sections/family_section.dart' show familyText;

String universeAction(BuildContext context, String? current) => current == null
    ? familyText(context, 'Ranger dans un univers', 'Put in a universe')
    : familyText(context, 'Changer d\'univers ($current)', 'Change universe ($current)');

/// Asks for a universe and puts these books there, each volume with its whole
/// series. [whole] when they are all there is in one. False when cancelled.
Future<bool> chooseUniverse(BuildContext context, FamilyLibrary library, Set<int> bookIds, {bool whole = false}) async {
  // The menu or the bar that starts this may be gone by the end.
  final navigator = Navigator.of(context, rootNavigator: true);
  final data = await library.load();
  if (!navigator.mounted) return false;
  final items = [for (final i in data.items) if (bookIds.contains(i.book.id) && !i.isGame) i];
  if (items.isEmpty) return false;
  final series = {for (final i in items) ?data.seriesOf(i.book)?.name};
  final others = {for (final i in items) if (data.seriesOf(i.book) == null) i.book.title};
  final now = {for (final i in items) data.universes[i.book.id]};
  final current = now.length == 1 ? now.single : null;
  // A spin-off usually adds something to the name of the main series.
  final names = [...(series.isEmpty ? others : series)]..sort((a, b) => a.length.compareTo(b.length));
  final several = series.length + others.length > 1;

  final chosen = await showDialog<({String? name})>(
    context: navigator.context,
    builder: (_) => _UniverseDialog(
        start: current ?? now.nonNulls.firstOrNull ?? (several ? names.first : ''),
        known: data.universeNames,
        series: series,
        removable: now.any((n) => n != null),
        whole: whole),
  );
  if (chosen == null || !navigator.mounted) return false;

  String t(String fr, String en) => familyText(navigator.context, fr, en);
  final messenger = ScaffoldMessenger.of(navigator.context);
  final cancel = t('Annuler', 'Undo');
  final Future<void> Function() undo;
  final int size;
  try {
    undo = await library.setUniverse(chosen.name, [for (final i in items) i.book.id]);
    size = chosen.name == null ? 0 : (await library.load()).universeSize(chosen.name!);
  } catch (e) {
    debugPrint('Universe not saved: $e');
    if (navigator.mounted) {
      messenger.showSnackBar(SnackBar(
          content: Text(t('La modification a échoué. Rien n\'a changé.', 'The change failed. Nothing was modified.'))));
    }
    return false;
  }
  if (!navigator.mounted) return true;
  final message = switch (chosen.name) {
    null => t('Retiré de l\'univers', 'Taken out of the universe'),
    final name when size < 2 => t('Rangé dans $name. La carte commune apparaît dès qu\'il y a une deuxième série ou un autre livre.',
        'Put in $name. The common card appears with a second series or another book.'),
    final name => t('Rangé dans $name', 'Put in $name'),
  };
  messenger.hideCurrentSnackBar();
  messenger.showSnackBar(SnackBar(
    content: Text(message),
    duration: const Duration(seconds: 8),
    persist: false,
    action: SnackBarAction(label: cancel, onPressed: () => undo()),
  ));
  return true;
}

class _UniverseDialog extends StatefulWidget {
  final String start;
  final List<String> known;
  final Set<String> series;
  final bool removable;
  final bool whole;
  const _UniverseDialog(
      {required this.start, required this.known, required this.series, required this.removable, required this.whole});

  @override
  State<_UniverseDialog> createState() => _UniverseDialogState();
}

class _UniverseDialogState extends State<_UniverseDialog> {
  late final _name = TextEditingController(text: widget.start);

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    String t(String fr, String en) => familyText(context, fr, en);
    final typed = _name.text.trim();
    return AlertDialog(
      title: Text(widget.whole ? t('Modifier l\'univers', 'Change the universe') : t('Quel univers ?', 'Which universe?')),
      content: SizedBox(
        width: double.maxFinite,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              TextField(
                controller: _name,
                textCapitalization: TextCapitalization.sentences,
                decoration: InputDecoration(labelText: t('Nom de l\'univers', 'Name of the universe')),
                onChanged: (_) => setState(() {}),
              ),
              if (widget.known.isNotEmpty) ...[
                const SizedBox(height: 12),
                Wrap(
                  spacing: 8,
                  children: [
                    for (final name in widget.known)
                      ChoiceChip(
                        label: Text(name),
                        selected: foldText(name) == foldText(typed),
                        onSelected: (_) => setState(() => _name.text = name),
                      ),
                  ],
                ),
              ],
              const SizedBox(height: 12),
              Text(
                  switch (widget.series.length) {
                    0 => t('Un univers réunit des séries et des livres sur une seule carte.',
                        'A universe gathers series and books on a single card.'),
                    1 => t('Toute la série ${widget.series.single} est concernée, avec ses prochains tomes.',
                        'The whole series ${widget.series.single} is concerned, with its next volumes.'),
                    final n => t('$n séries entières sont concernées, avec leurs prochains tomes.',
                        '$n whole series are concerned, with their next volumes.'),
                  },
                  style: Theme.of(context).textTheme.bodySmall),
            ],
          ),
        ),
      ),
      actions: [
        if (widget.removable)
          TextButton(
              onPressed: () => Navigator.pop(context, (name: null)),
              child: Text(widget.whole ? t('Défaire', 'Undo it') : t('Retirer', 'Take out'))),
        TextButton(onPressed: () => Navigator.pop(context), child: Text(t('Annuler', 'Cancel'))),
        FilledButton(
            onPressed: typed.isEmpty ? null : () => Navigator.pop(context, (name: typed)),
            child: Text(widget.whole ? t('Enregistrer', 'Save') : t('Ranger', 'Put there'))),
      ],
    );
  }
}
