import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../controllers/database_provider.dart';
import '../../controllers/family_library_controller.dart';
import '../../services/family_library.dart';
import '../settings/sections/family_section.dart' show familyText;
import 'batch_scan_view.dart';
import 'family_add_flow.dart';
import 'family_dialogs.dart';

/// Remembers who lent the last book.
const lenderKey = 'family_last_lender';

DateTime defaultDue([DateTime? from]) {
  final day = from ?? DateTime.now();
  return DateTime(day.year, day.month, day.day + FamilyLibrary.loanDays);
}

/// Runs [apply] on each entry behind a waiting dialog. Returns how many went
/// through.
Future<int> _saveAll(NavigatorState navigator, List<BatchEntry> entries, Future<void> Function(BatchEntry) apply) async {
  var done = 0;
  await runWaiting<void>(navigator, (context) => familyText(context, 'Enregistrement…', 'Saving…'), () async {
    for (final entry in entries) {
      try {
        await apply(entry);
        done++;
      } catch (e) {
        debugPrint('Saving ${entry.code} failed: $e');
      }
    }
  });
  return done;
}

void _report(NavigatorState navigator, String text, {required int failed}) {
  if (!navigator.mounted) return;
  final context = navigator.context;
  ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      duration: const Duration(seconds: 6),
      content: Text([
        text,
        if (failed > 0) familyText(context, '$failed n\'ont pas pu être enregistrés.', '$failed could not be saved.'),
      ].join('\n'))));
}

/// Scans what goes back, then says what is still missing from the pile.
Future<void> scanAndReturn(NavigatorState navigator) async {
  final container = ProviderScope.containerOf(navigator.context, listen: false);
  final library = container.read(familyLibraryProvider);
  String t(String fr, String en) => familyText(navigator.context, fr, en);

  Future<void> look(BatchEntry entry) async {
    final items = FamilyLibrary.withCode((await library.load()).items, entry.code);
    if (!navigator.mounted) return;
    final item = items.where((i) => i.place == ItemPlace.borrowed).firstOrNull ??
        items.where((i) => i.place == ItemPlace.lent).firstOrNull ??
        items.firstOrNull;
    entry.item = item;
    if (item == null) return;
    entry.note = switch (item.place) {
      ItemPlace.borrowed => item.person,
      ItemPlace.lent => t('Il revient de chez ${item.person}', 'Back from ${item.person}'),
      _ => t('Il n\'est pas emprunté', 'It is not borrowed'),
    };
    entry.refused = item.place != ItemPlace.borrowed && item.place != ItemPlace.lent;
  }

  final entries = await navigator.push<List<BatchEntry>>(MaterialPageRoute(
      builder: (context) => BatchScanView(
          title: familyText(context, 'Rendre', 'Return'), done: familyText(context, 'Rendre', 'Return'), look: look)));
  if (entries == null || entries.isEmpty || !navigator.mounted) return;
  final done = await _saveAll(
      navigator,
      entries,
      (entry) => entry.item!.place == ItemPlace.borrowed
          ? library.giveBack(entry.item!.book.id)
          : library.recover(entry.item!.book.id));
  if (!navigator.mounted) return;
  _report(navigator, t('$done rendu(s) ou récupéré(s)', '$done returned or back'), failed: entries.length - done);

  final lenders = {for (final e in entries) if (e.item!.place == ItemPlace.borrowed) e.item!.person};
  final left = [
    for (final i in (await library.load()).items)
      if (i.place == ItemPlace.borrowed && lenders.contains(i.person)) i,
  ];
  if (left.isEmpty || !navigator.mounted) return;
  await showDialog<void>(
    context: navigator.context,
    builder: (context) => AlertDialog(
      title: Text(familyText(context, 'Il reste ${left.length} à rendre', '${left.length} still to return')),
      content: SingleChildScrollView(child: Text([for (final i in left) i.book.title].join('\n'))),
      actions: [FilledButton(onPressed: () => Navigator.pop(context), child: const Text('OK'))],
    ),
  );
}

/// A new return date for several loans at once.
Future<void> extendLoans(BuildContext context, WidgetRef ref, List<FamilyItem> items) async {
  final library = ref.read(familyLibraryProvider);
  final db = ref.read(databaseProvider);
  final messenger = ScaffoldMessenger.of(context);
  final today = DateTime.now();
  final latest = [for (final i in items) ?i.due].fold<DateTime?>(null, (a, b) => a == null || b.isAfter(a) ? b : a);
  final from = latest == null || latest.isBefore(today) ? today : latest;
  final day = await showDatePicker(
      context: context,
      helpText: familyText(context, 'Nouvelle date de retour', 'New return date'),
      initialDate: defaultDue(from),
      firstDate: DateTime(today.year, today.month, today.day),
      lastDate: DateTime(today.year + 5));
  if (day == null || !context.mounted) return;
  final text = familyText(context, '${items.length} à rendre le ${formatDay(context, day)}',
      '${items.length} due on ${formatDay(context, day)}');
  await db.transaction(() async {
    for (final i in items) {
      await library.setDue(i.book.id, day);
    }
  });
  messenger.showSnackBar(SnackBar(content: Text(text)));
}

/// Gives everything back without scanning, with a way to take it back.
Future<void> returnAll(BuildContext context, WidgetRef ref, List<FamilyItem> items) async {
  final library = ref.read(familyLibraryProvider);
  final db = ref.read(databaseProvider);
  final messenger = ScaffoldMessenger.of(context);
  final text = familyText(context, '${items.length} rendu(s)', '${items.length} returned');
  final undo = familyText(context, 'Annuler', 'Undo');
  Future<void> run(Future<void> Function(int) change) => db.transaction(() async {
        for (final i in items) {
          await change(i.book.id);
        }
      });
  await run(library.giveBack);
  messenger.hideCurrentSnackBar();
  messenger.showSnackBar(SnackBar(
      content: Text(text),
      duration: const Duration(seconds: 8),
      persist: false,
      action: SnackBarAction(label: undo, onPressed: () => run(library.undoGiveBack))));
}
