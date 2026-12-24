import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../controllers/family_library_controller.dart';
import '../../services/database.dart';
import '../settings/sections/family_section.dart' show familyText;
import 'family_dialogs.dart';

typedef Surprise = ({DateTime at, bool teaser});

/// "25.12.2026 à 10:00".
String formatMoment(BuildContext context, DateTime at) => familyText(
    context,
    '${formatDay(context, at)} à ${TimeOfDay.fromDateTime(at).format(context)}',
    '${formatDay(context, at)} at ${TimeOfDay.fromDateTime(at).format(context)}');

/// When the others may open it. Null when nothing is changed.
Future<Surprise?> askSurprise(BuildContext context, {Surprise? current, bool shared = false}) =>
    showDialog<Surprise>(context: context, builder: (_) => _SurpriseDialog(current: current, shared: shared));

/// Wraps a record, or changes the date of its parcel.
Future<void> wrapSurprise(BuildContext context, WidgetRef ref, Book book, Surprise? current) async {
  final messenger = ScaffoldMessenger.of(context);
  final library = ref.read(familyLibraryProvider);
  final shared = await library.isShared(book.id);
  if (!context.mounted) return;
  final chosen = await askSurprise(context, current: current, shared: shared);
  if (chosen == null || !context.mounted) return;
  final done = familyText(context, 'Surprise prévue le ${formatMoment(context, chosen.at)}',
      'Surprise set for ${formatMoment(context, chosen.at)}');
  await library.setSurprise(book.id, chosen.at, teaser: chosen.teaser);
  if (messenger.mounted) messenger.showSnackBar(SnackBar(content: Text(done)));
}

class _SurpriseDialog extends StatefulWidget {
  final Surprise? current;
  final bool shared;
  const _SurpriseDialog({this.current, required this.shared});

  @override
  State<_SurpriseDialog> createState() => _SurpriseDialogState();
}

class _SurpriseDialogState extends State<_SurpriseDialog> {
  late DateTime _at = widget.current?.at ?? _tomorrow();
  late bool _teaser = widget.current?.teaser ?? true;

  static DateTime _tomorrow() {
    final now = DateTime.now();
    return DateTime(now.year, now.month, now.day + 1, 10);
  }

  Future<void> _pickDay() async {
    final today = DateTime.now();
    final day = await showDatePicker(
        context: context,
        initialDate: _at.isBefore(today) ? today : _at,
        firstDate: today,
        lastDate: DateTime(today.year + 2, today.month, today.day));
    if (day != null && mounted) setState(() => _at = DateTime(day.year, day.month, day.day, _at.hour, _at.minute));
  }

  Future<void> _pickTime() async {
    final time = await showTimePicker(context: context, initialTime: TimeOfDay.fromDateTime(_at));
    if (time != null && mounted) setState(() => _at = DateTime(_at.year, _at.month, _at.day, time.hour, time.minute));
  }

  @override
  Widget build(BuildContext context) {
    String t(String fr, String en) => familyText(context, fr, en);
    final past = !_at.isAfter(DateTime.now());
    final colors = Theme.of(context).colorScheme;
    return AlertDialog(
      title: Text(t('Cadeau surprise', 'Surprise present')),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(t('La fiche reste secrète. Le moment venu, un paquet à ouvrir attend sur l\'autre téléphone.',
                'The record stays secret. When the time comes, a parcel to open waits on the other phone.')),
            if (widget.shared)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(
                    t('L\'autre téléphone a peut-être déjà cette fiche. Elle y sera retirée, mais reste 30 jours dans sa corbeille.',
                        'The other phone may already have this record. It will be removed there, but stays 30 days in its trash.'),
                    style: TextStyle(color: colors.error)),
              ),
            const SizedBox(height: 12),
            Wrap(spacing: 8, runSpacing: 8, children: [
              OutlinedButton.icon(
                  onPressed: _pickDay, icon: const Icon(Icons.event_outlined), label: Text(formatDay(context, _at))),
              OutlinedButton.icon(
                  onPressed: _pickTime,
                  icon: const Icon(Icons.schedule),
                  label: Text(TimeOfDay.fromDateTime(_at).format(context))),
            ]),
            if (past)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(t('Choisis un moment à venir.', 'Pick a time to come.'), style: TextStyle(color: colors.error)),
              ),
            const SizedBox(height: 8),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              value: _teaser,
              onChanged: (value) => setState(() => _teaser = value),
              title: Text(t('Montrer le paquet avant', 'Show the parcel before')),
              subtitle: Text(t('Fermé, avec un compte à rebours', 'Closed, with a countdown')),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: Text(t('Annuler', 'Cancel'))),
        FilledButton(
            onPressed: past ? null : () => Navigator.pop<Surprise>(context, (at: _at, teaser: _teaser)),
            child: Text(t('Emballer', 'Wrap it'))),
      ],
    );
  }
}
