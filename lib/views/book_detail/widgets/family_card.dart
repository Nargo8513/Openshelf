import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../controllers/books_controller.dart';
import '../../../controllers/ownership_controller.dart';
import '../../../services/database.dart';
import '../../../services/family_library.dart';
import '../../family/complete_records.dart';
import '../../family/family_actions.dart';
import '../../family/family_add_flow.dart';
import '../../family/family_dialogs.dart';
import '../../../services/record_refresh_service.dart';
import '../../settings/sections/family_section.dart' show familyText;
import 'family_readers.dart';

/// Loan and wish-list state of a book, with the matching actions.
class FamilyCard extends ConsumerWidget {
  final Book book;
  final bool game;
  const FamilyCard({super.key, required this.book, this.game = false});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tags = ref.watch(bookTagsProvider(book.id)).value;
    final log = ref.watch(ownershipLogProvider(book.id)).value;
    if (tags == null || log == null) return const SizedBox.shrink();
    final item = FamilyLibrary.describe(book, tags.map((t) => t.name), log);
    final label = placeLabel(context, item);
    final late = item.isLate(DateTime.now());
    final due = item.due;
    return Padding(
      padding: const EdgeInsets.only(bottom: 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          FamilyReaders(book: book, game: game),
          if (label != null) Text(label, style: Theme.of(context).textTheme.titleMedium),
          if (due != null)
            Text(
              late
                  ? familyText(context, 'En retard depuis le ${formatDay(context, due)}', 'Overdue since ${formatDay(context, due)}')
                  : familyText(context, 'Retour le ${formatDay(context, due)}', 'Due on ${formatDay(context, due)}'),
              style: late ? TextStyle(color: Theme.of(context).colorScheme.error, fontWeight: FontWeight.bold) : null,
            ),
          if (label != null) const SizedBox(height: 8),
          QuickReadButton(book: book, game: game),
          FamilyActions(item: item),
          if (!game && RecordRefreshService.isBookCode(book.isbn)) RefreshRecordButton(book: book),
          // Without ISBN, the volume number is enough to find the book.
          if (!game && !RecordRefreshService.isBookCode(book.isbn) && book.collectionName != null && book.collectionNumber != null)
            OutlinedButton.icon(
              onPressed: () => completeSeries(Navigator.of(context, rootNavigator: true), book.collectionName!),
              icon: const Icon(Icons.sync),
              label: Text(familyText(context, 'Compléter la série', 'Complete the series')),
            ),
        ],
      ),
    );
  }
}
