import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../controllers/book_selection_controller.dart';
import '../../controllers/database_provider.dart';
import '../../controllers/family_library_controller.dart';
import '../../controllers/family_sync_controller.dart';
import '../../controllers/library_grouping_controller.dart';
import '../../services/family_library.dart';
import '../book_form/book_form_view.dart';
import '../book_form/bulk_edit_view.dart';
import '../../utils/book_classes.dart';
import '../settings/sections/family_section.dart' show familyText;
import 'class_chooser.dart';
import 'family_dialogs.dart';
import 'group_series_dialog.dart';
import 'pile_view.dart';
import 'universe_dialog.dart';

enum _Bulk { classify, series, universe, pile, advise, lend, recover, move, read, together, sell, part, keep, share, edit }

/// Asks which volumes are concerned, every one by default.
Future<(int, int)?> askRange(BuildContext context, Set<int> numbers) =>
    showDialog<(int, int)>(context: context, builder: (_) => _RangeDialog(numbers));

class _RangeDialog extends StatefulWidget {
  final Set<int> numbers;
  const _RangeDialog(this.numbers);

  @override
  State<_RangeDialog> createState() => _RangeDialogState();
}

class _RangeDialogState extends State<_RangeDialog> {
  late final _from = TextEditingController(text: '${widget.numbers.reduce((a, b) => a < b ? a : b)}');
  late final _to = TextEditingController(text: '${widget.numbers.reduce((a, b) => a > b ? a : b)}');

  @override
  void dispose() {
    _from.dispose();
    _to.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final (from, to) = (int.tryParse(_from.text) ?? 0, int.tryParse(_to.text) ?? -1);
    final count = widget.numbers.where((n) => n >= from && n <= to).length;
    Widget field(TextEditingController controller, String label) => Expanded(
          child: TextField(
            controller: controller,
            keyboardType: TextInputType.number,
            inputFormatters: [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(4)],
            decoration: InputDecoration(labelText: label),
            onChanged: (_) => setState(() {}),
          ),
        );
    return AlertDialog(
      title: Text(familyText(context, 'Quels tomes ?', 'Which volumes?')),
      content: Row(children: [
        field(_from, familyText(context, 'Du tome', 'From')),
        const SizedBox(width: 16),
        field(_to, familyText(context, 'au tome', 'to')),
      ]),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: Text(familyText(context, 'Annuler', 'Cancel'))),
        FilledButton(
            onPressed: count == 0 ? null : () => Navigator.pop(context, (from, to)),
            child: Text(familyText(context, 'Choisir $count tome(s)', 'Choose $count volume(s)'))),
      ],
    );
  }
}

/// Asks for a house. Null when cancelled.
Future<String?> askHome(BuildContext context, {required Iterable<String> known, String? current}) {
  final homes = <String>[FamilyLibrary.mainHome, FamilyLibrary.otherHome];
  for (final home in known) {
    if (!homes.any((h) => FamilyLibrary.sameLabel(h, home))) homes.add(home);
  }
  return showDialog<String>(context: context, builder: (_) => _HomeDialog(homes, current));
}

class _HomeDialog extends StatefulWidget {
  final List<String> homes;
  final String? current;
  const _HomeDialog(this.homes, this.current);

  @override
  State<_HomeDialog> createState() => _HomeDialogState();
}

class _HomeDialogState extends State<_HomeDialog> {
  final _other = TextEditingController();

  @override
  void dispose() {
    _other.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final other = FamilyLibrary.homeName(_other.text);
    return AlertDialog(
      title: Text(familyText(context, 'Dans quelle maison ?', 'In which house?')),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final home in widget.homes)
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: Icon(widget.current != null && FamilyLibrary.sameLabel(widget.current!, home)
                    ? Icons.radio_button_checked
                    : Icons.radio_button_off),
                title: Text(home),
                onTap: () => Navigator.pop(context, home),
              ),
            TextField(
              controller: _other,
              textCapitalization: TextCapitalization.words,
              decoration: InputDecoration(labelText: familyText(context, 'Ailleurs, chez…', 'Elsewhere, at…')),
              onChanged: (_) => setState(() {}),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: Text(familyText(context, 'Annuler', 'Cancel'))),
        if (other != null) FilledButton(onPressed: () => Navigator.pop(context, other), child: Text(other)),
      ],
    );
  }
}

/// Whether the reading gets today's date, or none.
Future<bool?> _askDated(BuildContext context, String title) => showDialog<bool>(
      context: context,
      builder: (context) => SimpleDialog(
        title: Text(title),
        children: [
          for (final (label, dated) in [
            (familyText(context, 'Lus aujourd\'hui', 'Read today'), true),
            (familyText(context, 'Lus avant, sans date', 'Read earlier, no date'), false),
          ])
            SimpleDialogOption(
              onPressed: () => Navigator.pop(context, dated),
              child: Padding(padding: const EdgeInsets.symmetric(vertical: 8), child: Text(label)),
            ),
        ],
      ),
    );

Future<bool> confirmPrivate(BuildContext context, int count) async =>
    await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(familyText(context, 'Garder $count livre(s) pour toi ?', 'Keep $count book(s) to yourself?')),
        content: Text(familyText(
            context,
            'Ils restent sur ce téléphone et ne vont plus dans le dossier partagé. S\'ils étaient déjà partagés, '
                'ils disparaîtront de l\'autre téléphone, avec ce qui y était noté. Pense à exporter une sauvegarde.',
            'They stay on this phone and leave the shared folder. If they were already shared, they will disappear '
                'from the other phone, with what was recorded there. Remember to export a backup.')),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context, false), child: Text(familyText(context, 'Annuler', 'Cancel'))),
          FilledButton(
              onPressed: () => Navigator.pop(context, true), child: Text(familyText(context, 'Garder pour moi', 'Keep'))),
        ],
      ),
    ) ??
    false;

/// Lends, moves or marks several books at once. Books that cannot be
/// concerned are left out and named. With [read], marks them as read at once.
Future<void> showBulkActions(BuildContext context, Set<int> ids, {bool read = false}) async {
  // The bar that starts this disappears with the selection.
  final navigator = Navigator.of(context, rootNavigator: true);
  final container = ProviderScope.containerOf(context, listen: false);
  final library = container.read(familyLibraryProvider);
  final data = await library.load();
  if (!navigator.mounted) return;
  final items = [for (final i in data.items) if (ids.contains(i.book.id)) i];
  if (items.isEmpty) return;
  String t(String fr, String en) => familyText(navigator.context, fr, en);

  final books = [for (final i in items) if (!i.isGame) i];
  final lendable = [for (final i in items) if (i.canBeLent) i];
  final lent = [for (final i in items) if (i.place == ItemPlace.lent) i];
  final movable = [for (final i in items) if (i.home != null && i.place != ItemPlace.wish && i.place != ItemPlace.returned) i];
  final unread = [for (final i in items) if (!i.readByMe) i];
  final sharing = container.read(familySyncProvider).config != null;
  // Including those already read: that is how an earlier reading is shared.
  final common = [for (final i in items) if (sharing && !i.together && !i.isPrivate) i];
  final open = [for (final i in items) if (!i.isPrivate) i];
  // Volumes join a pile in their own order.
  int volume(FamilyItem i) => i.book.collectionNumber ?? 0;
  final toRead = [for (final i in items) if (i.isUnread) i]..sort((a, b) => volume(a).compareTo(volume(b)));
  final members = adviceFor(data, items);
  final advisable = [
    for (final i in items) if (!i.isGame && !i.isPrivate && members.any((m) => !i.readByOthers.contains(m))) i,
  ]..sort((a, b) => volume(a).compareTo(volume(b)));
  final unwanted = [
    for (final i in items) if (!i.forSale && (i.place == ItemPlace.owned || i.place == ItemPlace.lent)) i,
  ];
  final ours = [for (final i in items) if (i.place == ItemPlace.owned) i];
  final private = [for (final i in items) if (i.isPrivate) i];

  if (read && unread.isEmpty) {
    ScaffoldMessenger.of(navigator.context)
        .showSnackBar(SnackBar(content: Text(t('Déjà marqué(s) comme lu(s)', 'Already marked as read'))));
    return;
  }
  final action = read ? _Bulk.read : await showModalBottomSheet<_Bulk>(
    context: navigator.context,
    isScrollControlled: true,
    builder: (context) => SafeArea(
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
                title: Text(t('${items.length} livre(s) choisi(s)', '${items.length} book(s) selected'),
                    style: Theme.of(context).textTheme.titleMedium)),
            for (final (action, icon, label, count) in [
              (_Bulk.classify, Icons.category_outlined, t('Type et genre', 'Type and genre'), books.length),
              if (books.length > 1)
                (
                  _Bulk.series,
                  Icons.library_books_outlined,
                  t('Regrouper en série', 'Group as a series'),
                  books.length
                ),
              (_Bulk.universe, Icons.hub_outlined, universeAction(context, null), books.length),
              (_Bulk.pile, Icons.playlist_add, t('Mettre dans ma pile à lire', 'Add to my reading pile'), toRead.length),
              (
                _Bulk.advise,
                Icons.send_outlined,
                members.length == 1
                    ? t('Conseiller à ${members.single}', 'Advise to ${members.single}')
                    : t('Conseiller à…', 'Advise to…'),
                advisable.length
              ),
              (_Bulk.lend, Icons.handshake_outlined, t('Prêter', 'Lend'), lendable.length),
              (_Bulk.recover, Icons.assignment_return_outlined, t('Récupérer', 'Got them back'), lent.length),
              (_Bulk.move, Icons.home_outlined, t('Déplacer', 'Move'), movable.length),
              (_Bulk.read, Icons.check, t('Marquer comme lu', 'Mark as read'), unread.length),
              (_Bulk.together, Icons.people_outline, t('On les a lus ensemble', 'We read them together'), common.length),
              (_Bulk.sell, Icons.sell_outlined, t('Mettre à vendre', 'Put on the list to sell'), unwanted.length),
              (_Bulk.part, Icons.outbox_outlined, t('On ne les a plus', 'We no longer have them'), ours.length),
              (_Bulk.keep, Icons.lock_outline, t('Garder pour moi', 'Keep to myself'), open.length),
              (_Bulk.share, Icons.lock_open, t('Partager à nouveau', 'Share again'), private.length),
              (_Bulk.edit, Icons.edit_outlined, t('Autres modifications…', 'Other changes…'), items.length),
            ])
              if (count > 0)
                ListTile(
                  leading: Icon(icon),
                  title: Text(label),
                  trailing: count == items.length ? null : Text('$count / ${items.length}'),
                  onTap: () => Navigator.pop(context, action),
                ),
          ],
        ),
      ),
    ),
  );
  if (action == null || !navigator.mounted) return;

  final List<FamilyItem> done;
  final String message;
  final Future<void> Function(FamilyItem) apply;
  Future<void> Function(FamilyItem)? undo;
  switch (action) {
    case _Bulk.edit:
      final records = [for (final i in items) i.book];
      if (records.length == 1) container.read(bookSelectionProvider.notifier).clear();
      await navigator.push(MaterialPageRoute<void>(
          builder: (_) => records.length == 1
              ? BookFormView(existingBook: records.single)
              : BulkEditView(selectedBookIds: [for (final b in records) b.id])));
      return;
    case _Bulk.classify:
      // Shows what they have in common; the rest is kept unless changed.
      final first = books.first.classes;
      final chosen = await askClasses(
          navigator.context,
          BookClass(books.every((i) => i.classes.kind == first.kind) ? first.kind : null,
              books.every((i) => i.classes.label == BookClass(i.classes.kind, first.genres).label) ? first.genres : const {}));
      if (chosen == null || !(chosen.kind || chosen.genres)) return;
      done = books;
      message = t('${done.length} livre(s) classé(s)', '${done.length} book(s) sorted');
      apply = (i) => library.setClasses(
          i.book.id,
          BookClass(chosen.kind ? chosen.value.kind : i.classes.kind,
              chosen.genres ? chosen.value.genres : i.classes.genres));
      undo = (i) => library.setClasses(i.book.id, i.classes);
    case _Bulk.series:
      final chosen = await askSeriesOf(navigator.context, books);
      if (chosen == null) return;
      done = books;
      message = t('${done.length} tomes dans la série ${chosen.name}', '${done.length} volumes in ${chosen.name}');
      apply = (i) => library.setSeriesOf(chosen.name, {i.book.id: chosen.numbers[i.book.id]});
      undo = (i) => library.setSeriesOf(i.book.collectionName, {i.book.id: i.book.collectionNumber});
    case _Bulk.universe:
      if (await chooseUniverse(navigator.context, library, {for (final i in books) i.book.id})) {
        container.read(bookSelectionProvider.notifier).clear();
      }
      return;
    case _Bulk.pile:
      await library.addToPile([for (final i in toRead) i.book.id]);
      container.read(bookSelectionProvider.notifier).clear();
      if (!navigator.mounted) return;
      ScaffoldMessenger.of(navigator.context).showSnackBar(SnackBar(
          content: Text(t('${toRead.length} livre(s) dans ta pile à lire', '${toRead.length} book(s) in your pile'))));
      return;
    case _Bulk.advise:
      final member = members.length == 1
          ? members.single
          : await showDialog<String>(
              context: navigator.context,
              builder: (context) => SimpleDialog(children: [
                    for (final m in members)
                      SimpleDialogOption(onPressed: () => Navigator.pop(context, m), child: Text(m)),
                  ]));
      if (member == null) return;
      final sent = [for (final i in advisable) if (!i.readByOthers.contains(member)) i.book.id];
      await library.advise(sent, member);
      container.read(bookSelectionProvider.notifier).clear();
      if (!navigator.mounted) return;
      ScaffoldMessenger.of(navigator.context).showSnackBar(SnackBar(
          content: Text(t('${sent.length} livre(s) pour la pile de $member, à la prochaine synchronisation',
              '${sent.length} book(s) for $member\'s pile, at the next sync'))));
      return;
    case _Bulk.sell:
      done = unwanted;
      message = t('${done.length} sur la liste à vendre', '${done.length} on the list to sell');
      apply = (i) => library.setForSale(i.book.id, true);
      undo = (i) => library.setForSale(i.book.id, false);
    case _Bulk.part:
      final answer = await askParting(navigator.context, count: ours.length, suggestions: knownPeople(data));
      if (answer == null) return;
      done = ours;
      message = answer.given
          ? t('${done.length} livre(s) offert(s)', '${done.length} book(s) given away')
          : t('${done.length} livre(s) vendu(s)', '${done.length} book(s) sold');
      apply = (i) => library.partWith(i.book.id, given: answer.given, person: answer.person);
      undo = (i) async {
        await library.takeBack(i.book.id);
        if (i.forSale) await library.setForSale(i.book.id, true);
      };
    case _Bulk.lend:
      final loan = await askLoan(navigator.context,
          title: t('Prêter ${lendable.length} livre(s)', 'Lend ${lendable.length} book(s)'),
          personLabel: t('À qui ?', 'To whom?'),
          suggestions: knownPeople(data));
      if (loan == null) return;
      done = lendable;
      message = t('${done.length} livre(s) prêté(s) à ${loan.$1}', '${done.length} book(s) lent to ${loan.$1}');
      apply = (i) => library.lend(i.book.id, person: loan.$1, due: loan.$2);
      undo = (i) => library.recover(i.book.id);
    case _Bulk.recover:
      done = lent;
      message = t('${done.length} livre(s) récupéré(s)', '${done.length} book(s) back');
      apply = (i) => library.recover(i.book.id);
      undo = (i) => library.lend(i.book.id, person: i.person ?? '?', due: i.due, date: i.since);
    case _Bulk.move:
      final homes = {for (final i in data.items) ?i.home};
      final home = await askHome(navigator.context,
          known: [...homes, container.read(hereProvider)], current: movable.length == 1 ? movable.single.home : null);
      if (home == null) return;
      done = movable;
      message = t('${done.length} livre(s) : $home', '${done.length} book(s): $home');
      apply = (i) => library.setHome(i.book.id, home);
      undo = (i) => library.setHome(i.book.id, i.home!);
    case _Bulk.read:
      final dated =
          await _askDated(navigator.context, t('Marquer ${unread.length} livre(s) comme lu(s)', 'Mark ${unread.length} book(s) as read'));
      if (dated == null) return;
      done = unread;
      message = t('${done.length} livre(s) marqué(s) comme lu(s)', '${done.length} book(s) marked as read');
      apply = (i) => library.setRead(i.book.id, true, dated: dated);
      undo = (i) => library.setRead(i.book.id, false);
    case _Bulk.together:
      // Those already read keep their own date.
      final fresh = common.where((i) => !i.readByMe).length;
      final dated = fresh == 0
          ? true
          : await _askDated(navigator.context, t('$fresh livre(s) pas encore lu(s)', '$fresh book(s) not read yet'));
      if (dated == null) return;
      done = common;
      message = t('${done.length} livre(s) lu(s) ensemble', '${done.length} book(s) read together');
      apply = (i) => library.setReadTogether(i.book.id, dated: dated);
      undo = (i) => i.readByMe ? library.clearTogether(i.book.id) : library.setRead(i.book.id, false);
    case _Bulk.keep:
      if (!await confirmPrivate(navigator.context, open.length)) return;
      done = open;
      message = t('${done.length} livre(s) gardé(s) pour toi', '${done.length} book(s) kept to yourself');
      apply = (i) => library.setPrivate(i.book.id, true);
    case _Bulk.share:
      done = private;
      message = t('${done.length} livre(s) à nouveau partagé(s)', '${done.length} book(s) shared again');
      apply = (i) => library.setPrivate(i.book.id, false);
  }
  if (!navigator.mounted) return;

  final messenger = ScaffoldMessenger.of(navigator.context);
  final failed = t('La modification a échoué. Rien n\'a changé.', 'The change failed. Nothing was modified.');
  final cancel = t('Annuler', 'Undo');
  final left = [for (final i in items) if (!done.contains(i)) i.book.title];
  final leftOut = left.isEmpty
      ? ''
      : '\n${t('Laissés de côté : ', 'Left out: ')}${left.take(3).join(', ')}${left.length > 3 ? t(' et ${left.length - 3} autres', ' and ${left.length - 3} more') : ''}';
  final db = container.read(databaseProvider);
  Future<bool> run(Future<void> Function(FamilyItem) change) async {
    try {
      await FamilyLibrary.createTables(db);
      await db.transaction(() async {
        for (final item in done) {
          await change(item);
        }
      });
      return true;
    } catch (e) {
      debugPrint('Bulk action failed: $e');
      messenger.showSnackBar(SnackBar(content: Text(failed)));
      return false;
    }
  }

  if (!await run(apply)) return;
  container.read(bookSelectionProvider.notifier).clear();
  final back = undo;
  messenger.hideCurrentSnackBar();
  messenger.showSnackBar(SnackBar(
    content: Text('$message$leftOut'),
    duration: const Duration(seconds: 8),
    persist: false,
    action: back == null ? null : SnackBarAction(label: cancel, onPressed: () => run(back)),
  ));
}
