import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../controllers/app_settings_controller.dart';
import '../../controllers/database_provider.dart';
import '../../controllers/family_library_controller.dart';
import '../../controllers/family_sync_controller.dart';
import '../../models/book_search_result.dart';
import '../../services/family_library.dart';
import '../../services/game_lookup_service.dart';
import '../../services/record_refresh_service.dart';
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
    final open = await _showKnown(navigator.context, known);
    if (open == true && navigator.mounted) {
      await navigator.push(MaterialPageRoute<void>(builder: (_) => BookDetailView(book: known.book)));
    }
    return;
  }

  final target = await _askTarget(navigator.context);
  if (target == null || !navigator.mounted) return;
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

  final isBook = RecordRefreshService.isBookCode(code);
  Widget page;
  if (isBook) {
    final found = await _lookup(navigator, container, code);
    if (!navigator.mounted) return;
    ScaffoldMessenger.of(navigator.context)
        .showSnackBar(SnackBar(content: Text(sourcesText(navigator.context, found))));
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

/// Asks every source for this exact edition, behind a waiting dialog.
Future<BookSearchResult?> _lookup(NavigatorState navigator, ProviderContainer container, String code) async {
  final waiting = DialogRoute<void>(
    context: navigator.context,
    barrierDismissible: false,
    builder: (context) => AlertDialog(
      content: Row(
        children: [
          const CircularProgressIndicator(),
          const SizedBox(width: 24),
          Expanded(child: Text(familyText(context, 'Recherche du livre…', 'Looking for the book…'))),
        ],
      ),
    ),
  );
  unawaited(navigator.push(waiting));
  try {
    return await RecordRefreshService(container.read(databaseProvider), container.read(appSettingsProvider)).lookup(code);
  } catch (e) {
    debugPrint('Book lookup failed: $e');
    return null;
  } finally {
    if (waiting.isActive) navigator.removeRoute(waiting);
  }
}

Future<void> addVolumes(NavigatorState navigator, {SeriesInfo? series}) async {
  final container = ProviderScope.containerOf(navigator.context, listen: false);
  final request = await askVolumes(navigator.context,
      series: series?.name ?? '', author: series?.author ?? '', from: series == null ? 1 : series.mine.last + 1);
  if (request == null || !navigator.mounted) return;
  final context = navigator.context;
  final messenger = ScaffoldMessenger.of(context);
  String message;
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
        );
    if (!context.mounted) return;
    message = created == 0
        ? familyText(context, 'Ces tomes étaient déjà enregistrés.', 'These volumes were already there.')
        : familyText(context, '$created tome(s) ajouté(s)', '$created volume(s) added');
  } catch (e) {
    debugPrint('Adding volumes failed: $e');
    if (!context.mounted) return;
    message = familyText(context, 'L\'ajout a échoué.', 'Adding failed.');
  }
  messenger.showSnackBar(SnackBar(content: Text(message)));
}

Future<bool?> _showKnown(BuildContext context, FamilyItem item) => showDialog<bool>(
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
        content: Text([item.book.title, ?placeLabel(context, item)].join('\n')),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: Text(familyText(context, 'Fermer', 'Close'))),
          FilledButton(
              onPressed: () => Navigator.pop(context, true), child: Text(familyText(context, 'Voir la fiche', 'Open'))),
        ],
      ),
    );

Future<AddTarget?> _askTarget(BuildContext context) => showModalBottomSheet<AddTarget>(
      context: context,
      builder: (context) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
                title: Text(familyText(context, 'Vous ne l\'avez pas encore', 'You do not have it yet'),
                    style: Theme.of(context).textTheme.titleMedium)),
            for (final (target, icon, label) in [
              (AddTarget.library, Icons.home_outlined, familyText(context, 'Il est à nous', 'It is ours')),
              (AddTarget.borrowed, Icons.handshake_outlined, familyText(context, 'On nous l\'a prêté', 'It is borrowed')),
              (AddTarget.wish, Icons.shopping_cart_outlined, familyText(context, 'À acheter', 'To buy')),
            ])
              ListTile(leading: Icon(icon), title: Text(label), onTap: () => Navigator.pop(context, target)),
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
