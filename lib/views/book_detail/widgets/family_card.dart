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
import '../../family/game_links.dart';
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
    final library = ref.read(familyLibraryProvider);
    final piled = stored?.inPile ?? false;
    final actions = placeActions(context, ref, item);
    final more = <RecordAction>[
      ...actions.more,
      if (!game)
        (
          icon: Icons.category_outlined,
          label: familyText(context, 'Type et genre', 'Type and genre'),
          run: () async {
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
      if (game) ...gameLinkActions(context, ref, item),
      if (data != null && stored != null)
        for (final member in adviceFor(data, [stored]))
          (
            icon: stored.advisedTo.contains(member) ? Icons.check : Icons.send_outlined,
            label: stored.advisedTo.contains(member)
                ? familyText(context, 'Conseillé à $member (redire)', 'Advised to $member (again)')
                : familyText(context, 'Conseiller à $member', 'Advise to $member'),
            run: () async {
              final messenger = ScaffoldMessenger.of(context);
              final done = familyText(context, 'Dans la pile de $member à la prochaine synchronisation',
                  'In $member\'s pile at the next sync');
              await library.advise([book.id], member);
              messenger.showSnackBar(SnackBar(content: Text(done)));
            },
          ),
      if (item.isOwned)
        (
          icon: item.forSale ? Icons.sell : Icons.sell_outlined,
          label: item.forSale
              ? familyText(context, 'Retirer de la liste à vendre', 'Take off the list to sell')
              : familyText(context, 'Mettre à vendre', 'Put on the list to sell'),
          run: () => library.setForSale(book.id, !item.forSale),
        ),
      if (item.home case final home?)
        (
          icon: Icons.home_outlined,
          label: familyText(context, 'Changer de maison ($home)', 'Change house ($home)'),
          run: () async {
            final homes = {for (final i in (await library.load()).items) ?i.home};
            if (!context.mounted) return;
            final chosen = await askHome(context, known: [...homes, ref.read(hereProvider)], current: home);
            if (chosen != null) await library.setHome(book.id, chosen);
          },
        ),
      (
        icon: item.isPrivate ? Icons.lock_open : Icons.lock_outline,
        label: item.isPrivate
            ? familyText(context, 'Partager à nouveau', 'Share again')
            : familyText(context, 'Garder pour moi', 'Keep to myself'),
        run: () async {
          if (!item.isPrivate && !await confirmPrivate(context, 1)) return;
          await library.setPrivate(book.id, !item.isPrivate);
        },
      ),
      // Saved on the wrong side. A book with a type is surely a book.
      if (game || (item.classes.kind == null && book.collectionName == null))
        (
          icon: game ? Icons.menu_book_outlined : Icons.casino_outlined,
          label: game
              ? familyText(context, 'C\'est un livre', 'It is a book')
              : familyText(context, 'C\'est un jeu', 'It is a game'),
          run: () => library.setIsGame(book.id, !game),
        ),
      if (!game && RecordRefreshService.isBookCode(book.isbn))
        (
          icon: Icons.sync,
          label: familyText(context, 'Actualiser la fiche', 'Refresh the record'),
          run: () => refreshRecord(context, ref, book),
        ),
      // Without ISBN, the volume number is enough to find the book.
      if (!game && !RecordRefreshService.isBookCode(book.isbn) && book.collectionName != null && book.collectionNumber != null)
        (
          icon: Icons.sync,
          label: familyText(context, 'Compléter la série', 'Complete the series'),
          run: () => completeSeries(Navigator.of(context, rootNavigator: true), book.collectionName!),
        ),
    ];
    final facts = [
      if (!item.classes.isEmpty) item.classes.label,
      if (game) ...gameLinkFacts(context, data, item),
      ?item.home,
      if (item.forSale) familyText(context, 'à vendre', 'to sell'),
      if (item.isPrivate) familyText(context, 'gardé pour moi', 'kept to myself'),
      if (stored != null && stored.advisedTo.isNotEmpty)
        familyText(context, 'conseillé à ${stored.advisedTo.join(', ')}', 'advised to ${stored.advisedTo.join(', ')}'),
    ];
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
          const SizedBox(height: 4),
          Wrap(
            spacing: 8,
            runSpacing: 4,
            children: [
              for (final (n, action) in actions.main.indexed)
                n == 0 && item.place != ItemPlace.owned
                    ? FilledButton.tonal(onPressed: action.run, child: Text(action.label))
                    : OutlinedButton(onPressed: action.run, child: Text(action.label)),
              if (!game && (stored == null || stored.inPile || book.status == ReadingStatus.wantToRead))
                OutlinedButton.icon(
                  icon: Icon(piled ? Icons.playlist_add_check : Icons.playlist_add),
                  label: Text(piled
                      ? familyText(context, 'Dans ma pile', 'In my pile')
                      : familyText(context, 'Ma pile', 'My pile')),
                  onPressed: () => piled ? library.removeFromPile(book.id) : library.addToPile([book.id]),
                ),
              OutlinedButton.icon(
                icon: const Icon(Icons.more_horiz),
                label: Text(familyText(context, 'Plus…', 'More…')),
                onPressed: () async {
                  // Run once the sheet is closed, from this page.
                  final chosen = await showModalBottomSheet<RecordAction>(
                    context: context,
                    isScrollControlled: true,
                    showDragHandle: true,
                    builder: (context) => SafeArea(
                      child: SingleChildScrollView(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            for (final action in more)
                              ListTile(
                                  leading: Icon(action.icon),
                                  title: Text(action.label),
                                  onTap: () => Navigator.pop(context, action)),
                          ],
                        ),
                      ),
                    ),
                  );
                  chosen?.run();
                },
              ),
            ],
          ),
          if (facts.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(facts.join(' · '), style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant)),
            ),
        ],
      ),
    );
  }
}
