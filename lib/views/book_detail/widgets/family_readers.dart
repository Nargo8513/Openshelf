import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../controllers/family_library_controller.dart';
import '../../../controllers/family_sync_controller.dart';
import '../../../services/database.dart';
import '../../settings/sections/family_section.dart' show familyText;

/// Who has read (or played) it. Nobody is listed as "not yet".
class FamilyReaders extends ConsumerWidget {
  final Book book;
  final bool game;
  const FamilyReaders({super.key, required this.book, this.game = false});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final me = ref.watch(familySyncProvider.select((s) => s.config?.name)) ?? familyText(context, 'moi', 'me');
    final others = ref.watch(familyOpinionsProvider(book.id)).value ?? const [];
    String entry(String name, double? rating) => (rating ?? 0) > 0
        ? '$name (${rating == rating!.roundToDouble() ? rating.round() : rating} ★)'
        : name;
    final readers = [
      if (book.status == ReadingStatus.read) entry(me, book.rating),
      for (final o in others)
        if (o.status == ReadingStatus.read) entry(o.name, o.rating),
    ];
    if (readers.isEmpty) return const SizedBox.shrink();
    final label = game ? familyText(context, 'Joué par', 'Played by') : familyText(context, 'Lu par', 'Read by');
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Text('$label : ${readers.join(', ')}', style: Theme.of(context).textTheme.titleMedium),
    );
  }
}

/// One tap to mark the book as read today, for the owner of this phone.
class QuickReadButton extends ConsumerWidget {
  final Book book;
  final bool game;
  const QuickReadButton({super.key, required this.book, this.game = false});

  Future<void> _toggle(BuildContext context, WidgetRef ref, bool read) async {
    final messenger = ScaffoldMessenger.of(context);
    final library = ref.read(familyLibraryProvider);
    final failed = familyText(context, 'La modification a échoué.', 'The change failed.');
    final finished = book.finishedAt;
    final now = DateTime.now();
    final today = finished != null && DateUtils.isSameDay(finished, now);
    // Taking back an old reading would erase its date: ask first.
    if (!read && !today) {
      final sure = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text(game
              ? familyText(context, 'Retirer « Joué » ?', 'Remove "Played"?')
              : familyText(context, 'Retirer « Lu » ?', 'Remove "Read"?')),
          content: Text(familyText(context, 'La date enregistrée sera effacée.', 'The recorded date will be erased.')),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(context, false), child: Text(familyText(context, 'Annuler', 'Cancel'))),
            FilledButton(
                onPressed: () => Navigator.pop(context, true), child: Text(familyText(context, 'Retirer', 'Remove'))),
          ],
        ),
      );
      if (sure != true) return;
    }
    try {
      await library.setRead(book.id, read);
    } catch (e) {
      debugPrint('Marking as read failed: $e');
      messenger.showSnackBar(SnackBar(content: Text(failed)));
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final read = book.status == ReadingStatus.read;
    final done = game ? familyText(context, 'Joué', 'Played') : familyText(context, 'Lu', 'Read');
    final todo = game ? familyText(context, 'J\'y ai joué', 'I played it') : familyText(context, 'Je l\'ai lu', 'I read it');
    return read
        ? FilledButton.icon(
            onPressed: () => _toggle(context, ref, false), icon: const Icon(Icons.check), label: Text(done))
        : OutlinedButton.icon(
            onPressed: () => _toggle(context, ref, true), icon: const Icon(Icons.check), label: Text(todo));
  }
}
