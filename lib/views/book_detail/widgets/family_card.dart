import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../controllers/books_controller.dart';
import '../../../controllers/database_provider.dart';
import '../../../controllers/family_library_controller.dart';
import '../../../controllers/library_grouping_controller.dart';
import '../../../controllers/ownership_controller.dart';
import '../../../services/database.dart';
import '../../../services/family_library.dart';
import '../../family/bulk_actions.dart';
import '../../family/class_chooser.dart';
import '../../family/complete_records.dart';
import '../../family/family_actions.dart';
import '../../family/family_add_flow.dart';
import '../../family/family_dialogs.dart';
import '../../family/pile_view.dart';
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
    final together = ref.watch(readTogetherProvider).value?.contains(book.id) ?? false;
    final item = FamilyLibrary.describe(book, tags.map((t) => t.name), log);
    final data = ref.watch(familyDataProvider).value;
    final stored = data?.items.where((i) => i.book.id == book.id).firstOrNull;
    final label = placeLabel(context, item);
    final late = item.isLate(DateTime.now());
    final due = item.due;
    return Padding(
      padding: const EdgeInsets.only(bottom: 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          FamilyReaders(book: book, game: game, together: together),
          if (label != null) Text(label, style: Theme.of(context).textTheme.titleMedium),
          if (due != null)
            Text(
              late
                  ? familyText(context, 'En retard depuis le ${formatDay(context, due)}', 'Overdue since ${formatDay(context, due)}')
                  : familyText(context, 'Retour le ${formatDay(context, due)}', 'Due on ${formatDay(context, due)}'),
              style: late ? TextStyle(color: Theme.of(context).colorScheme.error, fontWeight: FontWeight.bold) : null,
            ),
          if (label != null) const SizedBox(height: 8),
          QuickReadButton(
              book: book,
              game: game,
              hideTogether: item.isPrivate || (together && book.status == ReadingStatus.read)),
          FamilyActions(item: item),
          Wrap(
            spacing: 8,
            children: [
              if (!game)
                ActionChip(
                  avatar: const Icon(Icons.category_outlined, size: 18),
                  label: Text(item.classes.isEmpty
                      ? familyText(context, 'Type et genre', 'Type and genre')
                      : item.classes.label),
                  onPressed: () async {
                    final library = ref.read(familyLibraryProvider);
                    final volumes = {
                      for (final series in (await library.load()).series)
                        if (series.volumes.values.any((v) => v.any((i) => i.book.id == book.id)))
                          for (final i in series.volumes.values.expand((v) => v)) i.book.id,
                    };
                    if (!context.mounted) return;
                    final chosen = await askClasses(context, item.classes, volumes: volumes.length);
                    if (chosen == null) return;
                    await ref.read(databaseProvider).transaction(() async {
                      for (final id in chosen.series ? volumes : {book.id}) {
                        await library.setClasses(id, chosen.value);
                      }
                    });
                  },
                ),
              if (!game && (stored == null || stored.inPile || book.status == ReadingStatus.wantToRead))
                ActionChip(
                  avatar: Icon(stored?.inPile ?? false ? Icons.playlist_add_check : Icons.playlist_add, size: 18),
                  label: Text(stored?.inPile ?? false
                      ? familyText(context, 'Dans ma pile à lire', 'In my reading pile')
                      : familyText(context, 'Mettre dans ma pile', 'Add to my pile')),
                  onPressed: () {
                    final library = ref.read(familyLibraryProvider);
                    stored?.inPile ?? false ? library.removeFromPile(book.id) : library.addToPile([book.id]);
                  },
                ),
              if (data != null && stored != null)
                for (final member in adviceFor(data, [stored]))
                  ActionChip(
                    avatar: Icon(stored.advisedTo.contains(member) ? Icons.check : Icons.send_outlined, size: 18),
                    label: Text(stored.advisedTo.contains(member)
                        ? familyText(context, 'Conseillé à $member', 'Advised to $member')
                        : familyText(context, 'Conseiller à $member', 'Advise to $member')),
                    onPressed: () async {
                      final messenger = ScaffoldMessenger.of(context);
                      final done = familyText(context, 'Dans la pile de $member à la prochaine synchronisation',
                          'In $member\'s pile at the next sync');
                      await ref.read(familyLibraryProvider).advise([book.id], member);
                      messenger.showSnackBar(SnackBar(content: Text(done)));
                    },
                  ),
              if (item.place == ItemPlace.owned || item.place == ItemPlace.lent)
                ActionChip(
                  avatar: Icon(item.forSale ? Icons.sell : Icons.sell_outlined, size: 18),
                  label: Text(item.forSale
                      ? familyText(context, 'Sur la liste à vendre', 'On the list to sell')
                      : familyText(context, 'À vendre', 'To sell')),
                  onPressed: () => ref.read(familyLibraryProvider).setForSale(book.id, !item.forSale),
                ),
              // Saved on the wrong side. A book with a type is surely a book.
              if (game || (item.classes.kind == null && book.collectionName == null))
                ActionChip(
                  avatar: Icon(game ? Icons.menu_book_outlined : Icons.casino_outlined, size: 18),
                  label: Text(game
                      ? familyText(context, 'C\'est un livre', 'It is a book')
                      : familyText(context, 'C\'est un jeu', 'It is a game')),
                  onPressed: () => ref.read(familyLibraryProvider).setIsGame(book.id, !game),
                ),
              if (item.home case final home?)
                ActionChip(
                  avatar: const Icon(Icons.home_outlined, size: 18),
                  label: Text(home),
                  onPressed: () async {
                    final library = ref.read(familyLibraryProvider);
                    final homes = {for (final i in (await library.load()).items) ?i.home};
                    if (!context.mounted) return;
                    final chosen =
                        await askHome(context, known: [...homes, ref.read(hereProvider)], current: home);
                    if (chosen != null) await library.setHome(book.id, chosen);
                  },
                ),
              ActionChip(
                avatar: Icon(item.isPrivate ? Icons.lock : Icons.lock_open, size: 18),
                label: Text(item.isPrivate
                    ? familyText(context, 'Gardé pour moi', 'Kept to myself')
                    : familyText(context, 'Partagé', 'Shared')),
                onPressed: () async {
                  final library = ref.read(familyLibraryProvider);
                  if (!item.isPrivate && !await confirmPrivate(context, 1)) return;
                  await library.setPrivate(book.id, !item.isPrivate);
                },
              ),
            ],
          ),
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
