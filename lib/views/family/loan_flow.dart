import 'dart:async';

import 'package:drift/drift.dart' show Value;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../controllers/app_settings_controller.dart';
import '../../controllers/database_provider.dart';
import '../../controllers/family_library_controller.dart';
import '../../controllers/family_sync_controller.dart';
import '../../controllers/library_grouping_controller.dart';
import '../../controllers/maintenance_controller.dart';
import '../../controllers/shared_prefs_provider.dart';
import '../../services/database.dart';
import '../../services/family_library.dart';
import '../../services/game_lookup_service.dart';
import '../../services/record_refresh_service.dart';
import '../../services/reminder_service.dart';
import '../../utils/book_classes.dart';
import '../settings/sections/family_section.dart' show familyText;
import 'batch_scan_view.dart';
import 'class_chooser.dart';
import 'family_add_flow.dart';
import 'family_dialogs.dart';

const _lenderKey = 'family_last_lender';

DateTime defaultDue([DateTime? from]) {
  final day = from ?? DateTime.now();
  return DateTime(day.year, day.month, day.day + FamilyLibrary.loanDays);
}

/// Finds what was scanned: in the library, then in the catalogues.
Future<void> _identify(ProviderContainer container, BatchEntry entry) async {
  final library = container.read(familyLibraryProvider);
  final data = await library.load();
  entry.item = FamilyLibrary.withCode(data.items, entry.code).firstOrNull;
  if (entry.item != null) return;
  if (RecordRefreshService.isBookCode(entry.code)) {
    final service = RecordRefreshService(container.read(databaseProvider), container.read(appSettingsProvider));
    final found = await service.lookup(entry.code);
    if (found == null) return;
    entry.item = sameVolume(data, found);
    if (entry.item == null) entry.found = found;
    return;
  }
  final games = await GameLookupService().find(entry.code);
  if (games.isNotEmpty) {
    entry.typed = games.first.name;
    entry.game = true;
  }
}

/// Saves what is new in the library and returns its number.
Future<int> _save(ProviderContainer container, BatchEntry entry) async {
  if (entry.item case final item?) return item.book.id;
  final db = container.read(databaseProvider);
  final found = entry.found;
  if (found == null) {
    final id = await db.bookDao.insertBook(BooksCompanion.insert(
        title: entry.typed!, author: '', status: ReadingStatus.wantToRead, isbn: Value(entry.code)));
    if (entry.game) await container.read(familyLibraryProvider).addCategory(id, FamilyLibrary.gameCategory);
    return id;
  }
  final id = await db.bookDao.insertBook(found.toCompanion().copyWith(isbn: Value(found.isbn ?? entry.code)));
  final book = await db.bookDao.getBook(id);
  // Series, cover, type and genre.
  final service = RecordRefreshService(db, container.read(appSettingsProvider));
  try {
    if (book != null) await service.identify(book, found);
  } catch (e) {
    debugPrint('Completing a scanned book failed: $e');
  }
  return id;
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

/// One lender and one date, then every book of the pile.
Future<void> scanAndBorrow(NavigatorState navigator) async {
  final container = ProviderScope.containerOf(navigator.context, listen: false);
  final library = container.read(familyLibraryProvider);
  final prefs = container.read(sharedPrefsProvider);
  final people = knownPeople(await library.load(), library: true);
  if (!navigator.mounted) return;
  var context = navigator.context;
  final loan = await askLoan(context,
      title: familyText(context, 'Emprunter', 'Borrow'),
      personLabel: familyText(context, 'À quelle bibliothèque, ou à qui ?', 'From which library, or whom?'),
      suggestions: people,
      person: prefs.getString(_lenderKey) ?? 'Bibliothèque',
      due: defaultDue(),
      action: familyText(context, 'Scanner', 'Scan'));
  if (loan == null || !navigator.mounted) return;
  final (person, due) = loan;
  await prefs.setString(_lenderKey, person);
  if (!navigator.mounted) return;
  context = navigator.context;
  final locale = Localizations.localeOf(context).toString();
  String t(String fr, String en) => familyText(navigator.context, fr, en);

  Future<void> look(BatchEntry entry) async {
    await _identify(container, entry);
    if (!navigator.mounted) return;
    final item = entry.item;
    if (item == null) {
      if (entry.title == null && !RecordRefreshService.isBookCode(entry.code)) {
        entry.note = t('Ce n\'est pas un code de livre. Scanne celui qui commence par 978 ou 979, ou touche pour écrire le titre.',
            'Not a book number. Scan the one starting with 978 or 979, or tap to type the title.');
      }
      return;
    }
    final since = item.since;
    final notes = [
      switch (item.place) {
        ItemPlace.owned => t('Il est déjà à vous : laissé de côté', 'It is already yours: left out'),
        ItemPlace.lent => t('Il est à vous, et prêté : laissé de côté', 'It is yours, and lent: left out'),
        ItemPlace.borrowed => t('Déjà emprunté : la date de retour change', 'Already borrowed: new return date'),
        ItemPlace.returned => since == null
            ? t('Déjà emprunté une fois', 'Borrowed before')
            : t('Déjà emprunté, rendu en ${DateFormat.yMMMM(locale).format(since)}',
                'Borrowed before, returned in ${DateFormat.yMMMM(locale).format(since)}'),
        ItemPlace.wish => t('Il était dans À acheter', 'It was on the wish list'),
        ItemPlace.gone => t('Vous l\'aviez avant', 'You used to have it'),
      },
      if (item.readByMe) item.isGame ? t('Déjà joué', 'Already played') : t('Déjà lu', 'Already read'),
    ];
    entry.note = notes.join(' · ');
    entry.refused = item.isOwned;
  }

  final entries = await navigator.push<List<BatchEntry>>(MaterialPageRoute(
      builder: (context) => BatchScanView(
          title: person, done: familyText(context, 'Emprunter', 'Borrow'), look: look, canType: true)));
  if (entries == null || entries.isEmpty || !navigator.mounted) return;

  final done = await _saveAll(navigator, entries, (entry) async {
    final id = await _save(container, entry);
    entry.item?.place == ItemPlace.borrowed
        ? await library.setDue(id, due)
        : await library.borrow(id, person: person, due: due);
  });
  if (!navigator.mounted) return;
  final when = due == null ? null : formatDay(navigator.context, due);
  _report(
      navigator,
      when == null
          ? t('$done emprunté(s) : $person', '$done borrowed: $person')
          : t('$done emprunté(s) : $person, retour le $when', '$done borrowed: $person, due on $when'),
      failed: entries.length - done);
  if (due != null && container.read(remindersProvider)) await ReminderService.askPermission();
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

/// Adds our own books one after the other. What they have in common is only
/// asked once.
Future<void> scanManyOwn(NavigatorState navigator) async {
  final container = ProviderScope.containerOf(navigator.context, listen: false);
  final library = container.read(familyLibraryProvider);
  final common = await showModalBottomSheet<({BookClass classes, ReadChoice reading})>(
      context: navigator.context, isScrollControlled: true, showDragHandle: true, builder: (_) => const _CommonSheet());
  if (common == null || !navigator.mounted) return;
  final here = container.read(hereProvider);
  String t(String fr, String en) => familyText(navigator.context, fr, en);

  Future<void> look(BatchEntry entry) async {
    await _identify(container, entry);
    if (!navigator.mounted) return;
    final item = entry.item;
    if (item == null) return;
    final label = placeLabel(navigator.context, item);
    // On the wish list: now it is bought.
    entry.refused = item.place != ItemPlace.wish;
    entry.note = item.place == ItemPlace.wish
        ? t('Il était dans À acheter', 'It was on the wish list')
        : label == null
            ? t('Vous l\'avez déjà', 'You already have it')
            : '$label : ${t('laissé de côté', 'left out')}';
  }

  final entries = await navigator.push<List<BatchEntry>>(MaterialPageRoute(
      builder: (context) => BatchScanView(
          title: familyText(context, 'Plusieurs à la suite', 'Several in a row'),
          done: familyText(context, 'Ajouter', 'Add'),
          look: look,
          canType: true)));
  if (entries == null || entries.isEmpty || !navigator.mounted) return;
  final done = await _saveAll(navigator, entries, (entry) async {
    final id = await _save(container, entry);
    if (entry.item != null) {
      await library.markBought(id, home: here);
    } else if (!FamilyLibrary.sameLabel(here, FamilyLibrary.mainHome)) {
      await library.setHome(id, here);
    }
    if (!entry.game && !common.classes.isEmpty) {
      final item = (await library.load()).items.where((i) => i.book.id == id).firstOrNull;
      if (item != null && !item.isGame) await library.setClasses(id, common.classes.completedBy(item.classes));
    }
    switch (common.reading) {
      case ReadChoice.none:
        break;
      case ReadChoice.me:
        await library.setRead(id, true, dated: false);
      case ReadChoice.together:
        await library.setReadTogether(id, dated: false);
    }
  });
  if (navigator.mounted) _report(navigator, t('$done ajouté(s)', '$done added'), failed: entries.length - done);
}

class _CommonSheet extends ConsumerStatefulWidget {
  const _CommonSheet();

  @override
  ConsumerState<_CommonSheet> createState() => _CommonSheetState();
}

class _CommonSheetState extends ConsumerState<_CommonSheet> {
  var _classes = const BookClass();
  var _reading = ReadChoice.none;

  @override
  Widget build(BuildContext context) {
    final shared = ref.watch(familySyncProvider.select((s) => s.config != null));
    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(familyText(context, 'Plusieurs à la suite', 'Several in a row'),
                style: Theme.of(context).textTheme.titleMedium),
            Text(familyText(context, 'Ce que toute la pile a en commun. Tu peux ne rien choisir.',
                'What the whole pile has in common. You can leave it empty.')),
            const SizedBox(height: 12),
            ClassChips(value: _classes, onChanged: (v) => setState(() => _classes = v)),
            const SizedBox(height: 8),
            Wrap(spacing: 6, children: [
              for (final (value, label) in [
                (ReadChoice.me, familyText(context, 'Je les ai lus', 'I read them')),
                if (shared) (ReadChoice.together, familyText(context, 'On les a lus ensemble', 'We read them together')),
              ])
                ChoiceChip(
                    label: Text(label),
                    selected: _reading == value,
                    onSelected: (on) => setState(() => _reading = on ? value : ReadChoice.none)),
            ]),
            const SizedBox(height: 16),
            FilledButton.icon(
                onPressed: () => Navigator.pop(context, (classes: _classes, reading: _reading)),
                icon: const Icon(Icons.qr_code_scanner),
                label: Text(familyText(context, 'Scanner', 'Scan'))),
          ],
        ),
      ),
    );
  }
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
