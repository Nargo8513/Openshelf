import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';

import '../../services/family_library.dart';
import '../settings/sections/family_section.dart' show familyText;

String formatDay(BuildContext context, DateTime day) =>
    DateFormat.yMd(Localizations.localeOf(context).toString()).format(day);

/// One line saying where an item is, or null for an ordinary book at home.
String? placeLabel(BuildContext context, FamilyItem item) {
  final person = item.person ?? '?';
  return switch (item.place) {
    ItemPlace.owned => null,
    ItemPlace.gone => item.given
        ? item.person == null
            ? familyText(context, 'Offert', 'Given away')
            : familyText(context, 'Offert à $person', 'Given to $person')
        : item.person == null
            ? familyText(context, 'Vendu', 'Sold')
            : familyText(context, 'Vendu à $person', 'Sold to $person'),
    ItemPlace.wish => familyText(context, 'À acheter', 'To buy'),
    ItemPlace.lent => familyText(context, 'Prêté à $person', 'Lent to $person'),
    ItemPlace.borrowed => familyText(context, 'Emprunté : $person', 'Borrowed from $person'),
    ItemPlace.returned => familyText(context, 'Rendu : $person', 'Returned to $person'),
  };
}

/// Asks for a person and an optional return date. Null when cancelled.
Future<(String, DateTime?)?> askLoan(BuildContext context,
        {required String title,
        required String personLabel,
        required List<String> suggestions,
        String person = '',
        DateTime? due,
        String? action}) =>
    showDialog<(String, DateTime?)>(
        context: context, builder: (_) => _LoanDialog(title, personLabel, suggestions, person, due, action));

class _LoanDialog extends StatefulWidget {
  final String title;
  final String personLabel;
  final List<String> suggestions;
  final String person;
  final DateTime? due;
  final String? action;
  const _LoanDialog(this.title, this.personLabel, this.suggestions, this.person, this.due, this.action);

  @override
  State<_LoanDialog> createState() => _LoanDialogState();
}

class _LoanDialogState extends State<_LoanDialog> {
  late final _person = TextEditingController(text: widget.person);
  late DateTime? _due = widget.due;

  @override
  void dispose() {
    _person.dispose();
    super.dispose();
  }

  Future<void> _pickDue() async {
    final today = DateTime.now();
    final day = await showDatePicker(
      context: context,
      initialDate: _due ?? today.add(const Duration(days: FamilyLibrary.loanDays)),
      firstDate: DateTime(today.year - 1),
      lastDate: DateTime(today.year + 5),
    );
    if (day != null && mounted) setState(() => _due = day);
  }

  @override
  Widget build(BuildContext context) {
    final person = _person.text.trim();
    return AlertDialog(
      title: Text(widget.title),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            TextField(
              controller: _person,
              textCapitalization: TextCapitalization.words,
              decoration: InputDecoration(labelText: widget.personLabel),
              onChanged: (_) => setState(() {}),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              children: [
                for (final name in widget.suggestions.take(8))
                  ActionChip(label: Text(name), onPressed: () => setState(() => _person.text = name)),
              ],
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: TextButton.icon(
                    onPressed: _pickDue,
                    icon: const Icon(Icons.event_outlined),
                    label: Text(_due == null
                        ? familyText(context, 'Date de retour (facultatif)', 'Return date (optional)')
                        : familyText(context, 'Retour le ${formatDay(context, _due!)}',
                            'Due on ${formatDay(context, _due!)}')),
                  ),
                ),
                if (_due != null)
                  IconButton(
                    icon: const Icon(Icons.close),
                    tooltip: familyText(context, 'Sans date', 'No date'),
                    onPressed: () => setState(() => _due = null),
                  ),
              ],
            ),
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: Text(familyText(context, 'Annuler', 'Cancel'))),
        FilledButton(
          onPressed: person.isEmpty ? null : () => Navigator.pop(context, (person, _due)),
          child: Text(widget.action ?? familyText(context, 'Enregistrer', 'Save')),
        ),
      ],
    );
  }
}

/// Sold or given away, and to whom if known. Null when cancelled.
Future<({bool given, String? person})?> askParting(BuildContext context,
        {required int count, required List<String> suggestions, bool given = true}) =>
    showDialog(context: context, builder: (_) => _PartingDialog(count, suggestions, given));

class _PartingDialog extends StatefulWidget {
  final int count;
  final List<String> suggestions;
  final bool given;
  const _PartingDialog(this.count, this.suggestions, this.given);

  @override
  State<_PartingDialog> createState() => _PartingDialogState();
}

class _PartingDialogState extends State<_PartingDialog> {
  final _person = TextEditingController();
  late bool _given = widget.given;

  @override
  void dispose() {
    _person.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: Text(widget.count == 1
            ? familyText(context, 'On ne l\'a plus', 'We no longer have it')
            : familyText(context, 'On ne les a plus (${widget.count})', 'We no longer have them (${widget.count})')),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SegmentedButton<bool>(
                segments: [
                  ButtonSegment(value: true, label: Text(familyText(context, 'Offert', 'Given away'))),
                  ButtonSegment(value: false, label: Text(familyText(context, 'Vendu', 'Sold'))),
                ],
                selected: {_given},
                onSelectionChanged: (v) => setState(() => _given = v.first),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: _person,
                textCapitalization: TextCapitalization.words,
                decoration: InputDecoration(labelText: familyText(context, 'À qui ? (facultatif)', 'To whom? (optional)')),
              ),
              const SizedBox(height: 8),
              Wrap(spacing: 8, children: [
                for (final name in widget.suggestions.take(6))
                  ActionChip(label: Text(name), onPressed: () => setState(() => _person.text = name)),
              ]),
              const SizedBox(height: 8),
              Text(familyText(context, 'Les lectures et les notes restent. Une recherche le retrouve toujours.',
                  'Readings and ratings stay. A search still finds it.')),
            ],
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: Text(familyText(context, 'Annuler', 'Cancel'))),
          FilledButton(
              onPressed: () {
                final name = _person.text.trim();
                Navigator.pop(context, (given: _given, person: name.isEmpty ? null : name));
              },
              child: Text(familyText(context, 'Enregistrer', 'Save'))),
        ],
      );
}

/// Names already used for loans, the most recent first.
List<String> knownPeople(FamilyData? data, {bool library = false}) {
  final items = [...?data?.items.where((i) => i.person != null)]
    ..sort((a, b) => (b.since ?? DateTime(0)).compareTo(a.since ?? DateTime(0)));
  return {if (library) 'Bibliothèque', for (final i in items) i.person!}.toList();
}

/// Edits the number of volumes of a series.
/// [total], [finished] and [note] come from the catalogues, to be confirmed.
Future<(int?, bool)?> askSeries(BuildContext context, SeriesInfo series, {int? total, bool? finished, String? note}) =>
    showDialog<(int?, bool)>(
        context: context,
        builder: (_) => _SeriesDialog(series, total ?? series.total, finished ?? series.finished, note));

class _SeriesDialog extends StatefulWidget {
  final SeriesInfo series;
  final int? total;
  final bool finished;
  final String? note;
  const _SeriesDialog(this.series, this.total, this.finished, this.note);

  @override
  State<_SeriesDialog> createState() => _SeriesDialogState();
}

class _SeriesDialogState extends State<_SeriesDialog> {
  late final _total = TextEditingController(text: widget.total?.toString() ?? '');
  late bool _finished = widget.finished;

  @override
  void dispose() {
    _total.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: Text(widget.series.name),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (widget.note case final note?) Padding(padding: const EdgeInsets.only(bottom: 12), child: Text(note)),
            TextField(
              controller: _total,
              keyboardType: TextInputType.number,
              inputFormatters: [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(4)],
              decoration: InputDecoration(
                labelText: familyText(context, 'Nombre de tomes parus', 'Volumes published'),
                helperText: familyText(context, 'Vide si tu ne sais pas', 'Leave empty if unknown'),
              ),
            ),
            const SizedBox(height: 12),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(familyText(context, 'Série terminée', 'Series complete')),
              subtitle: Text(familyText(context, 'Plus aucun tome à venir', 'No more volumes to come')),
              value: _finished,
              onChanged: (v) => setState(() => _finished = v),
            ),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: Text(familyText(context, 'Annuler', 'Cancel'))),
          FilledButton(
            onPressed: () {
              final total = int.tryParse(_total.text);
              Navigator.pop(context, (total == null || total < 1 ? null : total, _finished));
            },
            child: Text(familyText(context, 'Enregistrer', 'Save')),
          ),
        ],
      );
}

enum VolumeSource { home, borrowed, wish }

class VolumesRequest {
  final String series;
  final String author;
  final int from;
  final int to;
  final bool read;
  final VolumeSource source;
  final String? person;

  /// Read with the others, when [read].
  final bool together;
  const VolumesRequest(this.series, this.author, this.from, this.to, this.read, this.source, this.person, this.together);
}

/// Adds several volumes of one series at once. [together] is null when
/// nothing is shared.
Future<VolumesRequest?> askVolumes(BuildContext context,
        {String series = '',
        String author = '',
        int from = 1,
        int? to,
        VolumeSource source = VolumeSource.borrowed,
        bool read = true,
        bool? together,
        String? note}) =>
    showDialog<VolumesRequest>(
        context: context, builder: (_) => _VolumesDialog(series, author, from, to, source, read, together, note));

class _VolumesDialog extends StatefulWidget {
  final String series;
  final String author;
  final int from;
  final int? to;
  final VolumeSource source;
  final bool read;
  final bool? together;
  final String? note;
  const _VolumesDialog(this.series, this.author, this.from, this.to, this.source, this.read, this.together, this.note);

  @override
  State<_VolumesDialog> createState() => _VolumesDialogState();
}

class _VolumesDialogState extends State<_VolumesDialog> {
  late final _series = TextEditingController(text: widget.series);
  late final _author = TextEditingController(text: widget.author);
  late final _from = TextEditingController(text: '${widget.from}');
  late final _to = TextEditingController(text: widget.to?.toString() ?? '');
  final _person = TextEditingController(text: 'Bibliothèque');
  late VolumeSource _source = widget.source;
  late bool _read = widget.read;
  late bool _together = widget.together ?? false;
  String? _error;

  @override
  void dispose() {
    for (final c in [_series, _author, _from, _to, _person]) {
      c.dispose();
    }
    super.dispose();
  }

  void _submit() {
    final from = int.tryParse(_from.text) ?? 0;
    final to = int.tryParse(_to.text) ?? 0;
    if (_series.text.trim().isEmpty || from < 1 || to < from || to - from >= 200) {
      setState(() => _error = familyText(context, 'Indique la série, puis le premier et le dernier tome (200 au maximum).',
          'Enter the series, then the first and last volumes (200 at most).'));
      return;
    }
    if (_source == VolumeSource.borrowed && _person.text.trim().isEmpty) {
      setState(() => _error = familyText(context, 'Indique d\'où venaient les livres.', 'Enter where the books came from.'));
      return;
    }
    Navigator.pop(
        context,
        VolumesRequest(_series.text.trim(), _author.text.trim(), from, to, _source != VolumeSource.wish && _read, _source,
            _source == VolumeSource.borrowed ? _person.text.trim() : null, _read && _together));
  }

  @override
  Widget build(BuildContext context) {
    final digits = [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(4)];
    return AlertDialog(
      title: Text(familyText(context, 'Ajouter des tomes', 'Add volumes')),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (widget.note case final note?) Text(note),
            TextField(
                controller: _series,
                textCapitalization: TextCapitalization.sentences,
                decoration: InputDecoration(labelText: familyText(context, 'Série', 'Series'))),
            TextField(
                controller: _author,
                textCapitalization: TextCapitalization.words,
                decoration: InputDecoration(labelText: familyText(context, 'Auteur (facultatif)', 'Author (optional)'))),
            Row(
              children: [
                Expanded(
                    child: TextField(
                        controller: _from,
                        keyboardType: TextInputType.number,
                        inputFormatters: digits,
                        decoration: InputDecoration(labelText: familyText(context, 'Du tome', 'From')))),
                const SizedBox(width: 16),
                Expanded(
                    child: TextField(
                        controller: _to,
                        keyboardType: TextInputType.number,
                        inputFormatters: digits,
                        decoration: InputDecoration(labelText: familyText(context, 'au tome', 'to')))),
              ],
            ),
            const SizedBox(height: 16),
            Wrap(
              spacing: 8,
              children: [
                for (final (source, label) in [
                  (VolumeSource.borrowed, familyText(context, 'Empruntés, rendus', 'Borrowed, returned')),
                  (VolumeSource.home, familyText(context, 'À la maison', 'At home')),
                  (VolumeSource.wish, familyText(context, 'À acheter', 'To buy')),
                ])
                  ChoiceChip(
                      label: Text(label), selected: _source == source, onSelected: (_) => setState(() => _source = source)),
              ],
            ),
            if (_source == VolumeSource.borrowed)
              TextField(
                  controller: _person,
                  decoration: InputDecoration(labelText: familyText(context, 'Prêtés par', 'Lent by'))),
            if (_source != VolumeSource.wish)
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(familyText(context, 'Je les ai lus', 'I have read them')),
                value: _read,
                onChanged: (v) => setState(() {
                  _read = v;
                  if (!v) _together = false;
                }),
              ),
            if (_source != VolumeSource.wish && widget.together != null)
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(familyText(context, 'On les a lus ensemble', 'We read them together')),
                value: _together,
                onChanged: (v) => setState(() {
                  _together = v;
                  if (v) _read = true;
                }),
              ),
            if (_error case final error?) Text(error, style: TextStyle(color: Theme.of(context).colorScheme.error)),
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: Text(familyText(context, 'Annuler', 'Cancel'))),
        FilledButton(onPressed: _submit, child: Text(familyText(context, 'Ajouter', 'Add'))),
      ],
    );
  }
}
