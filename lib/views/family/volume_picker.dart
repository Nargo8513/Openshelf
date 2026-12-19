import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../services/family_library.dart';
import '../settings/sections/family_section.dart' show familyText;
import 'family_dialogs.dart';

/// Copies of a series that can be lent, by volume: the one of [home] when
/// there are several.
List<(int, FamilyItem)> volumesOf(SeriesInfo series, String home) {
  int rank(FamilyItem i) {
    if (!i.canBeLent) return 2;
    return i.home != null && FamilyLibrary.sameLabel(i.home!, home) ? 0 : 1;
  }

  return [
    for (final MapEntry(key: number, value: copies) in series.volumes.entries)
      (number, (copies.toList()..sort((a, b) => rank(a).compareTo(rank(b)))).first),
  ]..sort((a, b) => a.$1.compareTo(b.$1));
}

/// Ticks volumes of a series without scanning them. Null when cancelled.
Future<List<FamilyItem>?> pickVolumes(BuildContext context, SeriesInfo series,
        {required String home, required Set<int> ticked}) =>
    Navigator.push<List<FamilyItem>>(
        context, MaterialPageRoute(builder: (_) => _VolumePicker(series.name, volumesOf(series, home), home, ticked)));

class _VolumePicker extends StatefulWidget {
  final String name;
  final List<(int, FamilyItem)> volumes;
  final String home;
  final Set<int> ticked;
  const _VolumePicker(this.name, this.volumes, this.home, this.ticked);

  @override
  State<_VolumePicker> createState() => _VolumePickerState();
}

class _VolumePickerState extends State<_VolumePicker> {
  late final _ticked = {...widget.ticked};
  final _from = TextEditingController();
  final _to = TextEditingController();

  @override
  void dispose() {
    _from.dispose();
    _to.dispose();
    super.dispose();
  }

  bool _here(FamilyItem i) => i.home != null && FamilyLibrary.sameLabel(i.home!, widget.home);

  void _tickRange() {
    final from = int.tryParse(_from.text), to = int.tryParse(_to.text);
    if (from == null || to == null) return;
    FocusScope.of(context).unfocus();
    setState(() {
      for (final (number, item) in widget.volumes) {
        // Those of the other house are only taken one by one.
        if (number >= from && number <= to && item.canBeLent && _here(item)) _ticked.add(item.book.id);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    String t(String fr, String en) => familyText(context, fr, en);
    final chosen = [for (final (_, item) in widget.volumes) if (_ticked.contains(item.book.id)) item];
    Widget field(TextEditingController controller, String label) => Expanded(
          child: TextField(
            controller: controller,
            keyboardType: TextInputType.number,
            inputFormatters: [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(4)],
            decoration: InputDecoration(labelText: label),
            onSubmitted: (_) => _tickRange(),
          ),
        );
    return Scaffold(
      appBar: AppBar(title: Text(widget.name)),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: FilledButton(
            onPressed: chosen.isEmpty ? null : () => Navigator.pop(context, chosen),
            child: Text(t('Choisir ${chosen.length} tome(s)', 'Choose ${chosen.length} volume(s)')),
          ),
        ),
      ),
      body: ListView.builder(
        itemCount: widget.volumes.length + 1,
        itemBuilder: (context, index) {
          if (index == 0) {
            return Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
              child: Row(children: [
                field(_from, t('Du tome', 'From')),
                const SizedBox(width: 16),
                field(_to, t('au tome', 'to')),
                const SizedBox(width: 16),
                FilledButton.tonal(onPressed: _tickRange, child: Text(t('Cocher', 'Tick'))),
              ]),
            );
          }
          final (number, item) = widget.volumes[index - 1];
          final note = item.canBeLent
              ? (_here(item) ? null : item.home)
              : placeLabel(context, item) ?? t('En numérique', 'As an e-book');
          return CheckboxListTile(
            controlAffinity: ListTileControlAffinity.leading,
            value: _ticked.contains(item.book.id),
            onChanged: !item.canBeLent
                ? null
                : (v) => setState(() => v == true ? _ticked.add(item.book.id) : _ticked.remove(item.book.id)),
            title: Text(t('Tome $number', 'Volume $number')),
            subtitle: note == null ? null : Text(note),
          );
        },
      ),
    );
  }
}
