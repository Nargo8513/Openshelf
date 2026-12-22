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

/// Starts a book, with a way back for a slip of the finger.
Future<void> startBook(BuildContext context, WidgetRef ref, int bookId) async {
  final messenger = ScaffoldMessenger.of(context);
  final done = familyText(context, 'Bonne lecture !', 'Enjoy your book!');
  final cancel = familyText(context, 'Annuler', 'Undo');
  final failed = familyText(context, 'La modification a échoué.', 'The change failed.');
  try {
    final undo = await ref.read(familyLibraryProvider).startReading(bookId);
    if (undo == null || !messenger.mounted) return;
    messenger.hideCurrentSnackBar();
    messenger.showSnackBar(SnackBar(
        content: Text(done),
        duration: const Duration(seconds: 6),
        persist: false,
        action: SnackBarAction(label: cancel, onPressed: undo)));
  } catch (e) {
    debugPrint('Starting a book failed: $e');
    if (messenger.mounted) messenger.showSnackBar(SnackBar(content: Text(failed)));
  }
}

/// The books chosen to be read, the oldest first.
class PileTab extends ConsumerWidget {
  final FamilyData family;
  const PileTab(this.family, {super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    String t(String fr, String en) => familyText(context, fr, en);
    final library = ref.read(familyLibraryProvider);
    final pile = family.pile;
    if (pile.isEmpty) {
      return ListView(physics: const AlwaysScrollableScrollPhysics(), children: [
        Padding(
          padding: const EdgeInsets.all(32),
          child: Text(
              t('Ta pile est vide. Touche « Ma pile » sur la fiche d\'un livre, ou coche « Dans ma pile » quand tu le scannes.',
                  'Your pile is empty. Tap "My pile" on the record of a book, or tick it when you scan one.'),
              textAlign: TextAlign.center),
        ),
      ]);
    }
    return ListView.builder(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.only(bottom: 32),
      itemCount: pile.length,
      itemBuilder: (context, index) {
        final item = pile[index];
        final adviser = item.advisedBy;
        final tile = ListTile(
          leading: BookCover(
              coverPath: item.book.coverPath,
              coverUrl: item.book.coverUrl,
              width: 40,
              height: 56,
              borderRadius: BorderRadius.circular(4)),
          title: Text('${index + 1}. ${item.book.title}'),
          subtitle: Text([
            if (adviser != null) t('Conseillé par $adviser', 'Advised by $adviser'),
            t('Depuis le ${formatDay(context, item.piledAt!)}', 'Since ${formatDay(context, item.piledAt!)}'),
            ?placeLabel(context, item),
          ].join(' · ')),
          onTap: () => Navigator.push(context, MaterialPageRoute<void>(builder: (_) => BookDetailView(book: item.book))),
          trailing: PopupMenuButton<bool>(
            tooltip: t('Commencer ou retirer', 'Start or remove'),
            onSelected: (start) =>
                start ? startBook(context, ref, item.book.id) : library.removeFromPile(item.book.id),
            itemBuilder: (context) => [
              PopupMenuItem(value: true, child: Text(t('Je le commence', 'I am starting it'))),
              PopupMenuItem(value: false, child: Text(t('Retirer de la pile', 'Remove from the pile'))),
            ],
          ),
        );
        if (index > 0) return tile;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            tile,
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
              child: FilledButton.icon(
                  onPressed: () => startBook(context, ref, item.book.id),
                  icon: const Icon(Icons.play_arrow),
                  label: Text(t('Commencer à lire', 'Start reading'))),
            ),
            const Divider(height: 1),
          ],
        );
      },
    );
  }
}
