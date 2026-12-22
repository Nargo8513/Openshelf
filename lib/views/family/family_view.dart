import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../controllers/database_provider.dart';
import '../../controllers/family_library_controller.dart';
import '../../controllers/family_sync_controller.dart';
import '../../controllers/library_grouping_controller.dart';
import '../../services/family_library.dart';
import '../../services/database.dart' show ReadingStatus;
import '../../utils/book_groups.dart';
import '../../utils/text_fold.dart';
import '../../widgets/book_cover.dart';
import '../book_detail/book_detail_view.dart';
import '../settings/sections/family_section.dart' show familyText;
import 'add_scan_view.dart' show scanAndBorrow;
import 'family_add_flow.dart' show addVolumes;
import 'family_dialogs.dart';
import 'group_books_view.dart';
import 'loan_flow.dart';
import 'pile_view.dart';
import 'series_check.dart';
import 'sync_status.dart';

enum _Section { pile, returning, series, wish, lent, sale }

/// What waits: loans to give back, the pile, new volumes. Each line opens its
/// own page.
class FamilyView extends ConsumerWidget {
  const FamilyView({super.key});

  static List<FamilyItem> _at(FamilyData family, ItemPlace place) =>
      [for (final i in family.items) if (i.place == place) i];

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final data = ref.watch(familyDataProvider);
    String t(String fr, String en) => familyText(context, fr, en);
    return Scaffold(
      appBar: AppBar(title: Text(t('Suivi', 'Tracking')), actions: const [SyncAlert(), SizedBox(width: 8)]),
      body: data.when(
        skipLoadingOnReload: true,
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => Center(child: Text('$e')),
        data: (family) => PullToSync(child: _overview(context, family)),
      ),
    );
  }

  Widget _overview(BuildContext context, FamilyData family) {
    String t(String fr, String en) => familyText(context, fr, en);
    final colors = Theme.of(context).colorScheme;
    final now = DateTime.now();
    final reading = [for (final i in family.items) if (!i.isGame && i.book.status == ReadingStatus.reading) i];
    final borrowed = _at(family, ItemPlace.borrowed);
    final lent = _at(family, ItemPlace.lent);
    final wishes = _at(family, ItemPlace.wish);
    final pile = family.pile;
    final late = borrowed.where((i) => i.isLate(now)).length;
    final dates = [for (final i in borrowed) if (!i.isLate(now)) ?i.due]..sort();
    final next = dates.firstOrNull;
    final fresh = wishes.where((i) => i.isNewVolume).length;
    final incomplete = family.series.where((s) => s.missing.isNotEmpty).length;
    final sale = family.items.where((i) => i.forSale).length;

    Widget line(_Section section, IconData icon, String title, int count, String? text, {bool alert = false}) => ListTile(
          leading: Icon(icon, color: alert ? colors.error : null),
          title: Text(title),
          subtitle: text == null
              ? null
              : Text(text, style: alert ? TextStyle(color: colors.error, fontWeight: FontWeight.bold) : null),
          trailing: Row(mainAxisSize: MainAxisSize.min, children: [
            if (count > 0) Text('$count', style: Theme.of(context).textTheme.titleMedium),
            const Icon(Icons.chevron_right),
          ]),
          onTap: () => Navigator.push(
              context, MaterialPageRoute<void>(builder: (_) => _SectionPage(section: section, title: title))),
        );

    return ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.only(bottom: 32),
      children: [
        for (final item in reading.take(3))
          _ItemTile(
            item,
            subtitle: Text([
              t('En cours', 'Reading'),
              if ((item.book.currentPage ?? 0) > 0)
                (item.book.totalPages ?? 0) > 0
                    ? t('page ${item.book.currentPage} sur ${item.book.totalPages}',
                        'page ${item.book.currentPage} of ${item.book.totalPages}')
                    : 'page ${item.book.currentPage}',
            ].join(' · ')),
            trailing: const Icon(Icons.chevron_right),
          ),
        if (reading.isNotEmpty) const Divider(height: 1),
        line(
            _Section.returning,
            Icons.assignment_return_outlined,
            t('À rendre', 'To return'),
            borrowed.length,
            [
              if (late > 0) t('$late en retard', '$late overdue'),
              if (next != null)
                t('${dates.where((d) => d == next).length} pour le ${formatDay(context, next)}',
                    '${dates.where((d) => d == next).length} due on ${formatDay(context, next)}'),
              if (borrowed.isEmpty) t('Rien à rendre', 'Nothing to return'),
            ].join(' · '),
            alert: late > 0),
        line(_Section.pile, Icons.playlist_play, t('Ma pile', 'My pile'), pile.length,
            pile.isEmpty ? t('Vide', 'Empty') : t('Ensuite : ${pile.first.book.title}', 'Next: ${pile.first.book.title}')),
        line(_Section.series, Icons.library_books_outlined, t('Mes séries', 'Series'), family.series.length,
            incomplete == 0 ? null : t('$incomplete incomplète(s)', '$incomplete not complete')),
        line(_Section.wish, Icons.shopping_cart_outlined, t('À acheter', 'To buy'), wishes.length,
            fresh == 0 ? null : t('$fresh nouveau(x) tome(s)', '$fresh new volume(s)')),
        line(_Section.lent, Icons.handshake_outlined, t('Prêtés', 'Lent out'), lent.length,
            lent.isEmpty ? null : {for (final i in lent) i.person ?? '?'}.join(', ')),
        line(_Section.sale, Icons.sell_outlined, t('À vendre', 'To sell'), sale, null),
      ],
    );
  }
}

/// One list of its own, kept up to date.
class _SectionPage extends ConsumerWidget {
  final _Section section;
  final String title;
  const _SectionPage({required this.section, required this.title});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    String t(String fr, String en) => familyText(context, fr, en);
    final family = ref.watch(familyDataProvider).value;
    return Scaffold(
      appBar: AppBar(title: Text(title), actions: const [SyncAlert(), SizedBox(width: 8)]),
      body: family == null
          ? const Center(child: CircularProgressIndicator())
          : PullToSync(
              child: switch (section) {
                _Section.pile => PileTab(family),
                _Section.series => _SeriesList(family),
                _Section.returning => _ItemList(
                    FamilyView._at(family, ItemPlace.borrowed),
                    empty: t('Rien à rendre.', 'Nothing to return.'),
                    returned: FamilyView._at(family, ItemPlace.returned),
                  ),
                _Section.wish => _WishList(family),
                _Section.lent =>
                  _ItemList(FamilyView._at(family, ItemPlace.lent), empty: t('Rien de prêté.', 'Nothing lent out.')),
                _Section.sale => _SaleList(family),
              },
            ),
    );
  }
}

class _Empty extends StatelessWidget {
  final String text;
  const _Empty(this.text);

  @override
  Widget build(BuildContext context) => ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      children: [Padding(padding: const EdgeInsets.all(32), child: Text(text, textAlign: TextAlign.center))]);
}

class _ItemTile extends StatelessWidget {
  final FamilyItem item;
  final Widget? subtitle;
  final Widget? trailing;
  const _ItemTile(this.item, {this.subtitle, this.trailing});

  @override
  Widget build(BuildContext context) => ListTile(
        leading: BookCover(
            coverPath: item.book.coverPath,
            coverUrl: item.book.coverUrl,
            width: 40,
            height: 56,
            borderRadius: BorderRadius.circular(4)),
        title: Text(item.book.title),
        subtitle: subtitle,
        trailing: trailing,
        onTap: () =>
            Navigator.push(context, MaterialPageRoute<void>(builder: (_) => BookDetailView(book: item.book))),
      );
}

/// Books and games we no longer want. The volumes of a series go together.
class _SaleList extends ConsumerWidget {
  final FamilyData family;
  const _SaleList(this.family);

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    String t(String fr, String en) => familyText(context, fr, en);
    final items = [for (final i in family.items) if (i.forSale) i];
    if (items.isEmpty) {
      return _Empty(t('Rien à vendre. Sur la fiche de ce que vous ne voulez plus : menu ⋮, puis « Mettre à vendre ».',
          'Nothing to sell. On the record of what you no longer want: menu ⋮, then "Put on the list to sell".'));
    }
    final library = ref.read(familyLibraryProvider);

    Future<void> part(List<FamilyItem> group) async {
      final answer =
          await askParting(context, count: group.length, suggestions: knownPeople(family), given: false);
      if (answer == null) return;
      await ref.read(databaseProvider).transaction(() async {
        for (final i in group) {
          await library.partWith(i.book.id, given: answer.given, person: answer.person);
        }
      });
    }

    Widget tile(List<FamilyItem> group) {
      final first = group.first;
      final several = group.length > 1;
      return ListTile(
        leading: BookCover(
            coverPath: first.book.coverPath,
            coverUrl: first.book.coverUrl,
            width: 40,
            height: 56,
            borderRadius: BorderRadius.circular(4)),
        title: Text(several ? first.book.collectionName! : first.book.title),
        subtitle: Text([
          if (several)
            t('Tomes ', 'Volumes ') +
                numberRanges([for (final i in group) i.book.collectionNumber!], to: t(' à ', ' to ')),
          ...{for (final i in group) ?placeLabel(context, i)},
          ...{for (final i in group) ?i.home},
        ].join(' · ')),
        onTap: () => Navigator.push(
            context,
            MaterialPageRoute<void>(
                builder: (_) =>
                    several ? SeriesBooksView(name: first.book.collectionName!) : BookDetailView(book: first.book))),
        trailing: PopupMenuButton<bool>(
          onSelected: (gone) async {
            if (gone) return part(group);
            for (final i in group) {
              await library.setForSale(i.book.id, false);
            }
          },
          itemBuilder: (context) => [
            PopupMenuItem(value: true, child: Text(t('Vendu ou offert', 'Sold or given away'))),
            PopupMenuItem(value: false, child: Text(t('On le garde', 'We keep it'))),
          ],
        ),
      );
    }

    List<Widget> section(String title, List<FamilyItem> content) {
      if (content.isEmpty) return const [];
      final groups = <String, List<FamilyItem>>{};
      for (final i in content) {
        final name = i.book.collectionName;
        final key = name == null || i.book.collectionNumber == null ? '#${i.book.id}' : name.trim().toLowerCase();
        groups.putIfAbsent(key, () => []).add(i);
      }
      return [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
          child: Text('$title (${content.length})', style: Theme.of(context).textTheme.titleMedium),
        ),
        for (final group in groups.values) tile(group),
      ];
    }

    return ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.only(bottom: 32),
      children: [
        ...section(t('Livres', 'Books'), [for (final i in items) if (!i.isGame) i]),
        ...section(t('Jeux', 'Games'), [for (final i in items) if (i.isGame) i]),
      ],
    );
  }
}

/// Loans grouped by person, the earliest due date first.
class _ItemList extends ConsumerWidget {
  final List<FamilyItem> items;
  final String empty;

  /// What was borrowed before. Null for our own books, lent to others.
  final List<FamilyItem>? returned;
  const _ItemList(this.items, {required this.empty, this.returned});

  /// Volumes of one series lent together, with the same return date.
  static List<List<FamilyItem>> _series(List<FamilyItem> items) {
    final groups = <(String, DateTime?), List<FamilyItem>>{};
    for (final item in items) {
      final name = item.book.collectionName;
      if (name == null || item.book.collectionNumber == null) continue;
      groups.putIfAbsent((name, item.due), () => []).add(item);
    }
    return [for (final g in groups.values) if (g.length > 1) g];
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    String t(String fr, String en) => familyText(context, fr, en);
    final before = returned;
    final borrowing = before != null;
    final top = [
      if (borrowing)
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
          child: Wrap(spacing: 8, children: [
            FilledButton.tonalIcon(
                onPressed: () => scanAndBorrow(Navigator.of(context, rootNavigator: true)),
                icon: const Icon(Icons.local_library_outlined),
                label: Text(t('Emprunter', 'Borrow'))),
            if (items.isNotEmpty)
              OutlinedButton.icon(
                  onPressed: () => scanAndReturn(Navigator.of(context, rootNavigator: true)),
                  icon: const Icon(Icons.qr_code_scanner),
                  label: Text(t('Rendre', 'Return'))),
          ]),
        ),
    ];
    final history = [
      if (borrowing && before.isNotEmpty)
        ListTile(
          leading: const Icon(Icons.history),
          title: Text(t('Déjà rendus (${before.length})', 'Returned before (${before.length})')),
          trailing: const Icon(Icons.chevron_right),
          onTap: () => Navigator.push(context, MaterialPageRoute<void>(builder: (_) => _ReturnedView(before))),
        ),
    ];
    if (items.isEmpty) {
      return borrowing
          ? ListView(physics: const AlwaysScrollableScrollPhysics(), children: [
              ...top,
              Padding(padding: const EdgeInsets.all(32), child: Text(empty, textAlign: TextAlign.center)),
              ...history,
            ])
          : _Empty(empty);
    }
    final library = ref.read(familyLibraryProvider);
    final now = DateTime.now();
    final far = DateTime(9999);
    final groups = <String, List<FamilyItem>>{};
    for (final item in items) {
      groups.putIfAbsent(item.person ?? '?', () => []).add(item);
    }
    for (final group in groups.values) {
      group.sort((a, b) => (a.due ?? far).compareTo(b.due ?? far));
    }
    final people = groups.keys.toList()
      ..sort((a, b) {
        final byDue = (groups[a]!.first.due ?? far).compareTo(groups[b]!.first.due ?? far);
        return byDue != 0 ? byDue : a.toLowerCase().compareTo(b.toLowerCase());
      });
    final error = Theme.of(context).colorScheme.error;
    return ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.only(bottom: 32),
      children: [
        ...top,
        for (final person in people) ...[
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 4, 4),
            child: Row(
              children: [
                Expanded(
                    child: Text('$person (${groups[person]!.length})', style: Theme.of(context).textTheme.titleMedium)),
                if (borrowing)
                  PopupMenuButton<bool>(
                    tooltip: t('Tout rendre ou prolonger', 'Return all or extend'),
                    onSelected: (all) =>
                        all ? returnAll(context, ref, groups[person]!) : extendLoans(context, ref, groups[person]!),
                    itemBuilder: (context) => [
                      PopupMenuItem(value: false, child: Text(t('Prolonger', 'Extend'))),
                      PopupMenuItem(value: true, child: Text(t('Tout rendre', 'Return all'))),
                    ],
                  ),
              ],
            ),
          ),
          for (final series in _series(groups[person]!))
            ListTile(
              leading: BookCover(
                  coverPath: series.first.book.coverPath,
                  coverUrl: series.first.book.coverUrl,
                  width: 40,
                  height: 56,
                  borderRadius: BorderRadius.circular(4)),
              title: Text(series.first.book.collectionName!),
              subtitle: Text([
                familyText(context, 'Tomes ', 'Volumes ') +
                    numberRanges([for (final i in series) i.book.collectionNumber!], to: familyText(context, ' à ', ' to ')),
                if (series.first.due case final due?)
                  series.first.isLate(now)
                      ? familyText(context, 'En retard : ${formatDay(context, due)}', 'Overdue: ${formatDay(context, due)}')
                      : familyText(context, 'Retour le ${formatDay(context, due)}', 'Due on ${formatDay(context, due)}'),
              ].join('\n'), style: series.first.isLate(now) ? TextStyle(color: error, fontWeight: FontWeight.bold) : null),
              trailing: TextButton(
                onPressed: () async {
                  for (final i in series) {
                    await (i.place == ItemPlace.borrowed ? library.giveBack(i.book.id) : library.recover(i.book.id));
                  }
                },
                child: Text(series.first.place == ItemPlace.borrowed
                    ? familyText(context, 'Rendus', 'Returned')
                    : familyText(context, 'Récupérés', 'Got them back')),
              ),
              onTap: () => Navigator.push(context,
                  MaterialPageRoute<void>(builder: (_) => SeriesBooksView(name: series.first.book.collectionName!))),
            ),
          for (final item in groups[person]!.where((i) => !_series(groups[person]!).any((s) => s.contains(i))))
            _ItemTile(
              item,
              subtitle: item.due == null
                  ? (item.since == null
                      ? null
                      : Text(familyText(context, 'Depuis le ${formatDay(context, item.since!)}',
                          'Since ${formatDay(context, item.since!)}')))
                  : Text(
                      item.isLate(now)
                          ? familyText(context, 'En retard : ${formatDay(context, item.due!)}',
                              'Overdue: ${formatDay(context, item.due!)}')
                          : familyText(context, 'Retour le ${formatDay(context, item.due!)}',
                              'Due on ${formatDay(context, item.due!)}'),
                      style: item.isLate(now) ? TextStyle(color: error, fontWeight: FontWeight.bold) : null,
                    ),
              trailing: TextButton(
                onPressed: () => item.place == ItemPlace.borrowed
                    ? library.giveBack(item.book.id)
                    : library.recover(item.book.id),
                child: Text(item.place == ItemPlace.borrowed
                    ? familyText(context, 'Rendu', 'Returned')
                    : familyText(context, 'Récupéré', 'Got it back')),
              ),
            ),
        ],
        ...history,
      ],
    );
  }
}

/// Everything that was borrowed and given back, the latest first.
class _ReturnedView extends StatelessWidget {
  final List<FamilyItem> items;
  const _ReturnedView(this.items);

  @override
  Widget build(BuildContext context) {
    final sorted = [...items]..sort((a, b) => (b.since ?? DateTime(0)).compareTo(a.since ?? DateTime(0)));
    return Scaffold(
      appBar: AppBar(title: Text(familyText(context, 'Déjà rendus', 'Returned before'))),
      body: ListView.builder(
        itemCount: sorted.length,
        itemBuilder: (context, index) {
          final item = sorted[index];
          return _ItemTile(
            item,
            subtitle: Text([
              ?item.person,
              if (item.since case final day?) familyText(context, 'rendu le ${formatDay(context, day)}', 'returned on ${formatDay(context, day)}'),
              if (item.readByMe) familyText(context, 'lu', 'read'),
            ].join(' · ')),
          );
        },
      ),
    );
  }
}

enum _WishFilter { all, books, games }

class _WishList extends ConsumerStatefulWidget {
  final FamilyData family;
  const _WishList(this.family);

  @override
  ConsumerState<_WishList> createState() => _WishListState();
}

class _WishListState extends ConsumerState<_WishList> {
  _WishFilter _filter = _WishFilter.all;

  Widget _wish(FamilyItem item) {
    String t(String fr, String en) => familyText(context, fr, en);
    final library = ref.read(familyLibraryProvider);
    final me = ref.watch(familySyncProvider.select((s) => s.config?.name));
    return _ItemTile(
      item,
      subtitle: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        if (item.isNewVolume) Text(t('Nouveau, d\'après la BnF', 'New, says the BnF')),
        Wrap(
          spacing: 6,
          children: [
            for (final member in {?me, ...widget.family.members, ...item.wantedBy})
              FilterChip(
                label: Text(member),
                visualDensity: VisualDensity.compact,
                selected: item.wantedBy.contains(member),
                onSelected: (v) => library.setWantedBy(item.book.id, member, v),
              ),
          ],
        ),
      ]),
      trailing: Row(mainAxisSize: MainAxisSize.min, children: [
        TextButton(
            onPressed: () => library.markBought(item.book.id, home: ref.read(hereProvider)),
            child: Text(t('Acheté', 'Bought'))),
        if (item.isNewVolume)
          IconButton(
              icon: const Icon(Icons.close),
              tooltip: t('Pas intéressé', 'Not interested'),
              onPressed: () => ref.read(databaseProvider).bookDao.deleteBook(item.book.id, pruneEnabled: false)),
      ]),
    );
  }

  @override
  Widget build(BuildContext context) {
    String t(String fr, String en) => familyText(context, fr, en);
    final wishes = [for (final i in widget.family.items) if (i.place == ItemPlace.wish) i]
      ..sort((a, b) => naturalKey(a.book.title).compareTo(naturalKey(b.book.title)));
    final incomplete = [for (final s in widget.family.series) if (s.missing.isNotEmpty) s];
    if (wishes.isEmpty && incomplete.isEmpty) {
      return _Empty(t('La liste est vide. Scanne un livre ou un jeu, puis coche « À acheter ».',
          'The list is empty. Scan a book or a game, then choose "To buy".'));
    }
    final shown = [
      for (final i in wishes)
        if (_filter == _WishFilter.all || i.isGame == (_filter == _WishFilter.games)) i,
    ];
    final groups = <String, List<FamilyItem>>{};
    for (final i in shown) {
      final name = i.book.collectionName;
      final key = i.isGame || name == null || i.book.collectionNumber == null ? '#${i.book.id}' : foldText(name);
      groups.putIfAbsent(key, () => []).add(i);
    }
    for (final group in groups.values) {
      if (group.length > 1) group.sort((a, b) => a.book.collectionNumber!.compareTo(b.book.collectionNumber!));
    }
    return ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.only(bottom: 32),
      children: [
        if (incomplete.isNotEmpty)
          ListTile(
            leading: const Icon(Icons.checklist),
            title: Text(t('Tomes manquants', 'Missing volumes')),
            subtitle: Text(t('${incomplete.length} série(s), à ouvrir en librairie',
                '${incomplete.length} series, to open at the bookshop')),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => Navigator.push(
                context, MaterialPageRoute<void>(builder: (_) => const MissingVolumesView())),
          ),
        if (wishes.isNotEmpty) Padding(
          padding: const EdgeInsets.all(16),
          child: Wrap(
            spacing: 8,
            children: [
              for (final (filter, label) in [
                (_WishFilter.all, t('Tout', 'All')),
                (_WishFilter.books, t('Livres', 'Books')),
                (_WishFilter.games, t('Jeux', 'Games')),
              ])
                ChoiceChip(
                    label: Text(label), selected: _filter == filter, onSelected: (_) => setState(() => _filter = filter)),
            ],
          ),
        ),
        for (final group in groups.values)
          if (group.length == 1)
            _wish(group.single)
          else
            ExpansionTile(
              leading: BookCover(
                  coverPath: group.first.book.coverPath,
                  coverUrl: group.first.book.coverUrl,
                  width: 40,
                  height: 56,
                  borderRadius: BorderRadius.circular(4)),
              title: Text(group.first.book.collectionName!),
              subtitle: Text([
                t('Tomes ', 'Volumes ') +
                    numberRanges([for (final i in group) i.book.collectionNumber!], to: t(' à ', ' to ')),
                if (group.any((i) => i.isNewVolume)) t('Nouveau, d\'après la BnF', 'New, says the BnF'),
              ].join('\n')),
              children: [
                for (final item in group) _wish(item),
                if (group.any((i) => i.isNewVolume))
                  TextButton.icon(
                      onPressed: () => stopFollowing(context, ref, group.first.book.collectionName!),
                      icon: const Icon(Icons.notifications_off_outlined),
                      label: Text(t('On ne suit plus cette série', 'Stop following this series'))),
              ],
            ),
      ],
    );
  }
}

class _SeriesList extends ConsumerWidget {
  final FamilyData family;
  const _SeriesList(this.family);

  static String _progress(BuildContext context, SeriesInfo series, SeriesProgress p) {
    final of = series.total == null ? '' : familyText(context, ' sur ${series.total}', ' of ${series.total}');
    if (p.last == 0) return familyText(context, 'pas commencé', 'not started');
    if (p.next == null) {
      return series.finished
          ? familyText(context, 'terminé$of', 'finished$of')
          : familyText(context, 'à jour, tome ${p.last}$of', 'up to date, volume ${p.last}$of');
    }
    return familyText(context, 'lu jusqu\'au tome ${p.last}$of', 'read up to volume ${p.last}$of');
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    String t(String fr, String en) => familyText(context, fr, en);
    final addButton = Padding(
      padding: const EdgeInsets.all(16),
      child: OutlinedButton.icon(
        onPressed: () => addVolumes(Navigator.of(context, rootNavigator: true)),
        icon: const Icon(Icons.playlist_add),
        label: Text(t('Ajouter des tomes', 'Add volumes')),
      ),
    );
    if (family.series.isEmpty) {
      return ListView(physics: const AlwaysScrollableScrollPhysics(), children: [
        addButton,
        Padding(padding: const EdgeInsets.all(32), child: Text(t('Aucune série. Mets une collection et un numéro de tome sur tes livres, ou ajoute plusieurs tomes d\'un coup.',
            'No series yet. Set a collection and a volume number on your books, or add several volumes at once.'), textAlign: TextAlign.center)),
      ]);
    }
    return ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      children: [
        addButton,
        for (final series in family.series) ...[
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 8, 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: InkWell(
                        onTap: () => Navigator.push(
                            context, MaterialPageRoute<void>(builder: (_) => SeriesBooksView(name: series.name))),
                        child: Text(series.name, style: Theme.of(context).textTheme.titleMedium),
                      ),
                    ),
                    SeriesMenu(series),
                  ],
                ),
                if (seriesStateText(context, series) case final text?) text,
                SeriesFinished(series),
                Text(t('Moi : ', 'Me: ') + _progress(context, series, series.mine)),
                if (series.mine.gaps.isNotEmpty)
                  Text(t('Tomes sautés : ', 'Skipped volumes: ') + series.mine.gaps.take(20).join(', '),
                      style: TextStyle(color: Theme.of(context).colorScheme.error)),
                for (final member in family.members)
                  Text('$member : ${_progress(context, series, series.progressOf(member))}'),
                if (series.mine.next case final next?) _NextVolume(series, next),
              ],
            ),
          ),
          const Divider(height: 1),
        ],
      ],
    );
  }
}

class _NextVolume extends ConsumerWidget {
  final SeriesInfo series;
  final int number;
  const _NextVolume(this.series, this.number);

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    String t(String fr, String en) => familyText(context, fr, en);
    final item = series.volume(number);
    final missing = item == null || item.place == ItemPlace.returned || item.place == ItemPlace.gone;
    final where = missing
        ? t('à trouver', 'to find')
        : item.place == ItemPlace.owned
            ? item.home?.replaceFirst('C', 'c') ?? t('en numérique', 'as an e-book')
            : placeLabel(context, item)!;
    return Padding(
      padding: const EdgeInsets.only(top: 4),
      child: Wrap(
        spacing: 8,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Text(t('Prochain : tome $number, $where', 'Next: volume $number, $where'),
              style: const TextStyle(fontWeight: FontWeight.bold)),
          if (missing)
            TextButton(
              onPressed: () {
                final library = ref.read(familyLibraryProvider);
                final me = ref.read(familySyncProvider).config?.name;
                if (item != null) {
                  library.addWish(item.book.id, member: me);
                } else {
                  library.addVolumes(series.name,
                      author: series.author, from: number, to: number, read: false, wish: true, member: me);
                }
              },
              child: Text(t('Mettre dans À acheter', 'Add to wish list')),
            ),
        ],
      ),
    );
  }
}
