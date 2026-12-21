import 'dart:math' show max;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../controllers/family_library_controller.dart';
import '../../services/family_library.dart';
import '../../services/series_check_service.dart';
import '../../utils/book_groups.dart' show numberRanges;
import '../settings/sections/family_section.dart' show familyText;
import 'family_add_flow.dart' show runWaiting;
import 'family_dialogs.dart';
import 'group_books_view.dart';

/// "Complete", "up to date" or what is missing. Null when nobody knows.
Widget? seriesStateText(BuildContext context, SeriesInfo series) {
  String t(String fr, String en) => familyText(context, fr, en);
  final colors = Theme.of(context).colorScheme;
  final (text, color) = switch (series.state) {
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
                            'Une série sans nombre de tomes ne montre que ses trous. « Vérifier la série », dans Suivi > Mes séries, va plus loin.',
                            'A series without a number of volumes only shows its gaps. "Check the series", in Tracking > Series, goes further.')),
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
