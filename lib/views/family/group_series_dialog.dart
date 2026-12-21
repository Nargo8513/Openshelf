import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../services/family_library.dart';
import '../../utils/series_guess.dart';
import '../settings/sections/family_section.dart' show familyText;

/// Name of a series and number of each book. Null when cancelled.
Future<({String name, Map<int, int> numbers})?> askSeriesOf(BuildContext context, List<FamilyItem> items) =>
    showDialog(context: context, builder: (_) => _GroupSeriesDialog(items));

class _GroupSeriesDialog extends StatefulWidget {
  final List<FamilyItem> items;
  const _GroupSeriesDialog(this.items);

  @override
  State<_GroupSeriesDialog> createState() => _GroupSeriesDialogState();
}

class _GroupSeriesDialogState extends State<_GroupSeriesDialog> {
  late final _name = TextEditingController(text: SeriesGuess.name(widget.items));
  late final Map<int, int> _guess = SeriesGuess.numbers(widget.items);
  late final List<FamilyItem> _sorted = [...widget.items]
    ..sort((a, b) => _guess[a.book.id]!.compareTo(_guess[b.book.id]!));
  late final Map<int, TextEditingController> _numbers = {
    for (final i in widget.items) i.book.id: TextEditingController(text: '${_guess[i.book.id]}'),
  };

  @override
  void dispose() {
    _name.dispose();
    for (final c in _numbers.values) {
      c.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final numbers = {
      for (final MapEntry(:key, :value) in _numbers.entries)
        if (int.tryParse(value.text) case final n? when n > 0) key: n,
    };
    final twice = numbers.values.toSet().length < numbers.length;
    return AlertDialog(
      title: Text(familyText(context, 'Regrouper en série', 'Group as a series')),
      content: SizedBox(
        width: double.maxFinite,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            TextField(
              controller: _name,
              textCapitalization: TextCapitalization.sentences,
              decoration: InputDecoration(labelText: familyText(context, 'Nom de la série', 'Name of the series')),
              onChanged: (_) => setState(() {}),
            ),
            const SizedBox(height: 12),
            Text(familyText(context, 'Vérifie les numéros proposés :', 'Check the numbers:')),
            Flexible(
              child: ListView(
                shrinkWrap: true,
                children: [
                  for (final item in _sorted)
                    Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: Row(
                        children: [
                          SizedBox(
                            width: 56,
                            child: TextField(
                              controller: _numbers[item.book.id],
                              keyboardType: TextInputType.number,
                              textAlign: TextAlign.center,
                              inputFormatters: [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(4)],
                              decoration: const InputDecoration(isDense: true, border: OutlineInputBorder()),
                              onChanged: (_) => setState(() {}),
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(child: Text(item.book.title, maxLines: 2, overflow: TextOverflow.ellipsis)),
                        ],
                      ),
                    ),
                ],
              ),
            ),
            if (twice)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(
                    familyText(context, 'Un numéro sert deux fois. C\'est normal seulement pour deux exemplaires.',
                        'A number is used twice. Only right for two copies.'),
                    style: TextStyle(color: Theme.of(context).colorScheme.error)),
              ),
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: Text(familyText(context, 'Annuler', 'Cancel'))),
        FilledButton(
            onPressed: _name.text.trim().isEmpty || numbers.length < _numbers.length
                ? null
                : () => Navigator.pop(context, (name: _name.text.trim(), numbers: numbers)),
            child: Text(familyText(context, 'Regrouper', 'Group'))),
      ],
    );
  }
}
