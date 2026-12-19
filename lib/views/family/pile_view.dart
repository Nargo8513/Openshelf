import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../controllers/family_library_controller.dart';
import '../../services/family_library.dart';
import '../../widgets/book_cover.dart';
import '../book_detail/book_detail_view.dart';
import '../settings/sections/family_section.dart' show familyText;
import 'family_dialogs.dart';

/// Members who could still read all or part of these books.
List<String> adviceFor(FamilyData data, Iterable<FamilyItem> items) => [
      for (final member in data.members)
        if (items.any((i) => !i.isGame && !i.isPrivate && !i.readByOthers.contains(member))) member,
    ];

/// Offers to pass on a book that was just read. Nothing to show when the
/// others have read it too.
Future<void> offerAdvice(ScaffoldMessengerState messenger, ProviderContainer container, int bookId) async {
  final library = container.read(familyLibraryProvider);
  final data = await library.load();
  final item = data.items.where((i) => i.book.id == bookId).firstOrNull;
  if (item == null || !messenger.mounted) return;
  final members = adviceFor(data, [item]);
  // With several other members, the record lets one choose.
  if (members.length != 1) return;
  final member = members.single;
  final context = messenger.context;
  final done = familyText(context, 'Dans la pile de $member à la prochaine synchronisation',
      'In $member\'s pile at the next sync');
  messenger.hideCurrentSnackBar();
  messenger.showSnackBar(SnackBar(
    content: Text(familyText(context, 'Lu ! Le conseiller à $member ?', 'Read! Pass it on to $member?')),
    duration: const Duration(seconds: 8),
    persist: false,
    action: SnackBarAction(
      label: familyText(context, 'Dans sa pile', 'Add to pile'),
      onPressed: () async {
        await library.advise([bookId], member);
        if (messenger.mounted) messenger.showSnackBar(SnackBar(content: Text(done)));
      },
    ),
  ));
}

/// The books chosen to be read, the oldest first, then every other unread one.
class PileTab extends ConsumerWidget {
  final FamilyData family;
  const PileTab(this.family, {super.key});

  /// Only the next volume of a series, with the number of those after it.
  static List<(FamilyItem, int)> unread(FamilyData family) {
    final groups = <String, List<FamilyItem>>{};
    for (final item in family.items.where((i) => i.isUnread)) {
      final book = item.book;
      final series = book.collectionName;
      final key = series == null || book.collectionNumber == null ? '#${book.id}' : series.trim().toLowerCase();
      groups.putIfAbsent(key, () => []).add(item);
    }
    final result = <(FamilyItem, int)>[];
    for (final group in groups.values) {
      group.sort((a, b) => (a.book.collectionNumber ?? 0).compareTo(b.book.collectionNumber ?? 0));
      result.add((group.first, group.length - 1));
    }
    String name(FamilyItem i) =>
        (i.book.collectionNumber == null ? i.book.title : i.book.collectionName ?? i.book.title).toLowerCase();
    return result..sort((a, b) => name(a.$1).compareTo(name(b.$1)));
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    String t(String fr, String en) => familyText(context, fr, en);
    final library = ref.read(familyLibraryProvider);
    final pile = family.pile;
    final others = unread(family);
    final titles = Theme.of(context).textTheme.titleMedium;
    Widget cover(FamilyItem i) => BookCover(
        coverPath: i.book.coverPath,
        coverUrl: i.book.coverUrl,
        width: 40,
        height: 56,
        borderRadius: BorderRadius.circular(4));
    void open(FamilyItem i) =>
        Navigator.push(context, MaterialPageRoute<void>(builder: (_) => BookDetailView(book: i.book)));

    return CustomScrollView(
      slivers: [
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
            child: Text(t('Ma pile (${pile.length})', 'My pile (${pile.length})'), style: titles),
          ),
        ),
        if (pile.isEmpty)
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              child: Text(t('Ta pile est vide. Ajoute un livre de la liste ci-dessous, ou depuis sa fiche.',
                  'Your pile is empty. Add a book from the list below, or from its record.')),
            ),
          ),
        SliverList.builder(
          itemCount: pile.length,
          itemBuilder: (context, index) {
            final item = pile[index];
            final adviser = item.advisedBy;
            return ListTile(
              leading: cover(item),
              title: Text('${index + 1}. ${item.book.title}'),
              subtitle: Text([
                if (adviser != null) t('Conseillé par $adviser', 'Advised by $adviser'),
                t('Depuis le ${formatDay(context, item.piledAt!)}', 'Since ${formatDay(context, item.piledAt!)}'),
                ?placeLabel(context, item),
              ].join(' · ')),
              onTap: () => open(item),
              trailing: PopupMenuButton<bool>(
                onSelected: (start) =>
                    start ? library.startReading(item.book.id) : library.removeFromPile(item.book.id),
                itemBuilder: (context) => [
                  PopupMenuItem(value: true, child: Text(t('Je le commence', 'I am starting it'))),
                  PopupMenuItem(value: false, child: Text(t('Retirer de la pile', 'Remove from the pile'))),
                ],
              ),
            );
          },
        ),
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 24, 16, 4),
            child: Text(t('Non lus (${others.fold(0, (n, o) => n + 1 + o.$2)})',
                'Unread (${others.fold(0, (n, o) => n + 1 + o.$2)})'), style: titles),
          ),
        ),
        SliverList.builder(
          itemCount: others.length,
          itemBuilder: (context, index) {
            final (item, more) = others[index];
            return ListTile(
              leading: cover(item),
              title: Text(item.book.title),
              subtitle: more == 0
                  ? null
                  : Text(t('et $more tome(s) suivant(s)', 'and $more later volume(s)')),
              onTap: () => open(item),
              trailing: IconButton(
                icon: const Icon(Icons.playlist_add),
                tooltip: t('Mettre dans ma pile', 'Add to my pile'),
                onPressed: () => library.addToPile([item.book.id]),
              ),
            );
          },
        ),
        const SliverToBoxAdapter(child: SizedBox(height: 32)),
      ],
    );
  }
}
