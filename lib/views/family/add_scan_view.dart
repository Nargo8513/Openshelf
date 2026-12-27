import 'dart:async';

import 'package:drift/drift.dart' show BooleanExpressionOperators, Value;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../controllers/database_provider.dart';
import '../../controllers/family_library_controller.dart';
import '../../controllers/family_sync_controller.dart';
import '../../controllers/library_grouping_controller.dart';
import '../../controllers/maintenance_controller.dart';
import '../../controllers/shared_prefs_provider.dart';
import '../../models/book_search_result.dart';
import '../../services/cover_service.dart';
import '../../services/database.dart';
import '../../services/family_library.dart';
import '../../services/game_lookup_service.dart';
import '../../services/record_refresh_service.dart';
import '../../services/reminder_service.dart';
import '../../utils/book_classes.dart';
import '../../utils/book_groups.dart' show numberRanges;
import '../../utils/text_fold.dart';
import '../barcode_scanner/barcode_scanner_view.dart';
import '../book_detail/book_detail_view.dart';
import '../book_detail/widgets/record_page.dart' show RecordButtons;
import '../settings/sections/family_section.dart' show familyText;
import 'bgg_widgets.dart' show bggServiceProvider;
import 'bulk_actions.dart' show askHome;
import 'class_chooser.dart';
import 'family_add_flow.dart';
import 'family_dialogs.dart';
import 'game_picker_view.dart';
import 'group_books_view.dart' show SeriesBooksView;
import 'loan_flow.dart' show defaultDue, lenderKey;
import 'surprise_dialog.dart';

/// What stays the same from one scan to the next.
class AddDefaults {
  final AddTarget target;
  final String person;
  final DateTime? due;

  /// House of the new books, the one of this phone when null.
  final String? home;

  /// How many were added since the first scan.
  final int added;
  const AddDefaults({this.target = AddTarget.library, this.person = '', this.due, this.home, this.added = 0});
}

/// What the catalogues know about a code.
typedef AddLookup = ({BookSearchResult? book, GameMatch? game, bool failed});

/// How the page was left. [series] when several volumes are to be added.
typedef AddOutcome = ({
  bool next,
  int? id,
  ({BookSearchResult found, BookClass classes, ReadChoice reading})? series,
  AddDefaults keep,
});

Future<String?> _scan(NavigatorState navigator) =>
    navigator.push<String>(MaterialPageRoute(builder: (_) => const BarcodeScannerView()));

/// Scans a book or a game, and shows one page where everything is chosen
/// before it is saved.
Future<void> scanAndAdd(NavigatorState navigator, {AddDefaults? start}) async {
  final container = ProviderScope.containerOf(navigator.context, listen: false);
  var keep = start ?? const AddDefaults();
  while (true) {
    final code = await _scan(navigator);
    if (!navigator.mounted) return;
    if (code == null) {
      if (keep.added > 0) {
        ScaffoldMessenger.of(navigator.context).showSnackBar(SnackBar(
            content: Text(familyText(navigator.context, '${keep.added} ajouté(s)', '${keep.added} added'))));
      }
      return;
    }
    final outcome = await navigator
        .push<AddOutcome>(MaterialPageRoute(builder: (_) => AddItemView(code: code, defaults: keep)));
    if (outcome == null || !navigator.mounted) return;
    keep = outcome.keep;
    if (outcome.next) continue;
    return _finish(navigator, container, outcome);
  }
}

Future<void> _finish(NavigatorState navigator, ProviderContainer container, AddOutcome outcome) async {
  if (outcome.series case final series?) {
    await addSeries(navigator, container, series.found,
        classes: series.classes,
        reading: series.reading,
        source: switch (outcome.keep.target) {
          AddTarget.wish => VolumeSource.wish,
          _ => VolumeSource.home,
        });
    if (!navigator.mounted) return;
    final name = await container.read(familyLibraryProvider).seriesName(series.found.series!);
    if (!navigator.mounted) return;
    await navigator.push(MaterialPageRoute<void>(builder: (_) => SeriesBooksView(name: name)));
    return;
  }
  final id = outcome.id;
  final book = id == null ? null : await container.read(databaseProvider).bookDao.getBook(id);
  if (book == null || !navigator.mounted) return;
  await navigator.push(MaterialPageRoute<void>(builder: (_) => BookDetailView(book: book)));
}

/// The same page, for things that belong to somebody else. The lender and the
/// date are kept from one book to the next.
Future<void> scanAndBorrow(NavigatorState navigator) {
  final container = ProviderScope.containerOf(navigator.context, listen: false);
  return scanAndAdd(navigator,
      start: AddDefaults(
          target: AddTarget.borrowed,
          person: container.read(sharedPrefsProvider).getString(lenderKey) ?? 'Bibliothèque',
          due: defaultDue()));
}

/// Searches a game by its name, then adds it. [title] is searched at once.
Future<void> addGameByName(NavigatorState navigator, {String title = ''}) async {
  final container = ProviderScope.containerOf(navigator.context, listen: false);
  final match = await navigator
      .push<GameMatch>(MaterialPageRoute(builder: (_) => GamePickerView(title: title, byHand: true)));
  if (match == null || !navigator.mounted) return;
  final outcome = await navigator.push<AddOutcome>(MaterialPageRoute(builder: (_) => AddItemView(match: match)));
  if (outcome == null || !navigator.mounted) return;
  if (outcome.next) return scanAndAdd(navigator, start: outcome.keep);
  await _finish(navigator, container, outcome);
}

/// In a shop: says whether we have it, and adds nothing.
Future<void> scanAndCheck(NavigatorState navigator) async {
  final container = ProviderScope.containerOf(navigator.context, listen: false);
  final library = container.read(familyLibraryProvider);
  while (true) {
    final code = await _scan(navigator);
    if (code == null || !navigator.mounted) return;
    var item = await library.findByCode(code);
    final data = await library.load();
    if (!navigator.mounted) return;
    BookSearchResult? found;
    final isBook = RecordRefreshService.isBookCode(code);
    if (item == null && isBook) {
      found = await runWaiting(navigator, (context) => familyText(context, 'Recherche du livre…', 'Looking for the book…'),
          () => recordService(container).lookup(code));
      // Another edition of a volume we have.
      if (found != null) item = sameVolume(data, found);
      if (!navigator.mounted) return;
    }
    final name = item?.book.collectionName ?? found?.series;
    final series = name == null || (item?.isGame ?? false)
        ? null
        : data.series.where((s) => foldText(s.name) == foldText(name)).firstOrNull;
    final answer = await showDialog<_After>(
        context: navigator.context, builder: (_) => _CheckDialog(item: item, found: found, series: series, isBook: isBook));
    if (answer == null || !navigator.mounted) return;
    if (answer == _After.next) continue;
    final book = item!.book;
    await navigator.push(MaterialPageRoute<void>(builder: (_) => BookDetailView(book: book)));
    return;
  }
}

enum _After { next, record }

class _CheckDialog extends StatelessWidget {
  final FamilyItem? item;
  final BookSearchResult? found;
  final SeriesInfo? series;
  final bool isBook;
  const _CheckDialog({required this.item, required this.found, required this.series, required this.isBook});

  @override
  Widget build(BuildContext context) {
    String t(String fr, String en) => familyText(context, fr, en);
    final colors = Theme.of(context).colorScheme;
    final item = this.item;
    final ours = item?.isOwned ?? false;
    final title = item?.book.title ?? found?.title;
    final owned = series?.owned ?? const <int>{};
    return AlertDialog(
      icon: Icon(ours ? Icons.check_circle : Icons.cancel_outlined, size: 56, color: ours ? colors.primary : colors.error),
      title: Text(ours ? t('Oui, vous l\'avez', 'Yes, you have it') : t('Non, vous ne l\'avez pas', 'No, you do not have it'),
          textAlign: TextAlign.center),
      content: Text([
        ?title,
        if (item != null) placeLabel(context, item) ?? item.home ?? t('En numérique', 'As an e-book'),
        if (item != null && item.readByMe) item.isGame ? t('Déjà joué', 'Already played') : t('Déjà lu', 'Already read'),
        if (series != null && owned.isNotEmpty)
          t('${series!.name} : vous avez ', '${series!.name}: you have ') + numberRanges(owned, to: t(' à ', ' to ')),
        if (item == null && isBook && found == null)
          t('Aucun catalogue ne connaît ce code : cherche aussi son titre.', 'No catalogue knows this code: search its title too.'),
        if (item == null && !isBook)
          t('Un jeu ajouté sans code-barres n\'est pas reconnu : cherche aussi son nom.',
              'A game added without a barcode is not recognized: search its name too.'),
      ].join('\n')),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: Text(t('Fermer', 'Close'))),
        if (item != null)
          TextButton(onPressed: () => Navigator.pop(context, _After.record), child: Text(t('Voir la fiche', 'Open'))),
        FilledButton(onPressed: () => Navigator.pop(context, _After.next), child: Text(t('Scanner un autre', 'Scan another'))),
      ],
    );
  }
}

/// Everything about what was just scanned, on one page: nothing closes it but
/// the two buttons at the bottom.
class AddItemView extends ConsumerStatefulWidget {
  /// Null for a game searched by its name.
  final String? code;

  /// The game chosen by its name.
  final GameMatch? match;
  final AddDefaults defaults;

  /// Asks the catalogues. Replaceable in tests.
  final Future<AddLookup> Function(String code)? lookup;
  const AddItemView({super.key, this.code, this.match, this.defaults = const AddDefaults(), this.lookup});

  @override
  ConsumerState<AddItemView> createState() => _AddItemViewState();
}

enum _Start { none, me, together, now }

class _AddItemViewState extends ConsumerState<AddItemView> {
  final _title = TextEditingController();
  final _author = TextEditingController();
  final _series = TextEditingController();
  final _number = TextEditingController();
  late final _person = TextEditingController(text: widget.defaults.person);
  late AddTarget _target = widget.defaults.target;
  late DateTime? _due = widget.defaults.due;
  late String _home = widget.defaults.home ?? ref.read(hereProvider);

  bool _searching = true;
  bool _saving = false;

  /// Shows the fields behind the pencil.
  bool _editing = false;
  bool _failed = false;
  late bool _game = widget.code == null || !RecordRefreshService.isBookCode(widget.code);
  String? _error;

  /// Already ours, or already borrowed: only says so.
  FamilyItem? _known;

  /// The known one has another barcode.
  bool _otherCode = false;

  /// On the wish list, returned or gone: its record is used again.
  FamilyItem? _item;
  BookSearchResult? _found;
  GameMatch? _match;
  BookClass _classes = const BookClass();
  _Start _start = _Start.none;
  bool _pile = false;
  bool _whole = false;

  /// Hidden from the others until then.
  Surprise? _surprise;

  String _t(String fr, String en) => familyText(context, fr, en);

  @override
  void initState() {
    super.initState();
    if (widget.code case final code?) {
      _look(code);
    } else if (widget.match case final match?) {
      _lookByName(match);
    } else {
      _searching = false;
      _editing = true;
    }
  }

  @override
  void dispose() {
    for (final c in [_title, _author, _series, _number, _person]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<AddLookup> _ask(String code) async {
    final container = ProviderScope.containerOf(context, listen: false);
    if (RecordRefreshService.isBookCode(code)) {
      try {
        return (book: await recordService(container).lookup(code), game: null, failed: false);
      } catch (e) {
        debugPrint('Book lookup failed: $e');
        return (book: null, game: null, failed: true);
      }
    }
    final bgg = container.read(bggServiceProvider);
    try {
      var games = await GameLookupService().find(code);
      if (bgg != null && games.isNotEmpty) {
        try {
          games = await bgg.withDetails(games.take(1).toList());
        } catch (e) {
          debugPrint('Game details failed: $e');
        }
      }
      return (book: null, game: games.firstOrNull, failed: false);
    } catch (e) {
      debugPrint('Game lookup failed: $e');
      return (book: null, game: null, failed: true);
    }
  }

  static bool _isHere(FamilyItem i) => i.isOwned || i.place == ItemPlace.borrowed;

  Future<void> _look(String code) async {
    final library = ref.read(familyLibraryProvider);
    final here = ref.read(hereProvider);
    final known = await library.findByCode(code, home: here);
    if (!mounted) return;
    if (known != null) {
      setState(() {
        _searching = false;
        _isHere(known) ? _known = known : _use(known);
      });
      return;
    }
    final (book: found, game: match, failed: failed) = await (widget.lookup ?? _ask)(code);
    if (!mounted) return;
    final same = found == null ? null : sameVolume(await library.load(), found);
    final guess =
        found == null ? const BookClass() : (await library.seriesClasses(found.series)).completedBy(BookClass.guess(found));
    if (!mounted) return;
    setState(() {
      _searching = false;
      _failed = failed;
      _found = found;
      _classes = guess;
      if (found != null) {
        _title.text = found.title;
        _author.text = found.authors.where((a) => a != 'Unknown Author').join(', ');
        _series.text = found.series ?? '';
        _number.text = found.seriesNumber?.toString() ?? '';
      }
      if (match != null) _take(match);
      if (same != null) {
        _otherCode = true;
        _isHere(same) ? _known = same : _use(same);
      }
      _editing = _title.text.trim().isEmpty;
    });
  }

  /// A name has no barcode to tell that we already have the game.
  Future<void> _lookByName(GameMatch match) async {
    final names = {foldText(match.name), for (final n in match.names) foldText(n)};
    final same = [
      for (final i in (await ref.read(familyLibraryProvider).load()).items)
        if (i.isGame &&
            (match.id != null && i.game.bggId != null
                ? i.game.bggId == match.id
                : names.contains(foldText(i.book.title))))
          i,
    ];
    final known = same.where(_isHere).firstOrNull ?? same.firstOrNull;
    if (!mounted) return;
    setState(() {
      _searching = false;
      _take(match);
      // Typed by hand, the rest is still to be written.
      _editing = match.id == null;
      if (known != null) _isHere(known) ? _known = known : _use(known);
    });
  }

  /// Works on a record that is already there.
  void _use(FamilyItem item) {
    _item = item;
    _game = item.isGame;
    _title.text = item.book.title;
    _author.text = item.book.author;
    _series.text = item.book.collectionName ?? '';
    _number.text = item.book.collectionNumber?.toString() ?? '';
    _classes = item.classes.completedBy(_classes);
    if (item.readByMe) _start = _Start.me;
  }

  void _take(GameMatch match) {
    _match = match;
    _game = true;
    _title.text = match.name;
    if (match.designers.isNotEmpty) _author.text = match.designers;
  }

  Future<void> _findGame() async {
    final match = await Navigator.push<GameMatch>(
        context,
        MaterialPageRoute(
            builder: (_) => GamePickerView(code: widget.code, title: _title.text.trim(), byHand: true)));
    if (match != null && mounted) setState(() => _take(match));
  }

  AddDefaults get _keep => AddDefaults(
      target: _target,
      person: _person.text.trim(),
      due: _due,
      home: _home,
      added: widget.defaults.added + 1);

  Future<void> _save({required bool next}) async {
    if (_saving) return;
    final title = _title.text.trim();
    if (title.isEmpty) {
      setState(() {
        _editing = true;
        _error = _t('Écris d\'abord le titre.', 'Type the title first.');
      });
      return;
    }
    if (_target == AddTarget.borrowed && _person.text.trim().isEmpty) {
      setState(() => _error = _t('Indique à qui il est.', 'Say whose it is.'));
      return;
    }
    final navigator = Navigator.of(context);
    if (_whole) {
      final found = _found ?? BookSearchResult(title: title, authors: const [], isbn: widget.code, source: '');
      navigator.pop<AddOutcome>((
        next: false,
        id: null,
        series: (
          found: found.copyWith(
              authors: [if (_author.text.trim().isNotEmpty) _author.text.trim()],
              series: _series.text.trim(),
              seriesNumber: int.tryParse(_number.text)),
          classes: _classes,
          reading: switch (_start) {
            _Start.me => ReadChoice.me,
            _Start.together => ReadChoice.together,
            _ => ReadChoice.none,
          }
        ),
        keep: _keep,
      ));
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    final container = ProviderScope.containerOf(context, listen: false);
    try {
      final id = await container.read(databaseProvider).transaction(() => _store(container, title));
      if (_target == AddTarget.borrowed) {
        await container.read(sharedPrefsProvider).setString(lenderKey, _person.text.trim());
        if (_due != null && container.read(remindersProvider)) unawaited(ReminderService.askPermission());
      }
      // The cover comes later: nobody waits for it.
      unawaited(_complete(container, id));
      HapticFeedback.mediumImpact();
      if (mounted) navigator.pop<AddOutcome>((next: next, id: id, series: null, keep: _keep));
    } catch (e) {
      debugPrint('Adding failed: $e');
      if (mounted) {
        setState(() {
          _saving = false;
          _error = _t('L\'enregistrement a échoué. Rien n\'a été ajouté.', 'Saving failed. Nothing was added.');
        });
      }
    }
  }

  Future<int> _store(ProviderContainer container, String title) async {
    final db = container.read(databaseProvider);
    final library = container.read(familyLibraryProvider);
    final item = _item;
    final author = _author.text.trim();
    final series = _series.text.trim();
    final number = int.tryParse(_number.text);
    final code = widget.code;
    final int id;
    if (item != null) {
      id = item.book.id;
      await (db.update(db.books)..where((b) => b.id.equals(id))).write(BooksCompanion(
          title: Value(title),
          author: Value(author),
          isbn: code != null && ((item.book.isbn ?? '').isEmpty || _otherCode) ? Value(code) : const Value.absent()));
    } else {
      final base = _game
          ? BooksCompanion.insert(
              title: title, author: author, status: ReadingStatus.wantToRead, coverUrl: Value(_match?.imageUrl))
          : _found?.toCompanion() ?? BooksCompanion.insert(title: title, author: author, status: ReadingStatus.wantToRead);
      id = await db.bookDao
          .insertBook(base.copyWith(title: Value(title), author: Value(author), isbn: Value(_found?.isbn ?? code)));
      if (_game) await library.addCategory(id, FamilyLibrary.gameCategory);
    }
    if (_game) {
      if (_match case final match? when !match.details.isEmpty) {
        await library.setGame(id, (item?.game ?? const GameDetails()).completedBy(match.details));
      }
    } else {
      final before = item?.book;
      if (series != (before?.collectionName ?? '') || (series.isNotEmpty && number != before?.collectionNumber)) {
        await library.setSeriesOf(series.isEmpty ? null : series, {id: number});
      }
      if (item != null || !_classes.isEmpty) await library.setClasses(id, _classes);
    }
    switch (_target) {
      case AddTarget.library:
        if (item != null) {
          await library.markBought(id, home: _home);
        } else if (!FamilyLibrary.sameLabel(_home, FamilyLibrary.mainHome)) {
          await library.setHome(id, _home);
        }
      case AddTarget.borrowed:
        await library.borrow(id, person: _person.text.trim(), due: _due);
      case AddTarget.wish:
        if (item?.place != ItemPlace.wish) {
          await library.addWish(id, member: container.read(familySyncProvider).config?.name);
        }
    }
    switch (_start) {
      case _Start.none:
        break;
      case _Start.me:
        await library.setRead(id, true, dated: false);
      case _Start.together:
        await library.setReadTogether(id, dated: false);
      case _Start.now:
        await library.startReading(id);
    }
    if (_pile && _start == _Start.none) await library.addToPile([id]);
    // In the same transaction: the next sync must not share it before.
    if (_surprise case final surprise? when _target == AddTarget.library) {
      await library.setSurprise(id, surprise.at, teaser: surprise.teaser);
    }
    return id;
  }

  /// Runs after the page is closed: uses nothing of it.
  Future<void> _complete(ProviderContainer container, int id) async {
    final (found, match, item) = (_found, _match, _item);
    final db = container.read(databaseProvider);
    try {
      if (found != null && !_game) {
        final service = recordService(container);
        if (item == null) {
          if (found.coverUrl != null) await service.apply(id, found, {RecordField.cover});
        } else if (await db.bookDao.getBook(id) case final book?) {
          await service.identify(book, found);
        }
      } else if (match?.imageUrl case final url?) {
        final path = await CoverService.saveCoverFromUrl(url, shouldCrop: false);
        if (path == null) return;
        await (db.update(db.books)..where((b) => b.id.equals(id) & b.coverPath.isNull()))
            .write(BooksCompanion(coverPath: Value(path)));
      }
    } catch (e) {
      debugPrint('Completing what was added failed: $e');
    }
  }

  @override
  Widget build(BuildContext context) {
    final added = widget.defaults.added;
    return Scaffold(
      appBar: AppBar(
        leading: CloseButton(onPressed: () => Navigator.pop(context)),
        title: Text(_known != null
            ? _t('Déjà enregistré', 'Already there')
            : _game
                ? _t('Nouveau jeu', 'New game')
                : _t('Nouveau livre', 'New book')),
        actions: [
          if (added > 0)
            Padding(
                padding: const EdgeInsets.only(right: 16),
                child: Center(child: Text(_t('$added ajouté(s)', '$added added')))),
        ],
      ),
      body: _searching
          ? Center(
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                const CircularProgressIndicator(),
                const SizedBox(height: 16),
                Text(_t('Recherche…', 'Looking…')),
              ]),
            )
          : _known != null
              ? _alreadyThere(_known!)
              : _form(),
      bottomNavigationBar: _searching || _known != null
          ? null
          : SafeArea(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (_error case final error?)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: Text(error, style: TextStyle(color: Theme.of(context).colorScheme.error)),
                      ),
                    FilledButton(
                      onPressed: _saving ? null : () => _save(next: false),
                      child: _saving
                          ? const SizedBox.square(dimension: 20, child: CircularProgressIndicator(strokeWidth: 2))
                          : Text(_whole ? _t('Choisir les tomes', 'Choose the volumes') : _t('Enregistrer', 'Save')),
                    ),
                    if (!_whole)
                      OutlinedButton.icon(
                        onPressed: _saving ? null : () => _save(next: true),
                        icon: const Icon(Icons.qr_code_scanner),
                        label: Text(_t('Enregistrer et scanner le suivant', 'Save and scan the next')),
                      ),
                  ],
                ),
              ),
            ),
    );
  }

  Widget _alreadyThere(FamilyItem known) {
    // Changes made with the buttons show at once.
    final item =
        ref.watch(familyDataProvider).value?.items.where((i) => i.book.id == known.book.id).firstOrNull ?? known;
    final library = ref.read(familyLibraryProvider);
    final keep = AddDefaults(
        target: _target, person: widget.defaults.person, due: _due, home: widget.defaults.home, added: widget.defaults.added);
    void leave({required bool next}) => Navigator.pop<AddOutcome>(
        context, (next: next, id: next ? null : item.book.id, series: null, keep: keep));
    final renew = widget.defaults.target == AddTarget.borrowed && item.place == ItemPlace.borrowed ? _due : null;
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Text(
            switch (item.place) {
              ItemPlace.borrowed => _t('Vous l\'empruntez déjà', 'You already borrow it'),
              ItemPlace.lent => _t('Vous l\'avez, mais il est prêté', 'You have it, but it is lent'),
              _ => _t('Vous l\'avez déjà', 'You already have it'),
            },
            style: Theme.of(context).textTheme.titleLarge),
        const SizedBox(height: 8),
        Text([
          item.book.title,
          if (item.book.author.trim().isNotEmpty) item.book.author,
          placeLabel(context, item) ?? item.home ?? _t('En numérique', 'As an e-book'),
          if (item.due case final due?) _t('Retour le ${formatDay(context, due)}', 'Due on ${formatDay(context, due)}'),
          if (_otherCode)
            (item.book.isbn ?? '').isEmpty
                ? _t('Sa fiche n\'avait pas d\'ISBN.', 'Its record had no ISBN.')
                : _t('Sa fiche a un autre ISBN.', 'Its record has another ISBN.'),
        ].join('\n')),
        const SizedBox(height: 16),
        RecordButtons(book: item.book, item: item, piled: item.inPile),
        const SizedBox(height: 16),
        FilledButton.icon(
            onPressed: () => leave(next: true),
            icon: const Icon(Icons.qr_code_scanner),
            label: Text(_t('Scanner le suivant', 'Scan the next'))),
        OutlinedButton(onPressed: () => leave(next: false), child: Text(_t('Voir la fiche', 'Open the record'))),
        if (renew != null)
          OutlinedButton(
              onPressed: () async {
                await library.setDue(item.book.id, renew);
                if (mounted) leave(next: true);
              },
              child: Text(_t('Prolonger jusqu\'au ${formatDay(context, renew)}', 'Extend to ${formatDay(context, renew)}'))),
        if (_otherCode && _found != null)
          OutlinedButton(
              onPressed: () async {
                final container = ProviderScope.containerOf(context, listen: false);
                await recordService(container).identify(item.book, _found!, replaceIsbn: true);
                if (mounted) leave(next: false);
              },
              child: Text(_t('C\'est lui, prendre cet ISBN', 'Same one, use this ISBN'))),
        TextButton(
            onPressed: () => setState(() {
                  // Another copy starts from what is known of the first.
                  if (_found == null) {
                    final book = item.book;
                    _found = item.isGame
                        ? null
                        : BookSearchResult(
                            title: book.title,
                            subtitle: book.subtitle,
                            authors: [book.author],
                            isbn: book.isbn,
                            source: '',
                            publisher: book.publisher,
                            publishYear: book.publishYear,
                            pageCount: book.totalPages,
                            description: book.description,
                            language: book.language,
                            translator: book.translator,
                            coverUrl: book.coverUrl,
                            format: book.bookFormat == BookFormat.digital ? null : book.bookFormat);
                    _use(item);
                    _item = null;
                    _start = _Start.none;
                  }
                  _known = null;
                  _editing = false;
                }),
            child: Text(_t('Ajouter un autre exemplaire', 'Add another copy'))),
      ],
    );
  }

  Widget _chip(String label, bool selected, VoidCallback onTap) =>
      FilterChip(label: Text(label), selected: selected, onSelected: (_) => setState(onTap));

  Widget _form() {
    final titles = Theme.of(context).textTheme.titleSmall;
    final shared = ref.watch(familySyncProvider.select((s) => s.config != null));
    final series = _series.text.trim();
    final number = _number.text.trim();
    final kept = _target != AddTarget.wish;
    void start(_Start value) {
      _start = _start == value ? _Start.none : value;
      if (_start == _Start.together) _surprise = null;
      if (_start != _Start.none) _pile = false;
    }

    // Short, and every field has to stay alive while scrolling.
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        if (_item case final item?)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Text(
                switch (item.place) {
                  ItemPlace.wish => _t('Il était dans « À acheter ».', 'It was on the wish list.'),
                  ItemPlace.gone => _t('Vous l\'aviez avant.', 'You used to have it.'),
                  _ => item.since == null
                      ? _t('Déjà emprunté une fois.', 'Borrowed before.')
                      : _t('Déjà emprunté, rendu le ${formatDay(context, item.since!)}.',
                          'Borrowed before, returned on ${formatDay(context, item.since!)}.'),
                },
                style: TextStyle(color: Theme.of(context).colorScheme.onPrimaryContainer)),
          ),
        if (_editing) ...[
          if (widget.code != null && _found == null && _match == null && _item == null)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Text(_failed
                  ? _t('Les catalogues ne répondent pas. Écris le titre, le code est gardé.',
                      'The catalogues do not answer. Type the title, the code is kept.')
                  : _game
                      ? _t('Code inconnu. Cherche le jeu par son nom. Si c\'est un livre, scanne le code qui commence par 978 ou 979.',
                          'Unknown code. Search the game by its name. For a book, scan the code that starts with 978 or 979.')
                      : _t('Livre introuvable. Écris son titre, le code est gardé.',
                          'Book not found. Type its title, the code is kept.')),
            ),
          TextField(
              controller: _title,
              textCapitalization: TextCapitalization.sentences,
              onChanged: (_) => setState(() => _error = null),
              decoration: InputDecoration(labelText: _game ? _t('Nom du jeu', 'Game name') : _t('Titre', 'Title'))),
          TextField(
              controller: _author,
              textCapitalization: TextCapitalization.words,
              decoration:
                  InputDecoration(labelText: _game ? _t('Auteur ou éditeur', 'Author or publisher') : _t('Auteur', 'Author'))),
          if (!_game)
            Row(children: [
              Expanded(
                flex: 3,
                child: TextField(
                    controller: _series,
                    textCapitalization: TextCapitalization.sentences,
                    onChanged: (_) => setState(() {}),
                    decoration: InputDecoration(labelText: _t('Série (facultatif)', 'Series (optional)'))),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: TextField(
                    controller: _number,
                    keyboardType: TextInputType.number,
                    inputFormatters: [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(4)],
                    onChanged: (_) => setState(() {}),
                    decoration: InputDecoration(labelText: _t('Tome', 'Volume'))),
              ),
            ]),
          const SizedBox(height: 8),
        ] else
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: _picture(),
            title: Text(_title.text, style: Theme.of(context).textTheme.titleMedium),
            subtitle: Text([
              if (_author.text.trim().isNotEmpty) _author.text.trim(),
              if (series.isNotEmpty && !_game) number.isEmpty ? series : _t('$series, tome $number', '$series, volume $number'),
            ].join('\n')),
            trailing: IconButton(
                icon: const Icon(Icons.edit_outlined),
                tooltip: _t('Corriger', 'Correct'),
                onPressed: () => setState(() => _editing = true)),
          ),
        Wrap(spacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
          if (_item == null && widget.code != null)
            for (final (value, icon, label) in [
              (false, Icons.menu_book_outlined, _t('Livre', 'Book')),
              (true, Icons.casino_outlined, _t('Jeu', 'Game')),
            ])
              ChoiceChip(
                  avatar: Icon(icon, size: 18),
                  showCheckmark: false,
                  label: Text(label),
                  selected: _game == value,
                  onSelected: (_) => setState(() {
                        _game = value;
                        if (value) _whole = false;
                      })),
          if (_game)
            TextButton.icon(
                onPressed: _findGame,
                icon: const Icon(Icons.search),
                label: Text(_t('Chercher le jeu', 'Search the game'))),
        ]),
        const SizedBox(height: 12),
        Text(_t('Où est-il ?', 'Where is it?'), style: titles),
        Wrap(spacing: 8, children: [
          for (final (value, label) in [
            (AddTarget.library, _t('À nous', 'Ours')),
            (AddTarget.borrowed, _t('Emprunté', 'Borrowed')),
            (AddTarget.wish, _t('À acheter', 'To buy')),
          ])
            ChoiceChip(
              label: Text(label),
              selected: _target == value,
              onSelected: (_) => setState(() {
                _target = value;
                if (value == AddTarget.borrowed) {
                  _due ??= defaultDue();
                  _whole = false;
                }
                if (value == AddTarget.wish) {
                  _pile = false;
                  if (_start == _Start.now) _start = _Start.none;
                }
              }),
            ),
        ]),
        if (_target == AddTarget.borrowed) ...[
          TextField(
              controller: _person,
              textCapitalization: TextCapitalization.words,
              onChanged: (_) => setState(() => _error = null),
              decoration: InputDecoration(labelText: _t('À qui est-il ?', 'Whose is it?'))),
          Wrap(spacing: 6, children: [
            for (final name in knownPeople(ref.watch(familyDataProvider).value, library: true).take(5))
              ActionChip(
                  visualDensity: VisualDensity.compact,
                  label: Text(name),
                  onPressed: () => setState(() => _person.text = name)),
          ]),
          Row(children: [
            Flexible(
              child: TextButton.icon(
                icon: const Icon(Icons.event_outlined),
                label: Text(_due == null
                    ? _t('Date de retour (facultatif)', 'Return date (optional)')
                    : _t('Retour le ${formatDay(context, _due!)}', 'Due on ${formatDay(context, _due!)}')),
                onPressed: () async {
                  final today = DateTime.now();
                  final day = await showDatePicker(
                      context: context,
                      initialDate: _due ?? defaultDue(),
                      firstDate: DateTime(today.year - 1),
                      lastDate: DateTime(today.year + 5));
                  if (day != null && mounted) setState(() => _due = day);
                },
              ),
            ),
            if (_due != null)
              IconButton(
                  icon: const Icon(Icons.close),
                  tooltip: _t('Sans date', 'No date'),
                  onPressed: () => setState(() => _due = null)),
          ]),
        ],
        const SizedBox(height: 12),
        Text(_t('En plus, si tu veux', 'More, if you like'), style: titles),
        Wrap(spacing: 8, children: [
          _chip(_game ? _t('J\'y ai joué', 'I played it') : _t('Je l\'ai lu', 'I read it'), _start == _Start.me,
              () => start(_Start.me)),
          if (shared)
            _chip(_game ? _t('Joué ensemble', 'Played together') : _t('Lu ensemble', 'Read together'),
                _start == _Start.together, () => start(_Start.together)),
          if (shared && _target == AddTarget.library && !_whole && _start != _Start.together)
            FilterChip(
              avatar: const Icon(Icons.card_giftcard, size: 18),
              showCheckmark: false,
              label: Text(_surprise == null
                  ? _t('Cadeau surprise', 'Surprise present')
                  : _t('Surprise : ${formatMoment(context, _surprise!.at)}', 'Surprise: ${formatMoment(context, _surprise!.at)}')),
              selected: _surprise != null,
              onSelected: (selected) async {
                if (!selected) return setState(() => _surprise = null);
                final known = _item;
                final sent = known != null && await ref.read(familyLibraryProvider).isShared(known.book.id);
                if (!mounted) return;
                final chosen = await askSurprise(context, shared: sent);
                if (chosen != null && mounted) setState(() => _surprise = chosen);
              },
            ),
          if (!_game && kept && !_whole) ...[
            _chip(_t('Je le commence', 'I am starting it'), _start == _Start.now, () => start(_Start.now)),
            _chip(_t('Dans ma pile', 'In my pile'), _pile, () {
              _pile = !_pile;
              if (_pile) _start = _Start.none;
            }),
          ],
          // Several volumes on loan are scanned one by one, each with its date.
          if (!_game && _item == null && series.isNotEmpty && _target != AddTarget.borrowed)
            _chip(_t('Toute la série', 'The whole series'), _whole, () {
              _whole = !_whole;
              if (_whole) {
                _surprise = null;
                _pile = false;
                if (_start == _Start.now) _start = _Start.none;
              }
            }),
        ]),
        const SizedBox(height: 12),
        if (!_game) ...[
          ClassChips(value: _classes, onChanged: (v) => setState(() => _classes = v)),
          const SizedBox(height: 8),
        ],
        if (_target == AddTarget.library)
          Align(
            alignment: Alignment.centerLeft,
            child: ActionChip(
              avatar: const Icon(Icons.home_outlined, size: 18),
              label: Text(_home),
              onPressed: () async {
                final homes = {
                  for (final i in ref.read(familyDataProvider).value?.items ?? const <FamilyItem>[]) ?i.home,
                };
                final chosen = await askHome(context, known: [...homes, _home], current: _home);
                if (chosen != null && mounted) setState(() => _home = chosen);
              },
            ),
          ),
      ]),
    );
  }

  Widget _picture() {
    final url = _game ? _match?.thumbnailUrl ?? _match?.imageUrl : _found?.coverUrl;
    final icon = Icon(_game ? Icons.casino_outlined : Icons.menu_book_outlined);
    return SizedBox(
      width: 48,
      height: 64,
      child: url == null || !url.startsWith('http')
          ? icon
          : Image.network(url, fit: BoxFit.contain, cacheWidth: 144, errorBuilder: (_, _, _) => icon),
    );
  }
}
