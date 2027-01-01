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
import '../../services/bnf_service.dart';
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
import 'game_links.dart' show askBaseGame;
import 'game_picker_view.dart';
import 'group_books_view.dart' show SeriesBooksView;
import 'loan_flow.dart' show defaultDue, lenderKey;
import 'surprise_dialog.dart';
import 'volume_picker.dart' show maxVolumes, pickNumbers;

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

/// The volumes of a series and of its cycles, as the catalogue lists them. Null when it fails.
typedef VolumeSearch = Future<Map<String, Map<int, List<BookSearchResult>>>?> Function(String series,
    {String? publisher, String? author});

/// How the page was left. [several] when more than one book was added, with the
/// name of their series, or null for a box of different books.
typedef AddOutcome = ({
  bool next,
  int? id,
  ({String? series, int count, Map<int, BookSearchResult>? records, BookSearchResult? scanned})? several,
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
  if (outcome.several case (:final series, :final count, :final records, :final scanned)) {
    ScaffoldMessenger.of(navigator.context).showSnackBar(SnackBar(
        content: Text(count == 0
            ? familyText(navigator.context, 'Vous les aviez déjà tous.', 'You already had them all.')
            : familyText(navigator.context, '$count livre(s) ajouté(s)', '$count book(s) added'))));
    if (series == null) return;
    await completeSeries(navigator, series, records: records, scanned: scanned);
    if (!navigator.mounted) return;
    await navigator.push(MaterialPageRoute<void>(builder: (_) => SeriesBooksView(name: series)));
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
    final box = FamilyLibrary.inBox(data.items, code);
    if (box.any((i) => i.isOwned)) {
      final again = await showDialog<bool>(context: navigator.context, builder: (_) => _BoxDialog(box));
      if (again != true || !navigator.mounted) return;
      continue;
    }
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

/// A box set that was added before. True to scan another code.
class _BoxDialog extends StatelessWidget {
  final List<FamilyItem> books;
  const _BoxDialog(this.books);

  @override
  Widget build(BuildContext context) => AlertDialog(
        icon: Icon(Icons.check_circle, size: 56, color: Theme.of(context).colorScheme.primary),
        title: Text(familyText(context, 'Oui, vous avez ce coffret', 'Yes, you have this box set'), textAlign: TextAlign.center),
        content: SingleChildScrollView(child: Text(boxContents(context, books))),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: Text(familyText(context, 'Fermer', 'Close'))),
          FilledButton(
              onPressed: () => Navigator.pop(context, true), child: Text(familyText(context, 'Scanner un autre', 'Scan another'))),
        ],
      );
}

/// One line per book, saying where it is when it is not simply here.
String boxContents(BuildContext context, List<FamilyItem> books) => [
      for (final i in books) [i.book.title, ?placeLabel(context, i)].join(' · '),
    ].join('\n');

/// One of the different books of a box set. [item] when it was known before.
typedef _BoxBook = ({String title, String author, String? isbn, BookSearchResult? found, FamilyItem? item});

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

  /// Asks which volumes exist. Replaceable in tests.
  final VolumeSearch? volumes;
  const AddItemView(
      {super.key, this.code, this.match, this.defaults = const AddDefaults(), this.lookup, this.volumes});

  @override
  ConsumerState<AddItemView> createState() => _AddItemViewState();
}

enum _Start { none, me, together, now }

class _AddItemViewState extends ConsumerState<AddItemView> {
  final _title = TextEditingController();
  final _author = TextEditingController();
  final _series = TextEditingController();

  /// Which volume was scanned, when several are added.
  final _number = TextEditingController();
  final _from = TextEditingController();
  final _to = TextEditingController();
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

  /// The game that this one completes.
  String? _base;
  BookClass _classes = const BookClass();
  _Start _start = _Start.none;
  bool _pile = false;

  /// Ticked one by one, instead of from one to another.
  Set<int>? _picked;

  /// What the catalogue said of the series [_searchedSeries].
  Map<int, BookSearchResult>? _records;
  String? _searchedSeries;

  /// The scanned volume is already here: only others are added.
  FamilyItem? _present;

  /// Another copy of something we have was asked for.
  bool _copy = false;

  /// One barcode for several books.
  bool _box = false;
  final _boxed = <_BoxBook>[];

  /// The books of this box, when it was added before.
  List<FamilyItem>? _knownBox;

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
    for (final c in [_title, _author, _series, _number, _from, _to, _person]) {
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

  static bool _isHere(FamilyItem i) => i.isHere;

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
    final box = FamilyLibrary.inBox((await library.load()).items, code);
    if (!mounted) return;
    if (box.any(_isHere)) {
      setState(() {
        _searching = false;
        _knownBox = box;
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
        _setNumber(found.seriesNumber);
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

  void _setNumber(int? number) => _number.text = _from.text = number?.toString() ?? '';

  /// The volumes to add with the scanned one, or null when there is only that.
  Set<int>? get _several {
    if (_game || _series.text.trim().isEmpty) return null;
    if (_picked case final picked?) return picked;
    final from = int.tryParse(_from.text), to = int.tryParse(_to.text);
    if (from == null || (to == null && !_box && _present == null)) return null;
    final last = to ?? from;
    if (from < 1 || last < from || last - from >= maxVolumes) return const {};
    if (last == from && !_box && _present == null) return null;
    return {for (var n = from; n <= last; n++) n};
  }

  /// Number of the scanned book. Alone, it is the one typed in the form.
  int? get _volume => int.tryParse(_several == null ? _from.text : _number.text);

  int get _count {
    final several = _several ?? const <int>{};
    if (_box) return several.length + _boxed.length;
    if (_present != null) return several.where((n) => n != _volume).length;
    return {...several, ?_volume}.length;
  }

  ReadChoice get _reading => switch (_start) {
        _Start.me => ReadChoice.me,
        _Start.together => ReadChoice.together,
        _ => ReadChoice.none,
      };

  /// What makes no sense for more than one book.
  void _onlyForOne() {
    _surprise = null;
    _pile = false;
    if (_start == _Start.now) _start = _Start.none;
  }

  /// The last volume known, or null when nothing answers.
  int? get _lastKnown => _records?.keys.fold<int>(0, (a, b) => b > a ? b : a);

  /// Reads the volumes of the series, once. False when the question about the
  /// cycle was left without an answer.
  Future<bool> _searchVolumes() async {
    var series = _series.text.trim();
    if (_searchedSeries != series) {
      final author = _author.text.trim();
      final found = await (widget.volumes?.call(series, publisher: _found?.publisher, author: author) ??
          findCycles(Navigator.of(context), series, publisher: _found?.publisher, author: author));
      if (!mounted) return false;
      // Nothing is noted, to ask again when the network is back.
      if (found == null) {
        _records = null;
        _searchedSeries = null;
        return true;
      }
      var volumes = found.values.firstOrNull;
      if (found.length > 1) {
        // The scanned book tells its own cycle.
        final own = !_box && foldText(_found?.series ?? '') == foldText(series);
        var name = own ? found.keys.where((k) => foldText(k) == foldText(series)).firstOrNull : null;
        name ??= await showDialog<String>(context: context, builder: (_) => _CycleDialog(found));
        if (name == null || !mounted) return false;
        volumes = found[name];
        if (foldText(name) != foldText(series)) _series.text = series = name;
      }
      _searchedSeries = series;
      _records = volumes == null || volumes.isEmpty
          ? null
          : BnfService.pickEditions(volumes, like: _box ? null : _found?.copyWith(seriesNumber: int.tryParse(_number.text)));
    }
    return true;
  }

  Future<void> _wholeSeries() async {
    if (!await _searchVolumes() || !mounted) return;
    final last = _lastKnown;
    setState(() {
      _picked = null;
      if (last == null) {
        _error = _t('Dernier tome introuvable. Indique-le toi-même.', 'Last volume not found. Type it yourself.');
        return;
      }
      _error = null;
      _onlyForOne();
      _from.text = '1';
      _to.text = '$last';
    });
  }

  Future<void> _pick() async {
    // Typed for this book alone, so it is the number of this book.
    if (_several == null && !_box && _from.text.isNotEmpty) _number.text = _from.text;
    if (!await _searchVolumes() || !mounted) return;
    final name = _series.text.trim();
    final last = _lastKnown ?? 0;
    final info = (await ref.read(familyLibraryProvider).load())
        .series
        .where((s) => foldText(s.name) == foldText(name))
        .firstOrNull;
    if (!mounted) return;
    final ticked = {...?_several, if (!_box) ?_volume};
    final chosen = await pickNumbers(context,
        name: name,
        series: info,
        last: [last, info?.total ?? 0, ...?info?.volumes.keys, ...ticked, if (last == 0) 10].reduce((a, b) => a > b ? a : b),
        ticked: ticked);
    if (chosen == null || !mounted) return;
    setState(() {
      _error = null;
      _picked = chosen;
      _onlyForOne();
    });
  }

  Future<void> _scanBoxed() async {
    final navigator = Navigator.of(context);
    final code = await _scan(navigator);
    if (code == null || !mounted) return;
    if (code == widget.code || _boxed.any((b) => b.isbn == code)) {
      setState(() => _error = _t('Ce code est déjà noté.', 'This code is already there.'));
      return;
    }
    final library = ref.read(familyLibraryProvider);
    var item = await library.findByCode(code, home: _home);
    if (!mounted) return;
    BookSearchResult? found;
    if (item == null) {
      found = (await runWaiting(navigator,
              (context) => familyText(context, 'Recherche du livre…', 'Looking for the book…'), () => (widget.lookup ?? _ask)(code)))
          ?.book;
      if (found != null) item = sameVolume(await library.load(), found);
      if (!mounted) return;
    }
    if (item == null && found == null) return _typeBoxed(code: code);
    setState(() {
      _error = null;
      _boxed.add((
        title: item?.book.title ?? found!.title,
        author: item?.book.author ?? found!.authors.where((a) => a != 'Unknown Author').join(', '),
        isbn: code,
        found: found,
        item: item
      ));
    });
  }

  Future<void> _typeBoxed({String? code}) async {
    final typed = await showDialog<(String, String)>(
        context: context, builder: (_) => _BoxBookDialog(author: _author.text.trim(), unknown: code != null));
    if (typed == null || !mounted) return;
    setState(() {
      _error = null;
      _boxed.add((title: typed.$1, author: typed.$2, isbn: code, found: null, item: null));
    });
  }

  /// Works on a record that is already there.
  void _use(FamilyItem item) {
    _item = item;
    _game = item.isGame;
    _title.text = item.book.title;
    _author.text = item.book.author;
    _series.text = item.book.collectionName ?? '';
    _setNumber(item.book.collectionNumber);
    _classes = item.classes.completedBy(_classes);
    if (item.readByMe) _start = _Start.me;
    _base = item.extensionOf;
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
    if (title.isEmpty && !_box) {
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
    if (!_game && _series.text.trim().isNotEmpty && _picked == null && _to.text.isNotEmpty && (_several?.isEmpty ?? _from.text.isEmpty)) {
      setState(() => _error = _t('Indique le premier puis le dernier tome ($maxVolumes au maximum).',
          'Type the first, then the last volume ($maxVolumes at most).'));
      return;
    }
    if (_several != null && !_box && _volume == null) {
      setState(() => _error = _t('Indique quel tome tu as scanné.', 'Say which volume you scanned.'));
      return;
    }
    if ((_box || _present != null) && _count == 0) {
      setState(() => _error = _box
          ? _t('Indique les livres du coffret.', 'Say which books are in the box set.')
          : _t('Indique les tomes à ajouter.', 'Say which volumes to add.'));
      return;
    }
    if (_count > maxVolumes) {
      setState(() => _error = _t('$maxVolumes tomes au maximum.', '$maxVolumes volumes at most.'));
      return;
    }
    // Before anything is written: two cycles may have these numbers.
    if (_several != null && (!await _searchVolumes() || !mounted || _saving)) return;
    // The series was perhaps typed: that volume may be on the wish list, or here.
    if (!_game && !_box && !_copy && _item == null && _present == null && _volume != null && _series.text.trim().isNotEmpty) {
      final same = sameVolume(await ref.read(familyLibraryProvider).load(),
          BookSearchResult(title: title, authors: const [], source: '', series: _series.text.trim(), seriesNumber: _volume));
      if (!mounted || _saving) return;
      if (same != null) {
        _otherCode = true;
        if (!_isHere(same)) {
          _item = same;
        } else if (_several != null) {
          _present = same;
        } else {
          setState(() => _known = same);
          return;
        }
        if (_count == 0) {
          setState(() => _error = _t('Indique les tomes à ajouter.', 'Say which volumes to add.'));
          return;
        }
      }
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    final container = ProviderScope.containerOf(context, listen: false);
    try {
      final many = _several != null || _box;
      final db = container.read(databaseProvider);
      if (many) {
        _onlyForOne();
        final outcome = await db.transaction(() => _storeSeveral(container, title));
        HapticFeedback.mediumImpact();
        if (_target == AddTarget.borrowed) await _rememberLoan(container);
        // Nobody waits for them.
        if (_covers.isNotEmpty) unawaited(_fetchCovers(recordService(container), [..._covers]));
        if (mounted) navigator.pop<AddOutcome>(outcome);
        return;
      }
      final id = await db.transaction(() => _store(container, title));
      if (_target == AddTarget.borrowed) await _rememberLoan(container);
      // The cover comes later: nobody waits for it.
      unawaited(_complete(container, id));
      HapticFeedback.mediumImpact();
      if (mounted) navigator.pop<AddOutcome>((next: next, id: id, several: null, keep: _keep));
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

  Future<void> _rememberLoan(ProviderContainer container) async {
    await container.read(sharedPrefsProvider).setString(lenderKey, _person.text.trim());
    if (_due != null && container.read(remindersProvider)) unawaited(ReminderService.askPermission());
  }

  /// The scanned book like any other, then the volumes or books around it.
  Future<AddOutcome> _storeSeveral(ProviderContainer container, String title) async {
    final db = container.read(databaseProvider);
    final library = container.read(familyLibraryProvider);
    final arrival = Arrival(
        switch (_target) {
          AddTarget.library => ItemPlace.owned,
          AddTarget.borrowed => ItemPlace.borrowed,
          AddTarget.wish => ItemPlace.wish,
        },
        person: _person.text.trim(),
        due: _due,
        home: _home,
        member: container.read(familySyncProvider).config?.name,
        read: _reading == ReadChoice.me,
        together: _reading == ReadChoice.together);
    final volumes = _several ?? const <int>{};
    final number = _box ? null : _volume;
    final typed = _series.text.trim();
    final name = volumes.isEmpty ? null : await library.seriesName(typed);
    var count = 0;
    if (!_box) {
      if (_present case final present?) {
        // Its series was perhaps not known.
        if (foldText(present.book.collectionName ?? '') != foldText(typed) || present.book.collectionNumber != number) {
          await library.setSeriesOf(typed, {present.book.id: number});
        }
      } else {
        await _store(container, title);
        count++;
      }
    }
    final ids = <int>[];
    if (name != null) {
      final added = await library.receiveVolumes(name, volumes.difference({?number}),
          author: _author.text.trim(), arrival: arrival);
      ids.addAll(added.all);
      count += added.changed;
      await library.spreadClasses(series: name, classes: _classes);
    }
    for (final book in _box ? _boxed : const <_BoxBook>[]) {
      final int id;
      if (book.item case final item?) {
        id = item.book.id;
      } else {
        final base = book.found?.toCompanion() ??
            BooksCompanion.insert(title: book.title, author: book.author, status: ReadingStatus.wantToRead);
        id = await db.bookDao.insertBook(
            base.copyWith(title: Value(book.title), author: Value(book.author), isbn: Value(book.found?.isbn ?? book.isbn)));
        if (book.found case final found? when (found.series ?? '').isNotEmpty) {
          await library.setSeriesOf(found.series, {id: found.seriesNumber});
        }
        await library.setClasses(id, book.found == null ? _classes : _classes.completedBy(BookClass.guess(book.found!)));
      }
      if (await library.receive(id, book.item, arrival)) count++;
      ids.add(id);
      if (book.found case final found? when book.item == null) _covers.add((id, found));
    }
    if (_box && widget.code != null) {
      for (final id in ids) {
        await library.setBox(id, widget.code!);
      }
    }
    return (
      next: false,
      id: null,
      several: (
        series: name,
        count: count,
        records: _searchedSeries == typed ? _records : null,
        scanned: number == null ? null : _found?.copyWith(series: name, seriesNumber: number)
      ),
      keep: _keep
    );
  }

  /// Covers still to be fetched, of the books of a box set.
  final _covers = <(int, BookSearchResult)>[];

  static Future<void> _fetchCovers(RecordRefreshService service, List<(int, BookSearchResult)> books) async {
    for (final (id, found) in books) {
      if (found.coverUrl == null) continue;
      try {
        await service.apply(id, found, {RecordField.cover});
      } catch (e) {
        debugPrint('Fetching a cover failed: $e');
      }
    }
  }

  Future<int> _store(ProviderContainer container, String title) async {
    final db = container.read(databaseProvider);
    final library = container.read(familyLibraryProvider);
    final item = _item;
    final author = _author.text.trim();
    final series = _series.text.trim();
    final number = _volume;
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
      if (_base != item?.extensionOf) await library.setExtensionOf(id, _base);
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
        title: Text(_known != null || _knownBox != null
            ? _t('Déjà enregistré', 'Already there')
            : _game
                ? _t('Nouveau jeu', 'New game')
                : _box
                ? _t('Nouveau coffret', 'New box set')
                : _present != null
                ? _t('D\'autres tomes', 'Other volumes')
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
          : _knownBox != null
              ? _boxThere(_knownBox!)
              : _known != null
              ? _alreadyThere(_known!)
              : _form(),
      bottomNavigationBar: _searching || _known != null || _knownBox != null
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
                          : Text(_several != null || _box || _present != null
                              ? _t('Enregistrer $_count livre(s)', 'Save $_count book(s)')
                              : _t('Enregistrer', 'Save')),
                    ),
                    if (_several == null && !_box && _present == null)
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

  Widget _boxThere(List<FamilyItem> books) => ListView(padding: const EdgeInsets.all(16), children: [
        Text(_t('Vous avez déjà ce coffret', 'You already have this box set'), style: Theme.of(context).textTheme.titleLarge),
        const SizedBox(height: 8),
        Text(boxContents(context, books)),
        const SizedBox(height: 16),
        FilledButton.icon(
            onPressed: () => Navigator.pop<AddOutcome>(
                context,
                (
                  next: true,
                  id: null,
                  several: null,
                  keep: AddDefaults(
                      target: _target,
                      person: widget.defaults.person,
                      due: _due,
                      home: widget.defaults.home,
                      added: widget.defaults.added)
                )),
            icon: const Icon(Icons.qr_code_scanner),
            label: Text(_t('Scanner le suivant', 'Scan the next'))),
      ]);

  Widget _alreadyThere(FamilyItem known) {
    // Changes made with the buttons show at once.
    final item =
        ref.watch(familyDataProvider).value?.items.where((i) => i.book.id == known.book.id).firstOrNull ?? known;
    final library = ref.read(familyLibraryProvider);
    final keep = AddDefaults(
        target: _target, person: widget.defaults.person, due: _due, home: widget.defaults.home, added: widget.defaults.added);
    void leave({required bool next}) => Navigator.pop<AddOutcome>(
        context, (next: next, id: next ? null : item.book.id, several: null, keep: keep));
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
        if (!item.isGame)
          OutlinedButton(
              onPressed: () => setState(() {
                    // The series typed before is kept.
                    final (series, number) = (_series.text, _from.text);
                    _use(item);
                    if (_series.text.isEmpty) {
                      _series.text = series;
                      _number.text = number;
                    }
                    _from.clear();
                    _item = null;
                    _known = null;
                    _present = item;
                    _editing = false;
                    _start = _Start.none;
                    _onlyForOne();
                  }),
              child: Text(_t('Ajouter d\'autres tomes', 'Add other volumes'))),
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
                  _copy = true;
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
    final number = _several == null && _present == null && !_box ? _from.text.trim() : '';
    final alone = _several == null && !_box && _present == null;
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
        if (_editing && !_box) ...[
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
          const SizedBox(height: 8),
        ] else
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: _picture(),
            title: Text(_title.text.isEmpty ? _t('Coffret', 'Box set') : _title.text, style: Theme.of(context).textTheme.titleMedium),
            subtitle: Text([
              if (_author.text.trim().isNotEmpty) _author.text.trim(),
              if (series.isNotEmpty && !_game) number.isEmpty ? series : _t('$series, tome $number', '$series, volume $number'),
            ].join('\n')),
            trailing: _box || _present != null
                ? null
                : IconButton(
                    icon: const Icon(Icons.edit_outlined),
                    tooltip: _t('Corriger', 'Correct'),
                    onPressed: () => setState(() => _editing = true)),
          ),
        Wrap(spacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
          // A box set is easily taken for one of its volumes.
          if ((_item == null || _otherCode) && _present == null && widget.code != null)
            for (final (game, box, icon, label) in [
              (false, false, Icons.menu_book_outlined, _t('Livre', 'Book')),
              (true, false, Icons.casino_outlined, _t('Jeu', 'Game')),
              (false, true, Icons.inventory_2_outlined, _t('Coffret', 'Box set')),
            ])
              if (_item == null || !game)
                ChoiceChip(
                  avatar: Icon(icon, size: 18),
                  showCheckmark: false,
                  label: Text(label),
                  selected: _game == game && _box == box,
                  onSelected: (_) => setState(() {
                        if (box && !_box) {
                          // The number of a box is not the one of a volume.
                          _item = null;
                          _setNumber(null);
                          _picked = null;
                          _onlyForOne();
                        } else if (!box && _box) {
                          _setNumber(_found?.seriesNumber);
                          _to.clear();
                          _picked = null;
                        }
                        _game = game;
                        _box = box;
                        _error = null;
                      })),
          if (_game)
            TextButton.icon(
                onPressed: _findGame,
                icon: const Icon(Icons.search),
                label: Text(_t('Chercher le jeu', 'Search the game'))),
          if (_game)
            FilterChip(
                avatar: const Icon(Icons.extension_outlined, size: 18),
                showCheckmark: false,
                label: Text(_base == null ? _t('Extension', 'Expansion') : _t('Extension de $_base', 'Expansion of $_base')),
                selected: _base != null,
                onSelected: (_) async {
                  final chosen = await askBaseGame(context, ref.read(familyLibraryProvider),
                      title: _title.text, current: _base, except: _item?.book.id);
                  if (chosen != null && mounted) setState(() => _base = chosen.base);
                }),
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
        if (!_game) ..._volumes(series, titles),
        const SizedBox(height: 12),
        Text(_t('En plus, si tu veux', 'More, if you like'), style: titles),
        Wrap(spacing: 8, children: [
          _chip(_game ? _t('J\'y ai joué', 'I played it') : alone ? _t('Je l\'ai lu', 'I read it') : _t('Je les ai lus', 'I read them'), _start == _Start.me,
              () => start(_Start.me)),
          if (shared)
            _chip(_game ? _t('Joué ensemble', 'Played together') : alone ? _t('Lu ensemble', 'Read together') : _t('Lus ensemble', 'Read together'),
                _start == _Start.together, () => start(_Start.together)),
          if (shared && _target == AddTarget.library && alone && _start != _Start.together)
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
          if (!_game && kept && alone) ...[
            _chip(_t('Je le commence', 'I am starting it'), _start == _Start.now, () => start(_Start.now)),
            _chip(_t('Dans ma pile', 'In my pile'), _pile, () {
              _pile = !_pile;
              if (_pile) _start = _Start.none;
            }),
          ],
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

  /// The series, and which of its volumes to add. Always in sight: catalogues
  /// often know a volume and not its series.
  List<Widget> _volumes(String series, TextStyle? titles) {
    final digits = [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(4)];
    Widget number(TextEditingController controller, String label) => TextField(
        controller: controller,
        keyboardType: TextInputType.number,
        inputFormatters: digits,
        onChanged: (_) => setState(() {
              _error = null;
              if (_several != null) _onlyForOne();
            }),
        decoration: InputDecoration(labelText: label));
    final typed = foldText(series);
    final authors = {for (final a in _author.text.split(',')) if (a.trim().isNotEmpty) foldText(a)};
    final known = ref.watch(familyDataProvider).value?.series ?? const <SeriesInfo>[];
    final offered = [
      for (final s in known)
        if (typed.isEmpty
            ? s.author.split(',').any((a) => authors.contains(foldText(a)))
            : foldText(s.name) != typed && foldText(s.name).contains(typed))
          s.name,
    ].take(4);
    return [
      const SizedBox(height: 12),
      Text(_box ? _t('Dans le coffret', 'In the box set') : _t('Série et tomes', 'Series and volumes'), style: titles),
      TextField(
          controller: _series,
          textCapitalization: TextCapitalization.sentences,
          onChanged: (_) => setState(() {
                _error = null;
                _picked = null;
              }),
          decoration: InputDecoration(labelText: _t('Série (facultatif)', 'Series (optional)'))),
      if (offered.isNotEmpty)
        Wrap(spacing: 6, children: [
          for (final name in offered)
            ActionChip(
                visualDensity: VisualDensity.compact,
                label: Text(name),
                onPressed: () => setState(() {
                      _series.text = name;
                      _picked = null;
                    })),
        ]),
      const SizedBox(height: 8),
      if (_picked case final picked?)
        Align(
          alignment: Alignment.centerLeft,
          child: InputChip(
              label: Text(_t('Tomes ${numberRanges(picked)}', 'Volumes ${numberRanges(picked, to: ' to ')}')),
              onPressed: _pick,
              onDeleted: () => setState(() => _picked = null)),
        )
      else
        Row(children: [
          Expanded(child: number(_from, _t('Du tome', 'From volume'))),
          const SizedBox(width: 12),
          Expanded(child: number(_to, _t('au tome', 'to volume'))),
        ]),
      if (_several != null && !_box) ...[
        const SizedBox(height: 8),
        number(_number, _t('Tome que tu as scanné', 'Volume you scanned')),
      ],
      if (series.isEmpty && (_from.text.isNotEmpty || _to.text.isNotEmpty))
        Text(_t('Indique aussi la série.', 'Type the series too.'))
      else if (series.isNotEmpty && _several == null && !_box && _present == null)
        Text(_t('Sans « au tome », seul ce livre est ajouté.', 'Without a last volume, only this book is added.'),
            style: Theme.of(context).textTheme.bodySmall),
      if (series.isNotEmpty)
        Wrap(spacing: 8, children: [
          TextButton(onPressed: _wholeSeries, child: Text(_t('Toute la série', 'The whole series'))),
          TextButton(onPressed: _pick, child: Text(_t('Choisir un par un', 'Choose one by one'))),
        ]),
      if (_box) ...[
        const SizedBox(height: 8),
        Text(_t('Ou des livres différents :', 'Or different books:')),
        for (final (i, book) in _boxed.indexed)
          ListTile(
            contentPadding: EdgeInsets.zero,
            title: Text(book.title),
            subtitle: switch ([
              if (book.author.isNotEmpty) book.author,
              if (book.item != null) placeLabel(context, book.item!) ?? _t('Vous l\'avez déjà', 'You already have it'),
            ].join('\n')) {
              '' => null,
              final text => Text(text),
            },
            trailing: IconButton(
                icon: const Icon(Icons.close),
                tooltip: _t('Retirer', 'Remove'),
                onPressed: () => setState(() => _boxed.removeAt(i))),
          ),
        Wrap(spacing: 8, children: [
          TextButton.icon(
              onPressed: _scanBoxed,
              icon: const Icon(Icons.qr_code_scanner),
              label: Text(_t('Scanner un livre', 'Scan a book'))),
          TextButton.icon(
              onPressed: _typeBoxed, icon: const Icon(Icons.edit_outlined), label: Text(_t('Taper un titre', 'Type a title'))),
        ]),
      ],
    ];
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

/// Which cycle of a series, told by the titles of its volumes.
class _CycleDialog extends StatelessWidget {
  final Map<String, Map<int, List<BookSearchResult>>> cycles;
  const _CycleDialog(this.cycles);

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: Text(familyText(context, 'Quel cycle ?', 'Which cycle?')),
        contentPadding: const EdgeInsets.symmetric(vertical: 16),
        content: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            for (final MapEntry(key: name, value: volumes) in cycles.entries)
              ListTile(
                title: Text(name),
                subtitle: Text([
                  for (final n in (volumes.keys.toList()..sort()).take(6)) '$n. ${volumes[n]!.first.title}',
                  if (volumes.length > 6) '…',
                ].join('\n')),
                onTap: () => Navigator.pop(context, name),
              ),
          ]),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: Text(familyText(context, 'Annuler', 'Cancel'))),
        ],
      );
}

/// Title and author of a book without a usable barcode.
class _BoxBookDialog extends StatefulWidget {
  final String author;

  /// Its barcode was scanned, but no catalogue knows it.
  final bool unknown;
  const _BoxBookDialog({required this.author, required this.unknown});

  @override
  State<_BoxBookDialog> createState() => _BoxBookDialogState();
}

class _BoxBookDialogState extends State<_BoxBookDialog> {
  final _title = TextEditingController();
  late final _author = TextEditingController(text: widget.author);

  @override
  void dispose() {
    _title.dispose();
    _author.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: Text(familyText(context, 'Livre du coffret', 'Book of the box set')),
        content: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            if (widget.unknown)
              Text(familyText(context, 'Livre introuvable. Écris son titre, le code est gardé.',
                  'Book not found. Type its title, the code is kept.')),
            TextField(
                controller: _title,
                autofocus: true,
                textCapitalization: TextCapitalization.sentences,
                onChanged: (_) => setState(() {}),
                decoration: InputDecoration(labelText: familyText(context, 'Titre', 'Title'))),
            TextField(
                controller: _author,
                textCapitalization: TextCapitalization.words,
                decoration: InputDecoration(labelText: familyText(context, 'Auteur', 'Author'))),
          ]),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: Text(familyText(context, 'Annuler', 'Cancel'))),
          FilledButton(
              onPressed: _title.text.trim().isEmpty
                  ? null
                  : () => Navigator.pop(context, (_title.text.trim(), _author.text.trim())),
              child: Text(familyText(context, 'Ajouter', 'Add'))),
        ],
      );
}
