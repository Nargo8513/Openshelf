import 'package:drift/drift.dart' show Value;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../controllers/books_controller.dart';
import '../../../controllers/database_provider.dart';
import '../../../controllers/family_library_controller.dart';
import '../../../controllers/family_sync_controller.dart';
import '../../../controllers/library_grouping_controller.dart';
import '../../../controllers/ownership_controller.dart';
import '../../../services/database.dart';
import '../../../services/family_library.dart';
import '../../../services/record_refresh_service.dart';
import '../../book_form/widgets/form_components.dart' show RatingSelector;
import '../../family/bulk_actions.dart';
import '../../family/bgg_widgets.dart' show bggServiceProvider;
import '../../family/class_chooser.dart';
import '../../family/complete_records.dart';
import '../../family/expansions_view.dart';
import '../../family/family_actions.dart';
import '../../family/family_add_flow.dart';
import '../../family/family_dialogs.dart';
import '../../family/game_links.dart';
import '../../family/game_plays.dart';
import '../../family/game_filter_bar.dart' show gameFacts, gameSummary;
import '../../family/group_books_view.dart';
import '../../family/pile_view.dart';
import '../../family/series_check.dart';
import '../../family/surprise_dialog.dart';
import '../../family/tracking_done.dart' show trackingDone;
import '../../family/universe_dialog.dart';
import '../../settings/sections/family_section.dart' show familyText;
import '../book_detail_view.dart';
import 'book_header.dart';
import 'details_tab.dart';
import 'family_readers.dart';
import 'main_tab.dart';

/// What the menu of a record offers, in groups.
typedef RecordGroup = (String title, List<RecordAction> actions);

/// Everything about one book or game, on a single page. Only what exists is
/// shown.
class RecordPage extends ConsumerWidget {
  final Book book;
  final VoidCallback onTapPages;
  final VoidCallback onTapAudio;
  final Function(int) onTapSection;
  final VoidCallback onTapNotes;
  final Function(ReadHistoryData) onLongPressHistory;
  final Function(OwnershipLogData) onLongPressOwnership;
  const RecordPage({
    super.key,
    required this.book,
    required this.onTapPages,
    required this.onTapAudio,
    required this.onTapSection,
    required this.onTapNotes,
    required this.onLongPressHistory,
    required this.onLongPressOwnership,
  });

  /// Null while the tags and the loans are being read.
  static FamilyItem? itemOf(WidgetRef ref, Book book) {
    final tags = ref.watch(bookTagsProvider(book.id)).value;
    final log = ref.watch(ownershipLogProvider(book.id)).value;
    return tags == null || log == null ? null : FamilyLibrary.describe(book, tags.map((t) => t.name), log);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    String t(String fr, String en) => familyText(context, fr, en);
    final colors = Theme.of(context).colorScheme;
    final quiet = TextStyle(color: colors.onSurfaceVariant);
    final item = itemOf(ref, book);
    final data = ref.watch(familyDataProvider).value;
    final stored = data?.items.where((i) => i.book.id == book.id).firstOrNull;
    final game = item?.isGame ?? false;
    final together = ref.watch(readTogetherProvider).value?.contains(book.id) ?? false;
    final reading = book.status == ReadingStatus.reading;
    final read = book.status == ReadingStatus.read;
    final place = item == null ? null : placeLabel(context, item);
    final due = item?.due;
    final late = item?.isLate(DateTime.now()) ?? false;
    final series = data?.series
        .where((s) => s.volumes.values.any((v) => v.any((i) => i.book.id == book.id)))
        .firstOrNull;
    final comic = !game && const {'BD', 'Manga'}.contains(item?.classes.kind);
    final notes = book.notes?.trim() ?? '';

    final lines = <Widget>[
      if (item != null && !item.classes.isEmpty) Text(item.classes.label, style: quiet),
      if (game && stored != null)
        for (final text in [gameSummary(context, stored.game), ...gameFacts(context, stored.game)])
          if (text.isNotEmpty) Text(text, style: quiet),
      if (item != null && game)
        for (final fact in gameLinkFacts(context, null, item)) Text(fact, style: quiet),
      if (place != null)
        Text(place, style: const TextStyle(fontWeight: FontWeight.w600))
      else if (item?.home case final home?)
        Text(home, style: quiet),
      if (due != null)
        Text(
          late
              ? t('En retard depuis le ${formatDay(context, due)}', 'Overdue since ${formatDay(context, due)}')
              : t('Retour le ${formatDay(context, due)}', 'Due on ${formatDay(context, due)}'),
          style: late ? TextStyle(color: colors.error, fontWeight: FontWeight.bold) : null,
        ),
      if (read && !game && book.finishedAt != null)
        Text(t('Lu le ${formatDay(context, book.finishedAt!)}', 'Read on ${formatDay(context, book.finishedAt!)}'),
            style: TextStyle(color: colors.onPrimaryContainer)),
      if (reading && book.startedAt != null)
        Text(t('En cours depuis le ${formatDay(context, book.startedAt!)}', 'Reading since ${formatDay(context, book.startedAt!)}'),
            style: TextStyle(color: colors.onPrimaryContainer)),
      if (book.status == ReadingStatus.abandoned) Text(t('Abandonné', 'Given up'), style: quiet),
      if (item?.forSale ?? false) Text(t('À vendre', 'To sell'), style: quiet),
      if (item?.isPrivate ?? false)
        Text(
            switch (stored?.surprise) {
              final surprise? => t('Surprise jusqu\'au ${formatMoment(context, surprise.at)}',
                  'Surprise until ${formatMoment(context, surprise.at)}'),
              null => t('Gardé pour moi', 'Kept to myself'),
            },
            style: quiet),
    ];

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 32),
      children: [
        BookHeader(
          book: book,
          lines: lines,
          onAuthor: item == null || game
              ? null
              : (name) =>
                  Navigator.push(context, MaterialPageRoute<void>(builder: (_) => AuthorBooksView.person(name))),
        ),
        if (item != null) ...[
          if (!game && !reading && !read && const {ItemPlace.owned, ItemPlace.borrowed}.contains(item.place))
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: FilledButton.icon(
                onPressed: () => startBook(context, ref, book.id),
                icon: const Icon(Icons.play_arrow),
                label: Text(book.status == ReadingStatus.wantToRead
                    ? t('Commencer à lire', 'Start reading')
                    : t('Reprendre la lecture', 'Take it up again')),
              ),
            ),
          if (reading && !game && (book.totalPages != null || book.mediaType != MediaType.reading))
            Padding(
              padding: const EdgeInsets.only(bottom: 16),
              child: ReadingProgressSection(
                  book: book, onTapPages: onTapPages, onTapAudio: onTapAudio, onTapSection: onTapSection),
            ),
          RecordButtons(book: book, item: item, piled: stored?.inPile ?? false),
          const SizedBox(height: 16),
        ],
        FamilyReaders(book: book, game: game, together: together),
        if (game && stored != null) ...[
          for (final extension in data!.extensionsOf(stored))
            _Row(
              icon: Icons.extension_outlined,
              title: extension.book.title,
              text: [gameSummary(context, extension.game), ?placeLabel(context, extension)]
                  .where((s) => s.isNotEmpty)
                  .join(' · '),
              onTap: () => Navigator.push(
                  context, MaterialPageRoute<void>(builder: (_) => BookDetailView(book: extension.book))),
            ),
          if (ref.watch(bggServiceProvider) case final service? when stored.extensionOf == null)
            _Row(
              icon: Icons.travel_explore,
              title: t('Extensions existantes', 'Existing expansions'),
              text: null,
              onTap: () => Navigator.push(context,
                  MaterialPageRoute<void>(builder: (_) => ExpansionsView(bookId: book.id, service: service))),
            ),
          GamePlays(book: book, members: data.members, extended: data.extensionsOf(stored).isNotEmpty),
        ],
        if (book.description case final text? when text.trim().isNotEmpty) _Description(text.trim()),
        if (series != null)
          _Row(
            icon: Icons.library_books_outlined,
            title: series.name,
            text: book.collectionNumber == null
                ? t('${series.volumes.length} tomes', '${series.volumes.length} volumes')
                : series.total == null
                    ? t('Tome ${book.collectionNumber}', 'Volume ${book.collectionNumber}')
                    : t('Tome ${book.collectionNumber} sur ${series.total}', 'Volume ${book.collectionNumber} of ${series.total}'),
            onTap: () =>
                Navigator.push(context, MaterialPageRoute<void>(builder: (_) => SeriesBooksView(name: series.name))),
          ),
        if (series != null && !game) SeriesFinished(series),
        if (data?.universes[book.id] case final universe?)
          _Row(
            icon: Icons.hub_outlined,
            title: universe,
            text: t('Univers', 'Universe'),
            onTap: () =>
                Navigator.push(context, MaterialPageRoute<void>(builder: (_) => UniverseBooksView(name: universe))),
          ),
        if (comic)
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
                onPressed: () => openBedetheque(series?.name ?? book.collectionName ?? book.title),
                icon: const Icon(Icons.open_in_new),
                label: Text(t('Voir sur Bedetheque', 'See on Bedetheque'))),
          ),
        _Row(
          icon: Icons.sticky_note_2_outlined,
          title: notes.isEmpty ? t('Ajouter une note', 'Add a note') : notes,
          text: null,
          onTap: onTapNotes,
        ),
        const Divider(height: 1),
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: RatingSelector(
            rating: (book.rating ?? 0) > 0 ? book.rating : null,
            onChanged: (rating) {
              final db = ref.read(databaseProvider);
              (db.update(db.books)..where((b) => b.id.equals(book.id))).write(BooksCompanion(rating: Value(rating)));
            },
          ),
        ),
        const Divider(height: 1),
        Theme(
          data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
          child: ExpansionTile(
            tilePadding: EdgeInsets.zero,
            leading: const Icon(Icons.info_outline),
            title: Text(t('Informations', 'Information')),
            subtitle: Text(game
                ? t('Code-barres, prêts', 'Barcode, loans')
                : t('Éditeur, ISBN, pages, historique', 'Publisher, ISBN, pages, history')),
            childrenPadding: const EdgeInsets.only(bottom: 16),
            children: [
              RecordDetails(
                  book: book,
                  game: game,
                  onLongPressHistory: onLongPressHistory,
                  onLongPressOwnership: onLongPressOwnership),
              if (item != null)
                Align(
                  alignment: Alignment.centerLeft,
                  child: Wrap(spacing: 8, children: [
                    for (final action in _repairs(context, ref, item))
                      TextButton.icon(onPressed: action.run, icon: Icon(action.icon), label: Text(action.label)),
                  ]),
                ),
            ],
          ),
        ),
      ],
    );
  }

  /// Rarely needed: when the record itself is wrong or poor.
  List<RecordAction> _repairs(BuildContext context, WidgetRef ref, FamilyItem item) {
    String t(String fr, String en) => familyText(context, fr, en);
    final game = item.isGame;
    final numbered = RecordRefreshService.isBookCode(book.isbn);
    return [
      if (!game && numbered)
        (icon: Icons.sync, label: t('Actualiser la fiche', 'Refresh the record'), run: () => refreshRecord(context, ref, book)),
      // Without ISBN, the volume number is enough to find the book.
      if (!game && !numbered && book.collectionName != null && book.collectionNumber != null)
        (
          icon: Icons.sync,
          label: t('Compléter la série', 'Complete the series'),
          run: () => completeSeries(Navigator.of(context, rootNavigator: true), book.collectionName!),
        ),
      // Saved on the wrong side. A book with a type is surely a book.
      if (game || (item.classes.kind == null && book.collectionName == null))
        (
          icon: game ? Icons.menu_book_outlined : Icons.casino_outlined,
          label: game ? t('C\'est un livre', 'It is a book') : t('C\'est un jeu', 'It is a game'),
          run: () => ref.read(familyLibraryProvider).setIsGame(book.id, !game),
        ),
    ];
  }

  /// The menu at the top right.
  static List<RecordGroup> groups(BuildContext context, WidgetRef ref, Book book, FamilyItem item,
      {required VoidCallback onReread, required VoidCallback onDelete}) {
    String t(String fr, String en) => familyText(context, fr, en);
    final library = ref.read(familyLibraryProvider);
    final data = ref.read(familyDataProvider).value;
    final stored = data?.items.where((i) => i.book.id == book.id).firstOrNull;
    final game = item.isGame;
    final read = book.status == ReadingStatus.read;
    final place = placeActions(context, ref, item);
    final shared = ref.read(familySyncProvider).config != null;
    final together = ref.read(readTogetherProvider).value?.contains(book.id) ?? false;
    final leaving = {Icons.outbox_outlined, Icons.remove_shopping_cart_outlined};
    return [
      (
        game ? t('Jouer', 'Playing') : t('Lecture', 'Reading'),
        [
          if (shared && !item.isPrivate && !(together && read))
            (
              icon: Icons.people_outline,
              label: game ? t('On y a joué ensemble', 'We played it together') : t('On l\'a lu ensemble', 'We read it together'),
              run: () => readTogether(context, ref, book),
            ),
          if (data != null && stored != null)
            for (final member in adviceFor(data, [stored]))
              (
                icon: stored.advisedTo.contains(member) ? Icons.check : Icons.send_outlined,
                label: stored.advisedTo.contains(member)
                    ? t('Conseillé à $member (redire)', 'Advised to $member (again)')
                    : t('Conseiller à $member', 'Advise to $member'),
                run: () async {
                  final messenger = ScaffoldMessenger.of(context);
                  final done = t('Dans la pile de $member à la prochaine synchronisation', 'In $member\'s pile at the next sync');
                  await library.advise([book.id], member);
                  if (messenger.mounted) messenger.showSnackBar(SnackBar(content: Text(done)));
                },
              ),
          if (!game && read) (icon: Icons.replay, label: t('Relire', 'Read it again'), run: onReread),
          if (!game && book.status == ReadingStatus.reading)
            (icon: Icons.stop_circle_outlined, label: t('J\'abandonne', 'I give up'), run: () => library.giveUp(book.id)),
        ]
      ),
      (
        t('Rangement', 'Where it goes'),
        [
          for (final a in [...place.main.skip(RecordButtons.shown(item)), ...place.more])
            if (!leaving.contains(a.icon)) a,
          if (!game)
            (
              icon: Icons.category_outlined,
              label: t('Type et genre', 'Type and genre'),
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
          if (!game)
            (
              icon: Icons.hub_outlined,
              label: universeAction(context, data?.universes[book.id]),
              run: () => chooseUniverse(context, library, {book.id}),
            ),
          if (game) ...gameLinkActions(context, ref, item),
          if (item.home case final home?)
            (
              icon: Icons.home_outlined,
              label: t('Changer de maison ($home)', 'Change house ($home)'),
              run: () async {
                final homes = {for (final i in (await library.load()).items) ?i.home};
                if (!context.mounted) return;
                final chosen = await askHome(context, known: [...homes, ref.read(hereProvider)], current: home);
                if (chosen != null) await library.setHome(book.id, chosen);
              },
            ),
          if (shared)
            (
              icon: Icons.card_giftcard,
              label: stored?.surprise == null
                  ? t('Cadeau surprise', 'Surprise present')
                  : t('Changer la date de la surprise', 'Change the date of the surprise'),
              run: () => wrapSurprise(context, ref, book, stored?.surprise),
            ),
          (
            icon: item.isPrivate ? Icons.lock_open : Icons.lock_outline,
            label: item.isPrivate ? t('Partager à nouveau', 'Share again') : t('Garder pour moi', 'Keep to myself'),
            run: () async {
              if (!item.isPrivate && !await confirmPrivate(context, 1)) return;
              await library.setPrivate(book.id, !item.isPrivate);
            },
          ),
        ]
      ),
      (
        t('Départ', 'Leaving'),
        [
          if (item.isOwned)
            (
              icon: item.forSale ? Icons.sell : Icons.sell_outlined,
              label: item.forSale
                  ? t('Retirer de la liste à vendre', 'Take off the list to sell')
                  : t('Mettre à vendre', 'Put on the list to sell'),
              run: () => library.setForSale(book.id, !item.forSale),
            ),
          for (final a in place.more)
            if (leaving.contains(a.icon)) a,
          (icon: Icons.delete_outline, label: t('Supprimer la fiche', 'Delete the record'), run: onDelete),
        ]
      ),
    ];
  }

  static Future<void> showMenu(BuildContext context, List<RecordGroup> groups) async {
    // Run once the sheet is closed, from the page.
    final chosen = await showModalBottomSheet<RecordAction>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (context) => SafeArea(
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.8),
          child: ListView(
            shrinkWrap: true,
            children: [
              for (final (title, actions) in groups)
                if (actions.isNotEmpty) ...[
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                    child: Text(title,
                        style: Theme.of(context)
                            .textTheme
                            .titleSmall
                            ?.copyWith(color: Theme.of(context).colorScheme.onPrimaryContainer)),
                  ),
                  for (final action in actions)
                    ListTile(
                        visualDensity: VisualDensity.compact,
                        leading: Icon(action.icon),
                        title: Text(action.label),
                        onTap: () => Navigator.pop(context, action)),
                ],
            ],
          ),
        ),
      ),
    );
    chosen?.run();
  }
}

/// Three buttons at most: read, my pile, and what the place of the book calls
/// for.
class RecordButtons extends ConsumerWidget {
  final Book book;
  final FamilyItem item;
  final bool piled;
  const RecordButtons({super.key, required this.book, required this.item, this.piled = false});

  /// How many of the main actions are buttons; the others are in the menu.
  static int shown(FamilyItem item) => switch (item.place) {
        ItemPlace.owned || ItemPlace.lent || ItemPlace.borrowed => 1,
        _ => 2,
      };

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    String t(String fr, String en) => familyText(context, fr, en);
    final library = ref.read(familyLibraryProvider);
    final game = item.isGame;
    final read = book.status == ReadingStatus.read;
    final pile = !game &&
        const {ItemPlace.owned, ItemPlace.lent, ItemPlace.borrowed}.contains(item.place) &&
        (piled || book.status == ReadingStatus.wantToRead);
    final buttons = [
      RecordButton(
          icon: read ? Icons.check_circle : Icons.check,
          label: game ? t('Joué', 'Played') : t('Lu', 'Read'),
          selected: read,
          onTap: () => toggleRead(context, ref, book, read: !read, game: game)),
      if (pile)
        RecordButton(
            icon: piled ? Icons.playlist_add_check : Icons.playlist_add,
            label: t('Ma pile', 'My pile'),
            selected: piled,
            onTap: () => piled ? library.removeFromPile(book.id) : library.addToPile([book.id])),
      for (final action in placeActions(context, ref, item).main.take(shown(item)))
        RecordButton(
            icon: action.icon,
            label: action.label,
            filled: action.label == trackingDone(context, item.place)?.label,
            onTap: action.run),
    ];
    return Row(children: [
      for (final (i, button) in buttons.indexed) ...[if (i > 0) const SizedBox(width: 8), Expanded(child: button)],
    ]);
  }
}

/// An icon above a short text, wide enough for a thumb.
class RecordButton extends StatelessWidget {
  final IconData icon;
  final String label;
  final bool selected;

  /// Coloured as in the lists of what waits.
  final bool filled;
  final VoidCallback onTap;
  const RecordButton(
      {super.key,
      required this.icon,
      required this.label,
      this.selected = false,
      this.filled = false,
      required this.onTap});

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final color = selected
        ? colors.onPrimaryContainer
        : filled
            ? colors.onSecondaryContainer
            : colors.onSurface;
    return Semantics(
      button: true,
      selected: selected,
      child: Material(
        color: selected
            ? colors.primaryContainer
            : filled
                ? colors.secondaryContainer
                : colors.surfaceContainerHigh,
        borderRadius: BorderRadius.circular(16),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 10),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(icon, color: color),
                const SizedBox(height: 4),
                FittedBox(fit: BoxFit.scaleDown, child: Text(label, maxLines: 1, style: TextStyle(color: color))),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _Row extends StatelessWidget {
  final IconData icon;
  final String title;
  final String? text;
  final VoidCallback onTap;
  const _Row({required this.icon, required this.title, required this.text, required this.onTap});

  @override
  Widget build(BuildContext context) => ListTile(
        contentPadding: EdgeInsets.zero,
        leading: Icon(icon),
        title: Text(title, maxLines: 4, overflow: TextOverflow.ellipsis),
        subtitle: text == null || text!.isEmpty ? null : Text(text!),
        trailing: const Icon(Icons.chevron_right),
        onTap: onTap,
      );
}

/// Three lines of the summary, and the rest in place.
class _Description extends StatefulWidget {
  final String text;
  const _Description(this.text);

  @override
  State<_Description> createState() => _DescriptionState();
}

class _DescriptionState extends State<_Description> {
  bool _open = false;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(widget.text, maxLines: _open ? null : 3, overflow: _open ? null : TextOverflow.ellipsis),
            if (widget.text.length > 140)
              TextButton(
                style: TextButton.styleFrom(padding: EdgeInsets.zero),
                onPressed: () => setState(() => _open = !_open),
                child: Text(_open
                    ? familyText(context, 'Réduire', 'Less')
                    : familyText(context, 'Lire la suite', 'Read more')),
              ),
          ],
        ),
      );
}
