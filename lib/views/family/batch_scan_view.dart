import 'dart:async';

import 'package:barcode_scan2/barcode_scan2.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../l10n/l10n_extension.dart';
import '../../models/book_search_result.dart';
import '../../services/family_library.dart';
import '../../services/permission_service.dart';
import '../settings/sections/family_section.dart' show familyText;

/// One scanned code, and what is known about it so far.
class BatchEntry {
  final String code;
  bool searching = true;

  /// Already in the library.
  FamilyItem? item;

  /// Found in the catalogues.
  BookSearchResult? found;
  bool game = false;

  /// Typed by hand when nobody knows the code.
  String? typed;
  String? note;

  /// Nothing can be done with it: it only explains why.
  bool refused = false;
  BatchEntry(this.code);

  String? get title => item?.book.title ?? found?.title ?? typed;
  bool get ready => !searching && !refused && title != null;
}

/// Scans things one after the other without closing the camera for long. What
/// is scanned is looked up meanwhile. Gives back the list once "Done".
class BatchScanView extends StatefulWidget {
  final String title;
  final String done;

  /// Fills the entry. Runs while the next code is being scanned.
  final Future<void> Function(BatchEntry entry) look;

  /// Whether an unknown code can be given a title.
  final bool canType;

  /// The camera. Replaceable in tests.
  final Future<String?> Function(BuildContext context)? scan;
  const BatchScanView(
      {super.key, required this.title, required this.done, required this.look, this.canType = false, this.scan});

  @override
  State<BatchScanView> createState() => _BatchScanViewState();
}

class _BatchScanViewState extends State<BatchScanView> {
  final _entries = <BatchEntry>[];
  String? _message;
  bool _scanning = false;
  bool _finishing = false;

  /// Lookups follow each other: the free services are not rushed.
  Future<void> _queue = Future.value();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _loop());
  }

  Future<String?> _camera() async {
    if (!await PermissionService.requestCamera()) {
      if (mounted) setState(() => _message = context.l10n.scanBarcodePermission);
      return null;
    }
    if (!mounted) return null;
    final result = await BarcodeScanner.scan(
      options: ScanOptions(
        strings: {'cancel': familyText(context, 'Voir la liste', 'Show the list'), 'flash_on': '⚡', 'flash_off': '⚡'},
        restrictFormat: [BarcodeFormat.ean8, BarcodeFormat.ean13],
        useCamera: -1,
      ),
    );
    return result.type == ResultType.Barcode && result.rawContent.isNotEmpty ? result.rawContent : null;
  }

  Future<void> _loop() async {
    if (_scanning) return;
    setState(() {
      _scanning = true;
      _message = null;
    });
    while (mounted) {
      String? code;
      try {
        code = await (widget.scan?.call(context) ?? _camera());
      } on PlatformException catch (e) {
        debugPrint('Scan failed: $e');
      }
      if (code == null || !mounted) break;
      _add(code);
      // Leaves the time to see what was just read.
      await Future<void>.delayed(const Duration(milliseconds: 900));
    }
    if (mounted) setState(() => _scanning = false);
  }

  void _add(String code) {
    final wanted = FamilyLibrary.normalizeCode(code);
    final known = _entries.where((e) => FamilyLibrary.normalizeCode(e.code) == wanted).firstOrNull;
    HapticFeedback.mediumImpact();
    if (known != null) {
      setState(() => _message = familyText(context, 'Déjà dans la liste : ${known.title ?? known.code}',
          'Already on the list: ${known.title ?? known.code}'));
      return;
    }
    final entry = BatchEntry(code);
    setState(() {
      _message = null;
      _entries.insert(0, entry);
    });
    _queue = _queue.then((_) async {
      if (!_entries.contains(entry)) return;
      try {
        await widget.look(entry);
      } catch (e) {
        debugPrint('Batch lookup failed: $e');
      }
      entry.searching = false;
      if (mounted) setState(() {});
    });
  }

  Future<void> _finish() async {
    setState(() => _finishing = true);
    await _queue;
    if (!mounted) return;
    final unknown = _entries.where((e) => !e.ready && !e.refused).length;
    if (unknown > 0) {
      final go = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text(familyText(context, '$unknown code(s) non reconnu(s)', '$unknown unknown code(s)')),
          content: Text(widget.canType
              ? familyText(context, 'Touche leur ligne pour écrire un titre, ou continue sans eux.',
                  'Tap them to type a title, or go on without them.')
              : familyText(context, 'Ils seront laissés de côté.', 'They will be left out.')),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(context, false), child: Text(familyText(context, 'Corriger', 'Go back'))),
            FilledButton(
                onPressed: () => Navigator.pop(context, true),
                child: Text(familyText(context, 'Continuer sans eux', 'Go on without them'))),
          ],
        ),
      );
      if (!mounted) return;
      if (go != true) {
        setState(() => _finishing = false);
        return;
      }
    }
    // In the order they were scanned.
    Navigator.pop(context, [for (final e in _entries.reversed) if (e.ready) e]);
  }

  Future<void> _type(BatchEntry entry) async {
    final answer = await showDialog<(String, bool)>(context: context, builder: (_) => _TypeDialog(entry));
    if (answer == null || !mounted) return;
    setState(() {
      entry.typed = answer.$1;
      entry.game = answer.$2;
      entry.note = null;
    });
  }

  Future<bool> _leave() async =>
      _entries.isEmpty ||
      (await showDialog<bool>(
            context: context,
            builder: (context) => AlertDialog(
              title: Text(familyText(context, 'Abandonner la liste ?', 'Drop the list?')),
              content: Text(familyText(context, 'Rien de ce que tu as scanné ne sera enregistré.',
                  'Nothing you scanned will be saved.')),
              actions: [
                TextButton(
                    onPressed: () => Navigator.pop(context, false), child: Text(familyText(context, 'Rester', 'Stay'))),
                FilledButton(
                    onPressed: () => Navigator.pop(context, true),
                    child: Text(familyText(context, 'Abandonner', 'Drop it'))),
              ],
            ),
          ) ??
          false);

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final count = _entries.where((e) => e.searching || e.ready).length;
    return PopScope(
      canPop: _entries.isEmpty,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop || _finishing) return;
        final navigator = Navigator.of(context);
        if (await _leave() && mounted) navigator.pop();
      },
      child: Scaffold(
        appBar: AppBar(title: Text(widget.title)),
        body: Column(
          children: [
            if (_message case final message?)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                child: Text(message, style: TextStyle(color: colors.error)),
              ),
            Expanded(
              child: _entries.isEmpty
                  ? Center(
                      child: Padding(
                        padding: const EdgeInsets.all(32),
                        child: Text(
                            familyText(
                                context,
                                'Scanne le code de l\'éditeur, qui commence par 978 ou 979, pas l\'étiquette collée par la bibliothèque.',
                                'Scan the publisher\'s barcode, which starts with 978 or 979, not the sticker of the library.'),
                            textAlign: TextAlign.center),
                      ),
                    )
                  : ListView(
                      children: [
                        for (final entry in _entries)
                          ListTile(
                            key: ObjectKey(entry),
                            leading: entry.searching
                                ? const SizedBox.square(dimension: 24, child: CircularProgressIndicator(strokeWidth: 2))
                                : Icon(
                                    entry.ready ? Icons.check_circle : Icons.help_outline,
                                    color: entry.ready ? colors.primary : colors.error,
                                  ),
                            title: Text(entry.title ??
                                (entry.searching
                                    ? familyText(context, 'Recherche…', 'Looking…')
                                    : familyText(context, 'Inconnu : ${entry.code}', 'Unknown: ${entry.code}'))),
                            subtitle: entry.note != null
                                ? Text(entry.note!)
                                : !entry.searching && entry.title == null && widget.canType
                                    ? Text(familyText(context, 'Touche pour écrire le titre', 'Tap to type the title'))
                                    : null,
                            onTap: widget.canType && !entry.searching && entry.item == null && entry.found == null
                                ? () => _type(entry)
                                : null,
                            trailing: IconButton(
                              icon: const Icon(Icons.close),
                              tooltip: familyText(context, 'Retirer', 'Remove'),
                              onPressed: () => setState(() => _entries.remove(entry)),
                            ),
                          ),
                      ],
                    ),
            ),
            SafeArea(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Row(
                  children: [
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: _scanning || _finishing ? null : _loop,
                        icon: const Icon(Icons.qr_code_scanner),
                        label: Text(familyText(context, 'Scanner', 'Scan')),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: FilledButton(
                        onPressed: _scanning || _finishing || count == 0 ? null : _finish,
                        child: _finishing
                            ? const SizedBox.square(dimension: 20, child: CircularProgressIndicator(strokeWidth: 2))
                            : Text('${widget.done} ($count)'),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _TypeDialog extends StatefulWidget {
  final BatchEntry entry;
  const _TypeDialog(this.entry);

  @override
  State<_TypeDialog> createState() => _TypeDialogState();
}

class _TypeDialogState extends State<_TypeDialog> {
  late final _title = TextEditingController(text: widget.entry.typed ?? '');
  late bool _game = widget.entry.game;

  @override
  void dispose() {
    _title.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: Text(familyText(context, 'Titre', 'Title')),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: _title,
              autofocus: true,
              textCapitalization: TextCapitalization.sentences,
              onChanged: (_) => setState(() {}),
            ),
            const SizedBox(height: 12),
            SegmentedButton<bool>(
              segments: [
                ButtonSegment(value: false, label: Text(familyText(context, 'Livre', 'Book'))),
                ButtonSegment(value: true, label: Text(familyText(context, 'Jeu', 'Game'))),
              ],
              selected: {_game},
              onSelectionChanged: (v) => setState(() => _game = v.first),
            ),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: Text(familyText(context, 'Annuler', 'Cancel'))),
          FilledButton(
              onPressed: _title.text.trim().isEmpty ? null : () => Navigator.pop(context, (_title.text.trim(), _game)),
              child: Text(familyText(context, 'Enregistrer', 'Save'))),
        ],
      );
}
