import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../controllers/database_provider.dart';
import '../../controllers/family_library_controller.dart';
import '../../controllers/family_sync_controller.dart';
import '../../controllers/library_grouping_controller.dart';
import '../../services/family_library.dart';
import '../../utils/book_groups.dart';
import '../../widgets/book_cover.dart';
import '../book_detail/book_detail_view.dart';
import '../settings/sections/family_section.dart' show familyText;
import 'family_add_flow.dart';
import 'family_dialogs.dart';
import 'group_books_view.dart';
import 'loan_flow.dart';
import 'pile_view.dart';
import 'series_check.dart';

/// Reading pile, series in progress, loans both ways and the wish list.
class FamilyView extends ConsumerWidget {
  const FamilyView({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final data = ref.watch(familyDataProvider);
    String t(String fr, String en) => familyText(context, fr, en);
    return DefaultTabController(
      length: 6,
      child: Scaffold(
        appBar: AppBar(
          title: Text(t('Suivi', 'Tracking')),
          bottom: TabBar(
            isScrollable: true,
            tabAlignment: TabAlignment.start,
            tabs: [
              Tab(text: t('À lire', 'To read')),
              Tab(text: t('Mes séries', 'Series')),
              Tab(text: t('À rendre', 'To return')),
              Tab(text: t('À acheter', 'To buy')),
              Tab(text: t('Prêtés', 'Lent out')),
              Tab(text: t('À vendre', 'To sell')),
            ],
          ),
        ),
        body: data.when(
          skipLoadingOnReload: true,
          loading: () => const Center(child: CircularProgressIndicator()),
          error: (e, _) => Center(child: Text('$e')),
          data: (family) => TabBarView(
            children: [
              PileTab(family),
              _SeriesList(family),
              _ItemList(
                [for (final i in family.items) if (i.place == ItemPlace.borrowed) i],
                empty: t('Rien à rendre.', 'Nothing to return.'),
                returned: [for (final i in family.items) if (i.place == ItemPlace.returned) i],
              ),
              _WishList(family),
              _ItemList(
                [for (final i in family.items) if (i.place == ItemPlace.lent) i],
                empty: t('Aucun livre prêté.', 'Nothing lent out.'),
              ),
              _SaleList(family),
            ],
          ),
        ),
      ),
    );
  }
}

class _Empty extends StatelessWidget {
  final String text;
  const _Empty(this.text);

  @override
  Widget build(BuildContext context) =>
      Center(child: Padding(padding: const EdgeInsets.all(32), child: Text(text, textAlign: TextAlign.center)));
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
      return _Empty(t('Rien à vendre. Touche « À vendre » sur la fiche de ce que vous ne voulez plus.',
          'Nothing to sell. Tap "To sell" on the record of what you no longer want.'));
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
          ? ListView(children: [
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

  @override
  Widget build(BuildContext context) {
    String t(String fr, String en) => familyText(context, fr, en);
    final wishes = [for (final i in widget.family.items) if (i.place == ItemPlace.wish) i]
      ..sort((a, b) => a.book.title.toLowerCase().compareTo(b.book.title.toLowerCase()));
    final incomplete = [for (final s in widget.family.series) if (s.missing.isNotEmpty) s];
    if (wishes.isEmpty && incomplete.isEmpty) {
      return _Empty(t('La liste est vide. Scanne un livre ou un jeu, puis choisis « À acheter ».',
          'The list is empty. Scan a book or a game, then choose "To buy".'));
    }
    final shown = [
      for (final i in wishes)
        if (_filter == _WishFilter.all || i.isGame == (_filter == _WishFilter.games)) i,
    ];
    final library = ref.read(familyLibraryProvider);
    final me = ref.watch(familySyncProvider.select((s) => s.config?.name));
    return ListView(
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
        for (final item in shown)
          _ItemTile(
            item,
            subtitle: Wrap(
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
            trailing:
                TextButton(onPressed: () => library.markBought(item.book.id, home: ref.read(hereProvider)), child: Text(t('Acheté', 'Bought'))),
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
      return ListView(children: [
        addButton,
        _Empty(t('Aucune série. Mets une collection et un numéro de tome sur tes livres, ou ajoute plusieurs tomes d\'un coup.',
            'No series yet. Set a collection and a volume number on your books, or add several volumes at once.')),
      ]);
    }
    return ListView(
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
                    Expanded(child: Text(series.name, style: Theme.of(context).textTheme.titleMedium)),
                    IconButton(
                      icon: const Icon(Icons.playlist_add),
                      tooltip: t('Ajouter des tomes', 'Add volumes'),
                      onPressed: () => addVolumes(Navigator.of(context, rootNavigator: true), series: series),
                    ),
                    IconButton(
                      icon: const Icon(Icons.sync),
                      tooltip: t('Compléter les fiches', 'Complete records'),
                      onPressed: () => completeSeries(Navigator.of(context, rootNavigator: true), series.name),
                    ),
                    IconButton(
                      icon: const Icon(Icons.fact_check_outlined),
                      tooltip: t('Vérifier la série', 'Check the series'),
                      onPressed: () => checkSeries(context, ref, series),
                    ),
                  ],
                ),
                if (seriesStateText(context, series) case final text?) text,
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
