import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../controllers/app_settings_controller.dart';
import '../../controllers/database_provider.dart';
import '../../models/book_search_result.dart';
import '../../services/database.dart';
import '../../services/family_library.dart';
import '../../services/google_books_service.dart';
import '../../services/record_refresh_service.dart';
import '../settings/sections/family_section.dart' show familyText;

/// Says which sources answered, and whether Google refused to.
String sourcesText(BuildContext context, BookSearchResult? found) {
  final problem = GoogleBooksService.lastProblem;
  return [
    if (found == null)
      familyText(context, 'Aucune source ne connaît cet ISBN, ou la connexion manque.',
          'No source knows this ISBN, or there is no connection.')
    else
      'Sources : ${(found.sources.isEmpty ? [found.source] : found.sources).join(', ')}',
    if (problem != null) familyText(context, 'Google Books a refusé de répondre ($problem).', 'Google Books refused ($problem).'),
  ].join('\n');
}

/// Looks one book up again and lets the user choose what to replace.
class RefreshRecordButton extends ConsumerStatefulWidget {
  final Book book;
  const RefreshRecordButton({super.key, required this.book});

  @override
  ConsumerState<RefreshRecordButton> createState() => _RefreshRecordButtonState();
}

class _RefreshRecordButtonState extends ConsumerState<RefreshRecordButton> {
  bool _busy = false;

  Future<void> _run() async {
    final messenger = ScaffoldMessenger.of(context);
    final service = RecordRefreshService(ref.read(databaseProvider), ref.read(appSettingsProvider));
    final failed = familyText(context, 'La mise à jour a échoué.', 'The update failed.');
    setState(() => _busy = true);
    try {
      final found = await service.lookup(widget.book.isbn ?? '');
      if (!mounted) return;
      if (found == null) {
        messenger.showSnackBar(SnackBar(content: Text(sourcesText(context, null))));
        return;
      }
      await service.classify(widget.book.id, found);
      final fields = await service.compare(widget.book, found);
      if (!mounted) return;
      final chosen = await showDialog<Set<RecordField>>(
          context: context, builder: (context) => _RefreshDialog(fields, sourcesText(context, found)));
      if (chosen == null || chosen.isEmpty) return;
      await service.apply(widget.book.id, found, chosen);
    } catch (e) {
      debugPrint('Refreshing a record failed: $e');
      messenger.showSnackBar(SnackBar(content: Text(failed)));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => OutlinedButton.icon(
        onPressed: _busy ? null : _run,
        icon: _busy
            ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
            : const Icon(Icons.sync),
        label: Text(familyText(context, 'Actualiser la fiche', 'Refresh details')),
      );
}

class _RefreshDialog extends StatefulWidget {
  final Map<RecordField, (String?, String)> fields;
  final String sources;
  const _RefreshDialog(this.fields, this.sources);

  @override
  State<_RefreshDialog> createState() => _RefreshDialogState();
}

class _RefreshDialogState extends State<_RefreshDialog> {
  late final Map<RecordField, (String?, String)> _changes = {
    for (final MapEntry(:key, :value) in widget.fields.entries)
      if (value.$1 != value.$2) key: value,
  };

  /// Empty fields are ticked; replacing something is always a choice.
  late final Set<RecordField> _chosen = {
    for (final MapEntry(:key, :value) in _changes.entries)
      if (value.$1 == null) key,
  };

  String _label(RecordField field) => switch (field) {
        RecordField.title => familyText(context, 'Titre', 'Title'),
        RecordField.subtitle => familyText(context, 'Sous-titre', 'Subtitle'),
        RecordField.author => familyText(context, 'Auteur', 'Author'),
        RecordField.publisher => familyText(context, 'Éditeur', 'Publisher'),
        RecordField.pages => 'Pages',
        RecordField.year => familyText(context, 'Année', 'Year'),
        RecordField.language => familyText(context, 'Langue', 'Language'),
        RecordField.translator => familyText(context, 'Traducteur', 'Translator'),
        RecordField.series => familyText(context, 'Série', 'Series'),
        RecordField.description => familyText(context, 'Résumé', 'Description'),
        RecordField.format => 'Format',
        RecordField.cover => familyText(context, 'Couverture', 'Cover'),
      };

  String _value(RecordField field, String value) {
    if (field == RecordField.cover) return familyText(context, 'nouvelle image', 'new image');
    if (field == RecordField.format) {
      return value == 'hardcover' ? familyText(context, 'relié', 'hardcover') : familyText(context, 'broché', 'paperback');
    }
    return value.length > 140 ? '${value.substring(0, 140)}…' : value;
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: Text(familyText(context, 'Actualiser la fiche', 'Refresh details')),
        content: SizedBox(
          width: double.maxFinite,
          child: ListView(
            shrinkWrap: true,
            children: [
              Text(widget.sources),
              const SizedBox(height: 8),
              if (_changes.isEmpty) Text(familyText(context, 'La fiche est déjà à jour.', 'Already up to date.')),
              for (final MapEntry(key: field, value: (stored, fresh)) in _changes.entries)
                CheckboxListTile(
                  contentPadding: EdgeInsets.zero,
                  controlAffinity: ListTileControlAffinity.leading,
                  value: _chosen.contains(field),
                  onChanged: (v) => setState(() => v == true ? _chosen.add(field) : _chosen.remove(field)),
                  title: Text('${_label(field)} : ${_value(field, fresh)}'),
                  subtitle: stored == null || field == RecordField.cover
                      ? null
                      : Text(familyText(context, 'Actuel : ${_value(field, stored)}', 'Current: ${_value(field, stored)}')),
                ),
            ],
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: Text(familyText(context, 'Annuler', 'Cancel'))),
          FilledButton(
              onPressed: _chosen.isEmpty ? null : () => Navigator.pop(context, _chosen),
              child: Text(familyText(context, 'Appliquer', 'Apply'))),
        ],
      );
}

/// Fills the missing fields of the whole library, without replacing anything.
class CompleteRecordsButton extends ConsumerStatefulWidget {
  const CompleteRecordsButton({super.key});

  @override
  ConsumerState<CompleteRecordsButton> createState() => _CompleteRecordsButtonState();
}

class _CompleteRecordsButtonState extends ConsumerState<CompleteRecordsButton> {
  String? _progress;
  bool _stop = false;

  Future<void> _run() async {
    final messenger = ScaffoldMessenger.of(context);
    final db = ref.read(databaseProvider);
    final service = RecordRefreshService(db, ref.read(appSettingsProvider));
    setState(() {
      _stop = false;
      _progress = '…';
    });
    var completed = 0;
    final library = FamilyLibrary(db);
    await library.spreadClasses();
    final books = [
      for (final i in (await library.load()).items)
        if (!i.isGame &&
            (RecordRefreshService.isIncomplete(i.book) ||
                (i.classes.kind == null && RecordRefreshService.isBookCode(i.book.isbn))))
          i.book,
    ];
    for (var i = 0; i < books.length; i++) {
      if (!mounted || _stop) break;
      setState(() => _progress = '${i + 1} / ${books.length}');
      try {
        if (await service.complete(books[i])) completed++;
      } catch (e) {
        debugPrint('Completing a record failed: $e');
      }
      // Stays gentle with free public services.
      if (i < books.length - 1) await Future<void>.delayed(const Duration(seconds: 1));
    }
    await library.spreadClasses();
    if (!mounted) return;
    setState(() => _progress = null);
    messenger.showSnackBar(SnackBar(
        content: Text(familyText(context, '$completed fiche(s) complétée(s) sur ${books.length}',
            '$completed of ${books.length} record(s) completed'))));
  }

  @override
  Widget build(BuildContext context) {
    final progress = _progress;
    if (progress != null) {
      return Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)),
          const SizedBox(width: 12),
          Text(progress),
          TextButton(onPressed: () => _stop = true, child: Text(familyText(context, 'Arrêter', 'Stop'))),
        ],
      );
    }
    return OutlinedButton.icon(
      onPressed: _run,
      icon: const Icon(Icons.auto_fix_high_outlined),
      label: Text(familyText(context, 'Compléter toutes les fiches', 'Complete all records')),
    );
  }
}
