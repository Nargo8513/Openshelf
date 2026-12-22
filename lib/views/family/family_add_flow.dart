import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../controllers/app_settings_controller.dart';
import '../../controllers/database_provider.dart';
import '../../controllers/family_library_controller.dart';
import '../../controllers/family_sync_controller.dart';
import '../../controllers/library_grouping_controller.dart';
import '../../models/book_search_result.dart';
import '../../services/family_library.dart';
import '../../services/bnf_service.dart';
import '../../services/record_refresh_service.dart';
import '../../utils/book_classes.dart';
import '../../utils/text_fold.dart';
import '../barcode_scanner/barcode_scanner_view.dart';
import '../book_detail/book_detail_view.dart';
import '../settings/sections/family_section.dart' show familyText;
import 'family_dialogs.dart';
import 'volume_picker.dart';

/// Scans books or games one after the other, then lends them all to the same
/// person. The other volumes of a series are ticked instead of scanned.
Future<void> scanAndLend(NavigatorState navigator) async {
  final container = ProviderScope.containerOf(navigator.context, listen: false);
  final library = container.read(familyLibraryProvider);
  final here = container.read(hereProvider);
  final chosen = <int, FamilyItem>{};
  while (true) {
    final code = await navigator.push<String>(MaterialPageRoute(builder: (_) => const BarcodeScannerView()));
    if (!navigator.mounted) return;
    if (code == null && chosen.isEmpty) return;
    var data = await library.load();
    if (!navigator.mounted) return;

    if (code != null) {
      var item = await library.findByCode(code, home: here);
      if (item == null && RecordRefreshService.isBookCode(code) && navigator.mounted) {
        // Perhaps a volume that was added without its number.
        final found = await runWaiting(navigator,
            (context) => familyText(context, 'Recherche du livre…', 'Looking for the book…'),
            () => recordService(container).lookup(code));
        if (found != null) item = sameVolume(data, found);
      }
      if (!navigator.mounted) return;
      final context = navigator.context;
      if (item == null) {
        await _tell(context, familyText(context, 'Il n\'est pas dans la bibliothèque', 'It is not in the library'),
            familyText(context, 'Ajoute-le d\'abord avec « Ajouter ».', 'Add it first with "Add".'));
      } else if (item.place == ItemPlace.lent) {
        final back = await _ask(
            context,
            item.book.title,
            placeLabel(context, item)!,
            familyText(context, 'Il est revenu', 'It came back'));
        if (back) await library.recover(item.book.id);
      } else if (!item.canBeLent) {
        await _tell(context, item.book.title,
            placeLabel(context, item) ?? familyText(context, 'En numérique', 'As an e-book'));
      } else {
        chosen[item.book.id] = item;
        final id = item.book.id;
        final extensions = [
          for (final e in item.isGame ? data.extensionsOf(item) : const <FamilyItem>[])
            if (e.canBeLent && !chosen.containsKey(e.book.id)) e,
        ];
        if (extensions.isNotEmpty) {
          final all = await _ask(
              context,
              item.book.title,
              [familyText(context, 'Prêter aussi ses extensions ?', 'Lend its expansions too?'), for (final e in extensions) e.book.title]
                  .join('\n'),
              familyText(context, 'Oui, toutes', 'Yes, all'),
              no: familyText(context, 'Non', 'No'));
          if (all) chosen.addAll({for (final e in extensions) e.book.id: e});
          if (!navigator.mounted || !context.mounted) return;
        }
        final series = data.series
            .where((s) => s.volumes.length > 1 && s.volumes.values.any((v) => v.any((i) => i.book.id == id)))
            .firstOrNull;
        if (series != null) {
          final several = await _ask(
              context,
              item.book.title,
              familyText(context, 'Il fait partie de la série ${series.name}.', 'It belongs to the series ${series.name}.'),
              familyText(context, 'Plusieurs tomes', 'Several volumes'),
              no: familyText(context, 'Seulement celui-ci', 'Only this one'));
          if (several && navigator.mounted) {
            final volumes = await pickVolumes(navigator.context, series, home: here, ticked: chosen.keys.toSet());
            if (volumes != null) {
              final own = {for (final (_, i) in volumesOf(series, here)) i.book.id};
              // Unticking there takes a volume back out.
              chosen.removeWhere((id, _) => own.contains(id));
              chosen.addAll({for (final i in volumes) i.book.id: i});
            }
          }
        }
      }
      if (!navigator.mounted) return;
    }

    final more = await showModalBottomSheet<bool>(
      context: navigator.context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (context) => _LendSheet(chosen.values.toList()),
    );
    if (more == null || !navigator.mounted) return;
    if (more) continue;

    data = await library.load();
    if (!navigator.mounted) return;
    final context = navigator.context;
    final loan = await askLoan(context,
        title: familyText(context, 'Prêter ${chosen.length} livre(s) ou jeu(x)', 'Lend ${chosen.length} item(s)'),
        personLabel: familyText(context, 'À qui ?', 'To whom?'),
        suggestions: knownPeople(data));
    if (loan == null || !navigator.mounted) return;
    final messenger = ScaffoldMessenger.of(navigator.context);
    final done = familyText(navigator.context, '${chosen.length} prêté(s) à ${loan.$1}', '${chosen.length} lent to ${loan.$1}');
    final failed = familyText(navigator.context, 'Le prêt n\'a pas été enregistré.', 'The loan was not saved.');
    final cancel = familyText(navigator.context, 'Annuler', 'Undo');
    final db = container.read(databaseProvider);
    try {
      await db.transaction(() async {
        for (final id in chosen.keys) {
          await library.lend(id, person: loan.$1, due: loan.$2);
        }
      });
      messenger.showSnackBar(SnackBar(
        content: Text(done),
        duration: const Duration(seconds: 8),
        persist: false,
        action: SnackBarAction(
            label: cancel,
            onPressed: () => db.transaction(() async {
                  for (final id in chosen.keys) {
                    await library.recover(id);
                  }
                })),
      ));
    } catch (e) {
      debugPrint('Lending failed: $e');
      messenger.showSnackBar(SnackBar(content: Text(failed)));
    }
    return;
  }
}

Future<void> _tell(BuildContext context, String title, String text) => showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(title),
        content: Text(text),
        actions: [FilledButton(onPressed: () => Navigator.pop(context), child: const Text('OK'))],
      ),
    );

Future<bool> _ask(BuildContext context, String title, String text, String yes, {String? no}) async =>
    await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(title),
        content: Text(text),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context, false), child: Text(no ?? familyText(context, 'Fermer', 'Close'))),
          FilledButton(onPressed: () => Navigator.pop(context, true), child: Text(yes)),
        ],
      ),
    ) ??
    false;

/// What is about to be lent. True to scan more, false to choose the person.
class _LendSheet extends StatelessWidget {
  final List<FamilyItem> items;
  const _LendSheet(this.items);

  @override
  Widget build(BuildContext context) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(familyText(context, 'À prêter (${items.length})', 'To lend (${items.length})'),
                  style: Theme.of(context).textTheme.titleMedium),
              const SizedBox(height: 8),
              ConstrainedBox(
                constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.4),
                child: SingleChildScrollView(
                    child: Text(items.isEmpty
                        ? familyText(context, 'Rien pour l\'instant.', 'Nothing yet.')
                        : [for (final i in items) i.book.title].join('\n'))),
              ),
              const SizedBox(height: 16),
              if (items.isNotEmpty)
                FilledButton(
                    onPressed: () => Navigator.pop(context, false),
                    child: Text(familyText(context, 'Choisir la personne', 'Choose the person'))),
              OutlinedButton.icon(
                  onPressed: () => Navigator.pop(context, true),
                  icon: const Icon(Icons.qr_code_scanner),
                  label: Text(familyText(context, 'Scanner un autre', 'Scan another one'))),
            ],
          ),
        ),
      );
}

/// Opens a form, then the record it made, to check it or go on from there.
Future<void> openAfterAdd(NavigatorState navigator, Widget form) async {
  final container = ProviderScope.containerOf(navigator.context, listen: false);
  final pending = container.read(pendingAddProvider.notifier)..savedId = null;
  await navigator.push(MaterialPageRoute<void>(builder: (_) => form));
  final id = pending.savedId;
  pending.savedId = null;
  if (id == null || !navigator.mounted) return;
  final book = await container.read(databaseProvider).bookDao.getBook(id);
  if (book == null || !navigator.mounted) return;
  await navigator.push(MaterialPageRoute<void>(builder: (_) => BookDetailView(book: book)));
}

RecordRefreshService recordService(ProviderContainer container) =>
    RecordRefreshService(container.read(databaseProvider), container.read(appSettingsProvider));

/// Runs [work] behind a waiting dialog. Null when it fails.
Future<T?> runWaiting<T>(NavigatorState navigator, String Function(BuildContext) label, Future<T?> Function() work) async {
  final waiting = DialogRoute<void>(
    context: navigator.context,
    barrierDismissible: false,
    builder: (context) => AlertDialog(
      content: Row(
        children: [
          const CircularProgressIndicator(),
          const SizedBox(width: 24),
          Expanded(child: Text(label(context))),
        ],
      ),
    ),
  );
  unawaited(navigator.push(waiting));
  try {
    return await work();
  } catch (e) {
    debugPrint('Lookup failed: $e');
    return null;
  } finally {
    if (waiting.isActive) navigator.removeRoute(waiting);
  }
}

/// The volume of the same series and number, stored with another ISBN.
FamilyItem? sameVolume(FamilyData data, BookSearchResult found) {
  final (name, number) = (found.series, found.seriesNumber);
  if (name == null || number == null) return null;
  for (final series in data.series) {
    if (foldText(series.name) == foldText(name)) return series.volume(number);
  }
  return null;
}

/// From one scanned volume to the whole series.
Future<void> addSeries(NavigatorState navigator, ProviderContainer container, BookSearchResult found,
    {BookClass classes = const BookClass(),
    ReadChoice reading = ReadChoice.none,
    VolumeSource source = VolumeSource.home}) async {
  final name = await BnfService.knownSeries(container.read(databaseProvider), found.series!) ?? found.series!;
  if (!navigator.mounted) return;
  final volumes = await _findVolumes(navigator, name, publisher: found.publisher, author: found.authors.join(', '));
  if (!navigator.mounted) return;
  final records = BnfService.pickEditions(volumes ?? const {}, like: found);
  final number = found.seriesNumber;
  // The scanned book is the one edition we are sure of.
  if (number != null) records[number] = found;
  final last = records.keys.fold(number ?? 1, (a, b) => b > a ? b : a);
  final context = navigator.context;
  final request = await askVolumes(context,
      series: name,
      author: found.authors.join(', '),
      to: last,
      source: source,
      read: reading != ReadChoice.none,
      together: _shares(container) ? reading == ReadChoice.together : null,
      note: volumes == null
          ? familyText(context, 'La BnF n\'a pas répondu. Indique le dernier tome toi-même.',
              'The catalogue did not answer. Enter the last volume yourself.')
          : familyText(context, 'Dernier tome connu de la BnF : $last. Corrige si besoin.',
              'Last volume in the catalogue: $last. Change it if needed.'));
  if (request == null || !navigator.mounted) return;
  await _createVolumes(navigator, container, request, records: records, classes: classes);
}

Future<Map<int, List<BookSearchResult>>?> _findVolumes(NavigatorState navigator, String series,
        {String? publisher, String? author}) =>
    runWaiting(navigator, (context) => familyText(context, 'Recherche des tomes…', 'Looking for the volumes…'),
        () => BnfService.getSeries(series, publisher: publisher, author: author));

Future<void> addVolumes(NavigatorState navigator, {SeriesInfo? series}) async {
  final container = ProviderScope.containerOf(navigator.context, listen: false);
  final request = await askVolumes(navigator.context,
      series: series?.name ?? '', author: series?.author ?? '', from: series == null ? 1 : series.mine.last + 1,
      together: _shares(container) ? false : null);
  if (request == null || !navigator.mounted) return;
  await _createVolumes(navigator, container, request);
}

Future<void> _createVolumes(NavigatorState navigator, ProviderContainer container, VolumesRequest request,
    {Map<int, BookSearchResult>? records, BookClass classes = const BookClass()}) async {
  final context = navigator.context;
  final messenger = ScaffoldMessenger.of(context);
  String message;
  var added = false;
  try {
    final created = await container.read(familyLibraryProvider).addVolumes(
          request.series,
          author: request.author,
          from: request.from,
          to: request.to,
          read: request.read,
          together: request.together,
          borrowedFrom: request.person,
          wish: request.source == VolumeSource.wish,
          member: container.read(familySyncProvider).config?.name,
          home: container.read(hereProvider),
        );
    await container.read(familyLibraryProvider).spreadClasses(series: request.series, classes: classes);
    if (!context.mounted) return;
    added = true;
    message = created == 0
        ? familyText(context, 'Ces tomes étaient déjà enregistrés.', 'These volumes were already there.')
        : familyText(context, '$created tome(s) ajouté(s)', '$created volume(s) added');
  } catch (e) {
    debugPrint('Adding volumes failed: $e');
    if (!context.mounted) return;
    message = familyText(context, 'L\'ajout a échoué.', 'Adding failed.');
  }
  messenger.showSnackBar(SnackBar(content: Text(message)));
  if (added) await completeSeries(navigator, request.series, records: records);
}

/// Finds the edition of every volume without ISBN, then its details and cover.
Future<void> completeSeries(NavigatorState navigator, String name, {Map<int, BookSearchResult>? records}) async {
  final container = ProviderScope.containerOf(navigator.context, listen: false);
  final library = container.read(familyLibraryProvider);
  final messenger = ScaffoldMessenger.of(navigator.context);
  Future<SeriesInfo?> load() async =>
      (await library.load()).series.where((s) => foldText(s.name) == foldText(name)).firstOrNull;

  var series = await load();
  if (series == null || !navigator.mounted) return;
  var editions = records;
  if (editions == null) {
    // A volume with a known edition tells which ones the others are.
    BookSearchResult? like;
    for (final MapEntry(:key, :value) in series.volumes.entries) {
      for (final item in value) {
        final book = item.book;
        if (!RecordRefreshService.isBookCode(book.isbn) || (book.publisher ?? '').isEmpty) continue;
        like ??= BookSearchResult(
            title: book.title,
            authors: const [],
            isbn: book.isbn,
            source: '',
            publisher: book.publisher,
            publishYear: book.publishYear,
            seriesNumber: key);
      }
    }
    final volumes = await _findVolumes(navigator, name, publisher: like?.publisher, author: series.author);
    if (!navigator.mounted) return;
    if (volumes == null) {
      messenger.showSnackBar(SnackBar(
          content: Text(familyText(navigator.context, 'La BnF n\'a pas répondu. Réessaie plus tard.',
              'The catalogue did not answer. Try again later.'))));
      return;
    }
    editions = BnfService.pickEditions(volumes, like: like);
  }

  final service = recordService(container);
  final progress = ValueNotifier('');
  var stopped = false;
  final dialog = DialogRoute<void>(
    context: navigator.context,
    barrierDismissible: false,
    builder: (context) => PopScope(
      canPop: false,
      child: AlertDialog(
        title: Text(name),
        content: Row(
          children: [
            const CircularProgressIndicator(),
            const SizedBox(width: 24),
            Expanded(
              child: ValueListenableBuilder(
                valueListenable: progress,
                builder: (context, text, _) =>
                    Text(familyText(context, 'Résumés et couvertures $text', 'Descriptions and covers $text')),
              ),
            ),
          ],
        ),
        actions: [
          TextButton(onPressed: () => stopped = true, child: Text(familyText(context, 'Arrêter', 'Stop'))),
        ],
      ),
    ),
  );
  unawaited(navigator.push(dialog));
  final unknown = <int>[];
  try {
    // First what the catalogue already gave, at once for every volume.
    for (final MapEntry(key: number, value: items) in series.volumes.entries) {
      for (final item in items) {
        if (RecordRefreshService.isBookCode(item.book.isbn)) continue;
        final edition = editions[number];
        if (edition == null) {
          unknown.add(number);
          continue;
        }
        await service.identify(item.book, edition);
      }
    }
    series = await load();
    final books = [
      for (final items in series?.volumes.values ?? const <List<FamilyItem>>[])
        for (final item in items)
          if (RecordRefreshService.isIncomplete(item.book)) item.book,
    ];
    for (var i = 0; i < books.length && !stopped; i++) {
      progress.value = '${i + 1} / ${books.length}';
      try {
        await service.complete(books[i]);
      } catch (e) {
        debugPrint('Completing a volume failed: $e');
      }
      // Stays gentle with free public services.
      if (i < books.length - 1 && !stopped) await Future<void>.delayed(const Duration(seconds: 1));
    }
    await library.spreadClasses(series: name);
  } catch (e) {
    debugPrint('Completing a series failed: $e');
  } finally {
    if (dialog.isActive) navigator.removeRoute(dialog);
  }
  if (!navigator.mounted) return;
  unknown.sort();
  final context = navigator.context;
  messenger.showSnackBar(SnackBar(
      content: Text(unknown.isEmpty
          ? familyText(context, 'Série complétée', 'Series completed')
          : familyText(context, 'Tomes introuvables à la BnF : ${unknown.join(', ')}',
              'Volumes not in the catalogue: ${unknown.join(', ')}'))));
}

bool _shares(ProviderContainer container) => container.read(familySyncProvider).config != null;
