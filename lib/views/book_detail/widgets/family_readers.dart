import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../controllers/family_library_controller.dart';
import '../../../controllers/family_sync_controller.dart';
import '../../../services/database.dart';
import '../../family/pile_view.dart';
import '../../settings/sections/family_section.dart' show familyText;

/// Who has read (or played) it. Nobody is listed as "not yet".
class FamilyReaders extends ConsumerWidget {
  final Book book;
  final bool game;
  final bool together;
  const FamilyReaders({super.key, required this.book, this.game = false, this.together = false});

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
    // Only true while the other one has not taken it back.
    final both = together && readers.length > 1;
    final label = game
        ? both
            ? familyText(context, 'Joué ensemble par', 'Played together by')
            : familyText(context, 'Joué par', 'Played by')
        : both
            ? familyText(context, 'Lu ensemble par', 'Read together by')
            : familyText(context, 'Lu par', 'Read by');
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Text('$label : ${readers.join(', ')}', style: Theme.of(context).textTheme.titleMedium),
    );
  }
}

Future<void> readTogether(BuildContext context, WidgetRef ref, Book book) async {
  final messenger = ScaffoldMessenger.of(context);
  final failed = familyText(context, 'La modification a échoué.', 'The change failed.');
  try {
    await ref.read(familyLibraryProvider).setReadTogether(book.id);
  } catch (e) {
    debugPrint('Marking as read together failed: $e');
    messenger.showSnackBar(SnackBar(content: Text(failed)));
  }
}

/// Marks the book as read today for the owner of this phone, or takes it back.
Future<void> toggleRead(BuildContext context, WidgetRef ref, Book book, {required bool read, bool game = false}) async {
  final messenger = ScaffoldMessenger.of(context);
  final library = ref.read(familyLibraryProvider);
  final container = ProviderScope.containerOf(context, listen: false);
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
    if (read && !game) await offerAdvice(messenger, container, book.id);
  } catch (e) {
    debugPrint('Marking as read failed: $e');
    messenger.showSnackBar(SnackBar(content: Text(failed)));
  }
}
