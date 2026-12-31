import 'dart:math' show max;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../controllers/family_library_controller.dart';
import '../../controllers/family_sync_controller.dart';
import '../../services/family_library.dart';
import '../../services/permission_service.dart';
import '../../services/series_check_service.dart';
import '../../utils/book_groups.dart' show numberRanges;
import '../settings/sections/family_section.dart' show familyText;
import 'family_add_flow.dart' show addVolumes, completeSeries, runWaiting;
import 'family_dialogs.dart';
import 'group_books_view.dart';
import 'universe_dialog.dart';

/// "Complete", "up to date", what is missing, or "borrowed". Null when nobody knows.
Widget? seriesStateText(BuildContext context, SeriesInfo series) {
  String t(String fr, String en) => familyText(context, fr, en);
  final colors = Theme.of(context).colorScheme;
  final (text, color) = switch (series.state) {
    null when series.onlyBorrowed => (t('Emprunté', 'Borrowed'), colors.onSurfaceVariant),
    null => (null, null),
    SeriesState.complete => (t('Série complète', 'Complete'), colors.primary),
    SeriesState.upToDate => (t('À jour : vous avez tout ce qui est paru', 'Up to date: you have every volume out'), colors.primary),
    SeriesState.missing => (
        t('Il manque : ', 'Missing: ') + numberRanges(series.missing, to: t(' à ', ' to ')),
        colors.tertiary
      ),
  };
  return text == null ? null : Text(text, style: TextStyle(color: color, fontWeight: FontWeight.w600));
}

/// Asks the catalogues how many volumes there are. The answer is only a
/// proposal: what is saved is what the reader confirms.
Future<void> checkSeries(BuildContext context, WidgetRef ref, SeriesInfo series) async {
  final library = ref.read(familyLibraryProvider);
  final navigator = Navigator.of(context, rootNavigator: true);
  final manga = series.volumes.values.any((v) => v.any((i) => i.classes.kind == 'Manga'));
  final check = await runWaiting(
      navigator,
      (context) => familyText(context, 'Recherche dans les catalogues…', 'Asking the catalogues…'),
      () => SeriesCheckService().check(series.name, author: series.author, manga: manga));
  if (!context.mounted) return;
  String t(String fr, String en) => familyText(context, fr, en);
  final last = series.volumes.keys.fold(0, max);
  final String note;
  if (check == null) {
    note = t('Les catalogues n\'ont pas répondu. Tu peux remplir toi-même.', 'No answer from the catalogues. You can fill it in.');
  } else if (check.isEmpty) {
    note = t('Aucun catalogue ne connaît cette série. Tu peux remplir toi-même.',
        'No catalogue knows this series. You can fill it in.');
  } else {
    note = [
      if (check.published case final n?) t('Dernier tome en français trouvé à la BnF : $n.', 'Last French volume found: $n.'),
      if (check.over == true)
        check.original == null
            ? t('Terminée dans son pays d\'origine.', 'Finished in its country of origin.')
            : t('Terminée dans son pays d\'origine, en ${check.original} tomes.',
                'Finished in its country of origin, in ${check.original} volumes.'),
      if (check.over == false) t('Encore en cours dans son pays d\'origine.', 'Still running in its country of origin.'),
      if (check.over == null) t('Personne ne dit si elle est terminée : à toi de voir.', 'Nobody says whether it is over: up to you.'),
      t('Vérifie, puis enregistre.', 'Check, then save.'),
    ].join('\n');
  }
  final answer = await askSeries(context, series,
      total: check == null ? null : SeriesCheckService.total(check, stored: series.total, last: last),
      finished: check == null || check.over == null ? null : check.finished || (series.finished && check.over!),
      note: note);
  if (answer != null) await library.setSeries(series.name, total: answer.$1, finished: answer.$2);
}

/// Opens the search page of Bedetheque: there is no public access to its data,
/// so the app only leads there.
Future<void> openBedetheque(String series) => PermissionService.openWebPage(
    Uri.https('www.bedetheque.com', '/search/tout', {'RechTexte': series, 'RechWhere': '0'}).toString());

/// Asks before throwing away the volumes offered by the weekly check.
Future<void> stopFollowing(BuildContext context, WidgetRef ref, String series) async {
  String t(String fr, String en) => familyText(context, fr, en);
  final sure = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text(t('Ne plus suivre $series ?', 'Stop following $series?')),
      content: Text(t(
          'Les nouveaux tomes ne seront plus proposés, et ceux que l\'app a ajoutés quittent « À acheter ». Vos tomes restent.',
          'New volumes are no longer offered, and those the app added leave "To buy". Your volumes stay.')),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context, false), child: Text(t('Annuler', 'Cancel'))),
        FilledButton(onPressed: () => Navigator.pop(context, true), child: Text(t('Ne plus suivre', 'Stop'))),
      ],
    ),
  );
  if (sure == true) await ref.read(familyLibraryProvider).stopFollowing(series);
}

/// Whether a volume is still to be found: not here, not borrowed and not on
/// the wish list.
bool isToFind(FamilyItem? item) =>
    item == null || item.place == ItemPlace.returned || item.place == ItemPlace.gone;

Future<void> wishVolume(WidgetRef ref, SeriesInfo series, int number) async {
  final library = ref.read(familyLibraryProvider);
  final me = ref.read(familySyncProvider).config?.name;
  if (series.volume(number) case final item?) {
    await library.addWish(item.book.id, member: me);
  } else {
    await library.addVolumes(series.name,
        author: series.author, from: number, to: number, read: false, wish: true, member: me);
  }
}

/// Everything that can be done with a series, by name rather than by icon.
class SeriesMenu extends ConsumerWidget {
  final SeriesInfo series;
  const SeriesMenu(this.series, {super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    String t(String fr, String en) => familyText(context, fr, en);
    final root = Navigator.of(context, rootNavigator: true);
    return PopupMenuButton<VoidCallback>(
      tooltip: t('Que faire avec cette série', 'What to do with this series'),
      onSelected: (run) => run(),
      itemBuilder: (_) => [
        for (final (icon, label, run) in <(IconData, String, VoidCallback)>[
          (Icons.playlist_add, t('Ajouter des tomes', 'Add volumes'), () => addVolumes(root, series: series)),
          // For a series of ours, the button is on its card.
          if (series.mine.next case final next? when series.onlyBorrowed && isToFind(series.volume(next)))
            (
              Icons.shopping_bag_outlined,
              t('Mettre dans À acheter', 'Add to wish list'),
              () => wishVolume(ref, series, next)
            ),
          if (series.volumes.values.expand((v) => v).where((i) => !i.isGame).firstOrNull case final volume?)
            (
              Icons.hub_outlined,
              universeAction(context, series.universe),
              () => chooseUniverse(context, ref.read(familyLibraryProvider), {volume.book.id})
            ),
          (Icons.sync, t('Compléter les fiches', 'Complete records'), () => completeSeries(root, series.name)),
          (Icons.fact_check_outlined, t('Vérifier maintenant', 'Check now'), () => checkSeries(context, ref, series)),
          if (series.isComic)
            (Icons.open_in_new, t('Voir sur Bedetheque', 'See on Bedetheque'), () => openBedetheque(series.name)),
          if (!series.finished)
            series.follow.stopped
                ? (
                    Icons.notifications_active_outlined,
                    t('Suivre à nouveau', 'Follow again'),
                    () => ref.read(familyLibraryProvider).setFollow(series.name, stopped: false)
                  )
                : (
                    Icons.notifications_off_outlined,
                    t('Ne plus suivre', 'Stop following'),
                    () => stopFollowing(context, ref, series.name)
                  ),
        ])
          PopupMenuItem(
              value: run,
              child: Row(children: [Icon(icon, size: 20), const SizedBox(width: 12), Flexible(child: Text(label))])),
      ],
    );
  }
}

/// The box "finished" and the number of volumes, always at hand.
class SeriesFinished extends ConsumerWidget {
  final SeriesInfo series;
  const SeriesFinished(this.series, {super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    String t(String fr, String en) => familyText(context, fr, en);
    final library = ref.read(familyLibraryProvider);
    final checked = series.follow.checked;
    final source = series.follow.source;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            FilterChip(
              label: Text(t('Série terminée', 'Series finished')),
              selected: series.finished,
              onSelected: (v) => library.setSeries(series.name, total: series.total, finished: v),
            ),
            TextButton(
              onPressed: () async {
                final answer = await askSeries(context, series);
                if (answer != null) await library.setSeries(series.name, total: answer.$1, finished: answer.$2);
              },
              child: Text(series.total == null
                  ? t('Tomes parus : ?', 'Volumes out: ?')
                  : t('Tomes parus : ${series.total}', 'Volumes out: ${series.total}')),
            ),
          ],
        ),
        if (series.follow.stopped && !series.finished)
          Text(t('Plus suivie : pas de nouveaux tomes proposés', 'Not followed: no new volumes offered'),
              style: Theme.of(context).textTheme.bodySmall)
        else if (checked != null && !series.finished)
          Text(
              source.isEmpty
                  ? t('Vérifiée le ${formatDay(context, checked)}, inconnue des catalogues',
                      'Checked on ${formatDay(context, checked)}, unknown to the catalogues')
                  : t('Vérifiée le ${formatDay(context, checked)} ($source)', 'Checked on ${formatDay(context, checked)} ($source)'),
              style: Theme.of(context).textTheme.bodySmall),
      ],
    );
  }
}

/// One line per series that is not complete, to open at the bookshop.
class MissingVolumesView extends ConsumerWidget {
  const MissingVolumesView({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    String t(String fr, String en) => familyText(context, fr, en);
    final family = ref.watch(familyDataProvider).value;
    final series = [for (final s in family?.series ?? const <SeriesInfo>[]) if (s.missing.isNotEmpty) s];
    return Scaffold(
      appBar: AppBar(title: Text(t('Tomes manquants', 'Missing volumes'))),
      body: family == null
          ? const Center(child: CircularProgressIndicator())
          : series.isEmpty
              ? Center(child: Text(t('Il ne manque rien.', 'Nothing is missing.')))
              : ListView.builder(
                  itemCount: series.length + 1,
                  itemBuilder: (context, index) {
                    if (index == series.length) {
                      return Padding(
                        padding: const EdgeInsets.all(16),
                        child: Text(t(
                            'Une série sans nombre de tomes ne montre que ses trous. « Vérifier maintenant », dans Suivi > Mes séries, va plus loin.',
                            'A series without a number of volumes only shows its gaps. "Check now", in Tracking > Series, goes further.')),
                      );
                    }
                    final s = series[index];
                    final wished = {
                      for (final MapEntry(:key, :value) in s.volumes.entries)
                        if (value.any((i) => i.place == ItemPlace.wish)) key,
                    };
                    return ListTile(
                      title: Text(s.name),
                      subtitle: Text([
                        numberRanges(s.missing, to: t(' à ', ' to ')),
                        if (wished.isNotEmpty)
                          t('Dans À acheter : ', 'On the wish list: ') + numberRanges(wished, to: t(' à ', ' to ')),
                      ].join('\n')),
                      trailing: Text('${s.owned.length}${s.total == null ? '' : ' / ${s.total}'}'),
                      onTap: () => Navigator.push(
                          context, MaterialPageRoute<void>(builder: (_) => SeriesBooksView(name: s.name))),
                    );
                  },
                ),
    );
  }
}
