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
import '../../services/game_lookup_service.dart';
import '../../services/record_refresh_service.dart';
import '../../utils/text_fold.dart';
import '../barcode_scanner/barcode_scanner_view.dart';
import '../book_detail/book_detail_view.dart';
import '../book_form/book_form_view.dart';
import '../settings/sections/family_section.dart' show familyText;
import 'complete_records.dart';
import 'family_dialogs.dart';
import 'games_view.dart';

/// Scans a book or a game, says whether the family already has it, then adds
/// it to the library, the loans or the wish list.
///
/// Works from the navigator because the sheet that starts it is closed first.
Future<void> scanAndAdd(NavigatorState navigator) async {
  final container = ProviderScope.containerOf(navigator.context, listen: false);
  final library = container.read(familyLibraryProvider);
  final code = await navigator.push<String>(MaterialPageRoute(builder: (_) => const BarcodeScannerView()));
  if (code == null || !navigator.mounted) return;

  final known = await library.findByCode(code);
  if (!navigator.mounted) return;
  if (known != null) {
    // A copy kept in the other house does not prevent having one here.
    final here = container.read(hereProvider);
    final elsewhere =
        known.place == ItemPlace.owned && known.home != null && !FamilyLibrary.sameLabel(known.home!, here);
    final open = await _showKnown(navigator.context, known, copyFor: elsewhere ? here : null);
    if (open == _Known.series && navigator.mounted) {
      final book = known.book;
      await _addSeries(
          navigator,
          container,
          BookSearchResult(
              title: book.title,
              authors: [if (book.author.trim().isNotEmpty) book.author],
              isbn: book.isbn,
              source: '',
              publisher: book.publisher,
              publishYear: book.publishYear,
              series: book.collectionName,
              seriesNumber: book.collectionNumber));
    } else if (open == _Known.record && navigator.mounted) {
      await navigator.push(MaterialPageRoute<void>(builder: (_) => BookDetailView(book: known.book)));
    }
    if (open != _Known.copy || !navigator.mounted) return;
  }

  final isBook = RecordRefreshService.isBookCode(code);
  BookSearchResult? found;
  if (isBook) {
    found = await _waiting(navigator, (context) => familyText(context, 'Recherche du livre…', 'Looking for the book…'),
        () => _service(container).lookup(code));
    if (!navigator.mounted) return;
    ScaffoldMessenger.of(navigator.context)
        .showSnackBar(SnackBar(content: Text(sourcesText(navigator.context, found))));
    if (found != null) {
      final same = _sameVolume(await library.load(), found);
      if (!navigator.mounted) return;
      if (same != null) {
        final answer = await _askSame(navigator.context, same);
        if (answer == null || !navigator.mounted) return;
        if (answer) {
          await _service(container).identify(same.book, found, replaceIsbn: true);
          if (!navigator.mounted) return;
          await navigator.push(MaterialPageRoute<void>(builder: (_) => BookDetailView(book: same.book)));
          return;
        }
      }
    }
  }

  final choice = await _askTarget(navigator.context, found);
  if (choice == null || !navigator.mounted) return;
  final target = choice.$1;
  if (target == null) return _addSeries(navigator, container, found!);
  (String, DateTime?)? loan;
  if (target == AddTarget.borrowed) {
    final people = knownPeople(await library.load(), library: true);
    if (!navigator.mounted) return;
    final context = navigator.context;
    loan = await askLoan(context,
        title: familyText(context, 'Emprunt', 'Borrowed'),
        personLabel: familyText(context, 'Prêté par', 'Lent by'),
        suggestions: people);
    if (loan == null || !navigator.mounted) return;
  }

  Widget page;
  if (isBook) {
    // Unknown everywhere: the scanned number is kept, the rest is typed in.
    page = BookFormView(prefill: found ?? BookSearchResult(title: '', authors: const [], isbn: code, source: ''));
  } else {
    final game = await navigator.push<BookSearchResult>(MaterialPageRoute(builder: (_) => GamePickerView(code: code)));
    if (game == null || !navigator.mounted) return;
    page = GameFormView(prefill: game);
  }

  final pending = container.read(pendingAddProvider.notifier);
  pending.set(PendingAdd(target, person: loan?.$1, due: loan?.$2));
  try {
    await navigator.push(MaterialPageRoute<void>(builder: (_) => page));
  } finally {
    // Nothing was saved: the choice must not affect a later book.
    pending.set(null);
  }
}

RecordRefreshService _service(ProviderContainer container) =>
    RecordRefreshService(container.read(databaseProvider), container.read(appSettingsProvider));

/// Runs [work] behind a waiting dialog. Null when it fails.
Future<T?> _waiting<T>(NavigatorState navigator, String Function(BuildContext) label, Future<T?> Function() work) async {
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
FamilyItem? _sameVolume(FamilyData data, BookSearchResult found) {
  final (name, number) = (found.series, found.seriesNumber);
  if (name == null || number == null) return null;
  for (final series in data.series) {
    if (foldText(series.name) == foldText(name)) return series.volume(number);
  }
  return null;
}

Future<bool?> _askSame(BuildContext context, FamilyItem item) => showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(familyText(context, 'Ce tome est déjà enregistré', 'This volume is already there')),
        content: Text([
          item.book.title,
          ?placeLabel(context, item),
          (item.book.isbn ?? '').isEmpty
              ? familyText(context, 'Il n\'avait pas d\'ISBN.', 'It had no ISBN.')
              : familyText(context, 'Il a un autre ISBN.', 'It has another ISBN.'),
        ].join('\n')),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: Text(familyText(context, 'Ajouter un autre exemplaire', 'Add another copy'))),
          FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: Text(familyText(context, 'C\'est lui, prendre cet ISBN', 'Same one, use this ISBN'))),
        ],
      ),
    );

/// From one scanned volume to the whole series.
Future<void> _addSeries(NavigatorState navigator, ProviderContainer container, BookSearchResult found) async {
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
      source: VolumeSource.home,
      read: false,
      note: volumes == null
          ? familyText(context, 'La BnF n\'a pas répondu. Indique le dernier tome toi-même.',
              'The catalogue did not answer. Enter the last volume yourself.')
          : familyText(context, 'Dernier tome connu de la BnF : $last. Corrige si besoin.',
              'Last volume in the catalogue: $last. Change it if needed.'));
  if (request == null || !navigator.mounted) return;
  await _createVolumes(navigator, container, request, records: records);
}

Future<Map<int, List<BookSearchResult>>?> _findVolumes(NavigatorState navigator, String series,
        {String? publisher, String? author}) =>
    _waiting(navigator, (context) => familyText(context, 'Recherche des tomes…', 'Looking for the volumes…'),
        () => BnfService.getSeries(series, publisher: publisher, author: author));

Future<void> addVolumes(NavigatorState navigator, {SeriesInfo? series}) async {
  final container = ProviderScope.containerOf(navigator.context, listen: false);
  final request = await askVolumes(navigator.context,
      series: series?.name ?? '', author: series?.author ?? '', from: series == null ? 1 : series.mine.last + 1);
  if (request == null || !navigator.mounted) return;
  await _createVolumes(navigator, container, request);
}

Future<void> _createVolumes(NavigatorState navigator, ProviderContainer container, VolumesRequest request,
    {Map<int, BookSearchResult>? records}) async {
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
          borrowedFrom: request.person,
          wish: request.source == VolumeSource.wish,
          member: container.read(familySyncProvider).config?.name,
          home: container.read(hereProvider),
        );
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

  final service = _service(container);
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

enum _Known { record, series, copy }

/// [copyFor] is the house where another copy could be added.
Future<_Known?> _showKnown(BuildContext context, FamilyItem item, {String? copyFor}) => showDialog<_Known>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(switch (item.place) {
          ItemPlace.owned => familyText(context, 'Vous l\'avez déjà', 'You already have it'),
          ItemPlace.lent => familyText(context, 'Vous l\'avez, mais il est prêté', 'You have it, but it is lent'),
          ItemPlace.borrowed => familyText(context, 'Déjà emprunté', 'Already borrowed'),
          ItemPlace.returned => familyText(context, 'Déjà emprunté, puis rendu', 'Borrowed before, returned'),
          ItemPlace.wish => familyText(context, 'Déjà dans À acheter', 'Already on the wish list'),
          ItemPlace.gone => familyText(context, 'Vous l\'aviez, il est vendu', 'You had it, it was sold'),
        }),
        content: Text([
          item.book.title,
          ?placeLabel(context, item),
          if (item.place == ItemPlace.owned) item.home ?? familyText(context, 'En numérique', 'As an e-book'),
        ].join('\n')),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: Text(familyText(context, 'Fermer', 'Close'))),
          if (item.book.collectionName != null && item.book.collectionNumber != null)
            TextButton(
                onPressed: () => Navigator.pop(context, _Known.series),
                child: Text(familyText(context, 'Ajouter toute la série', 'Add the whole series'))),
          if (copyFor != null)
            TextButton(
                onPressed: () => Navigator.pop(context, _Known.copy),
                child: Text(familyText(context, 'Ajouter le nôtre, ${copyFor.toLowerCase()}', 'Add ours, $copyFor'))),
          FilledButton(
              onPressed: () => Navigator.pop(context, _Known.record),
              child: Text(familyText(context, 'Voir la fiche', 'Open'))),
        ],
      ),
    );

/// Where the book goes. A null target means the whole series.
Future<(AddTarget?,)?> _askTarget(BuildContext context, BookSearchResult? found) => showModalBottomSheet<(AddTarget?,)>(
      context: context,
      builder: (context) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
                title: Text(familyText(context, 'Vous ne l\'avez pas encore', 'You do not have it yet'),
                    style: Theme.of(context).textTheme.titleMedium),
                subtitle: found == null ? null : Text(found.title)),
            for (final (target, icon, label) in [
              (AddTarget.library, Icons.home_outlined, familyText(context, 'Il est à nous', 'It is ours')),
              (AddTarget.borrowed, Icons.handshake_outlined, familyText(context, 'On nous l\'a prêté', 'It is borrowed')),
              (AddTarget.wish, Icons.shopping_cart_outlined, familyText(context, 'À acheter', 'To buy')),
            ])
              ListTile(leading: Icon(icon), title: Text(label), onTap: () => Navigator.pop(context, (target,))),
            if (found?.series != null)
              ListTile(
                  leading: const Icon(Icons.library_books_outlined),
                  title: Text(familyText(context, 'On a toute la série, ou plusieurs tomes',
                      'We have the whole series, or several volumes')),
                  onTap: () => Navigator.pop(context, (null,))),
          ],
        ),
      ),
    );

/// Lists the games matching a barcode. Returns a pre-filled form.
class GamePickerView extends StatefulWidget {
  final String code;
  final GameLookupService? service;
  const GamePickerView({super.key, required this.code, this.service});

  @override
  State<GamePickerView> createState() => _GamePickerViewState();
}

class _GamePickerViewState extends State<GamePickerView> {
  final _title = TextEditingController();
  List<GameMatch>? _matches;
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    _search();
  }

  @override
  void dispose() {
    _title.dispose();
    super.dispose();
  }

  Future<void> _search() async {
    setState(() {
      _matches = null;
      _failed = false;
    });
    try {
      final found = await (widget.service ?? GameLookupService()).find(widget.code, title: _title.text);
      if (mounted) setState(() => _matches = found);
    } catch (e) {
      debugPrint('Game lookup failed: $e');
      if (!mounted) return;
      setState(() {
        _matches = const [];
        _failed = true;
      });
    }
  }

  void _choose(String title, String? imageUrl) => Navigator.pop(
      context, BookSearchResult(title: title, authors: const [], isbn: widget.code, coverUrl: imageUrl, source: 'GameUPC'));

  @override
  Widget build(BuildContext context) {
    final matches = _matches;
    return Scaffold(
      appBar: AppBar(title: Text(familyText(context, 'Jeu de société', 'Board game'))),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          if (matches == null)
            const Padding(padding: EdgeInsets.all(32), child: Center(child: CircularProgressIndicator()))
          else ...[
            if (matches.isEmpty)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Text(_failed
                    ? familyText(context, 'La base de jeux ne répond pas. Tape le nom et ajoute-le à la main.',
                        'The game database is not responding. Type the name and add it by hand.')
                    : familyText(context, 'Jeu inconnu. Tape son nom pour le chercher ou l\'ajouter.',
                        'Unknown game. Type its name to search or add it.')),
              ),
            for (final match in matches)
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: SizedBox(
                  width: 56,
                  height: 56,
                  child: match.imageUrl == null
                      ? const Icon(Icons.casino_outlined)
                      : Image.network(match.imageUrl!,
                          fit: BoxFit.cover, cacheWidth: 168, errorBuilder: (_, _, _) => const Icon(Icons.casino_outlined)),
                ),
                title: Text(match.name),
                onTap: () => _choose(match.name, match.imageUrl),
              ),
            const SizedBox(height: 16),
            TextField(
              controller: _title,
              textInputAction: TextInputAction.search,
              onSubmitted: (_) => _search(),
              onChanged: (_) => setState(() {}),
              decoration: InputDecoration(labelText: familyText(context, 'Nom du jeu', 'Game name')),
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              children: [
                FilledButton.tonal(
                    onPressed: _title.text.trim().isEmpty ? null : _search,
                    child: Text(familyText(context, 'Chercher ce nom', 'Search this name'))),
                OutlinedButton(
                    onPressed: _title.text.trim().isEmpty ? null : () => _choose(_title.text.trim(), null),
                    child: Text(familyText(context, 'Ajouter à la main', 'Add by hand'))),
              ],
            ),
            const SizedBox(height: 24),
            Text('GameUPC, BoardGameGeek', style: Theme.of(context).textTheme.bodySmall),
          ],
        ],
      ),
    );
  }
}
