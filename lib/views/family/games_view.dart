import 'dart:math' show max;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../controllers/book_form_controller.dart';
import '../../controllers/database_provider.dart';
import '../../controllers/family_library_controller.dart';
import '../../l10n/l10n_extension.dart';
import '../../models/book_search_result.dart';
import '../../services/cover_service.dart';
import '../../services/database.dart';
import '../../services/family_library.dart';
import '../../services/game_lookup_service.dart';
import '../../theme/app_theme.dart';
import '../../utils/book_groups.dart' show titleKey;
import '../../utils/game_facts.dart';
import '../../utils/text_fold.dart';
import '../../widgets/add_entity_fab.dart';
import '../../widgets/book_cover.dart';
import '../../widgets/library_app_bar.dart' show AddMenuButton, HeaderIconButton;
import '../../widgets/search_box.dart';
import '../book_detail/book_detail_view.dart';
import '../settings/sections/family_section.dart' show familyText;
import 'add_scan_view.dart' show addGameByName;
import 'bgg_widgets.dart';
import 'family_dialogs.dart';
import 'game_draw_view.dart';
import 'game_filter_bar.dart';
import 'game_picker_view.dart';
import 'game_records_view.dart';
import 'library_browser.dart' show LetterRail;
import 'parcel_view.dart';
import 'sync_status.dart';
import 'package:drift/drift.dart' show Value;

/// One line of the list: a game with its expansions, or a whole collection.
class _GameRow {
  final String name;
  final List<FamilyItem> games;

  /// Null for a collection.
  final FamilyItem? game;
  final List<FamilyItem> extensions;
  const _GameRow(this.name, this.games, {this.game, this.extensions = const []});

  String get key => titleKey(name);
  String get letter => RegExp('^[a-z]').stringMatch(key)?.toUpperCase() ?? '#';
}

/// The board games, apart from the books.
class GamesView extends ConsumerStatefulWidget {
  /// Only the games of one collection, on a page of their own.
  final String? collection;
  const GamesView({super.key, this.collection});

  @override
  ConsumerState<GamesView> createState() => _GamesViewState();
}

class _GamesViewState extends ConsumerState<GamesView> {
  static const _headerHeight = 36.0;
  final _query = TextEditingController();
  final _scroll = ScrollController();
  bool _searchVisible = false;
  GameFilter _filter = const GameFilter();
  String? _touched;

  @override
  void dispose() {
    _query.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _closeSearch() => setState(() {
        _query.clear();
        _searchVisible = false;
      });

  bool _matches(FamilyItem item, List<FamilyItem> extensions) {
    if (!item.isGame) return false;
    final words = foldText(_query.text).split(' ').where((w) => w.isNotEmpty);
    final kinds = [for (final k in GameKind.of(item.game)) familyText(context, k.fr, k.en)].join(' ');
    final text = foldText('${item.book.title} ${item.book.author} ${item.gameCollection ?? ''} $kinds');
    if (!words.every(text.contains)) return false;
    // Like in the library, these only show up in a search.
    final away = item.place == ItemPlace.wish || item.place == ItemPlace.returned || item.place == ItemPlace.gone;
    if (away && words.isEmpty) return false;
    return _filter.fits(item, extensions: extensions, now: DateTime.now());
  }

  List<_GameRow> _rows(FamilyData family) {
    final searching = foldText(_query.text).isNotEmpty;
    final games = [for (final i in family.items) if (i.isGame) i];
    final bases = {for (final g in games) if (g.extensionOf == null) foldText(g.book.title)};
    final rows = <_GameRow>[];
    final collections = <String, List<FamilyItem>>{};
    for (final g in games) {
      final extensions = family.extensionsOf(g);
      if (!_matches(g, [for (final e in extensions) if (e.isOwned) e])) continue;
      final base = g.extensionOf;
      // Under its game, unless it is searched for or its game is not here.
      if (base != null && !searching && bases.contains(foldText(base))) continue;
      final collection = g.gameCollection;
      if (widget.collection case final only?) {
        if (collection == null || foldText(collection) != foldText(only)) continue;
      } else if (collection != null && !searching) {
        collections.putIfAbsent(foldText(collection), () => []).add(g);
        continue;
      }
      rows.add(_GameRow(g.book.title, [g], game: g, extensions: extensions));
    }
    for (final group in collections.values) {
      group.sort((a, b) => naturalKey(a.book.title).compareTo(naturalKey(b.book.title)));
      rows.add(group.length == 1
          ? _GameRow(group.single.book.title, group, game: group.single, extensions: family.extensionsOf(group.single))
          : _GameRow(group.first.gameCollection!, group));
    }
    return rows..sort((a, b) => a.key.compareTo(b.key));
  }

  void _jump(String letter, Map<String, double> offsets) {
    if (letter == _touched) return;
    HapticFeedback.selectionClick();
    setState(() => _touched = letter);
    final target = offsets.entries.where((e) => e.key.compareTo(letter) >= 0).firstOrNull ?? offsets.entries.lastOrNull;
    if (target == null || !_scroll.hasClients) return;
    _scroll.jumpTo(target.value.clamp(0, _scroll.position.maxScrollExtent).toDouble());
  }

  Widget _tile(_GameRow row) {
    String t(String fr, String en) => familyText(context, fr, en);
    final item = row.game;
    final cover = row.games.where((g) => g.book.coverPath != null || g.book.coverUrl != null).firstOrNull ?? row.games.first;
    final played = row.games.where((g) => g.readByMe).length;
    final lines = item == null
        ? [t('Collection, ${row.games.length} jeux', 'Collection, ${row.games.length} games')]
        : [
            gameSummary(context, item.game),
            [
              ?placeLabel(context, item),
              if (item.extensionOf case final base?) t('Extension de $base', 'Expansion of $base'),
              if (item.forSale) t('À vendre', 'For sale'),
              if (row.extensions.isNotEmpty)
                t('${row.extensions.length} extension(s)', '${row.extensions.length} expansion(s)'),
            ].join(' · '),
          ];
    return ListTile(
      leading: BookCover(
          coverPath: cover.book.coverPath,
          coverUrl: cover.book.coverUrl,
          width: 56,
          height: 56,
          borderRadius: BorderRadius.circular(AppTheme.coverRadius)),
      title: Text(row.name, maxLines: 1, overflow: TextOverflow.ellipsis),
      subtitle: Text(lines.where((s) => s.isNotEmpty).join('\n'), maxLines: 2, overflow: TextOverflow.ellipsis),
      trailing: item == null ? const Icon(Icons.chevron_right) : (played > 0 ? const Icon(Icons.check) : null),
      onTap: () => Navigator.push(
          context,
          MaterialPageRoute<void>(
              builder: (_) => item == null ? GamesView(collection: row.name) : BookDetailView(book: item.book))),
    );
  }

  @override
  Widget build(BuildContext context) {
    String t(String fr, String en) => familyText(context, fr, en);
    final data = ref.watch(familyDataProvider);
    final only = widget.collection;
    return Scaffold(
      appBar: AppBar(
        title: Text(only ?? t('Ludothèque', 'Games')),
        actions: [
          const SyncAlert(),
          if (only == null) ...[
            HeaderIconButton(
              icon: Icons.search,
              tooltip: t('Chercher', 'Search'),
              isActive: _searchVisible,
              onPressed: () => _searchVisible ? _closeSearch() : setState(() => _searchVisible = true),
            ),
            HeaderIconButton(
              icon: Icons.emoji_events_outlined,
              tooltip: t('Palmarès', 'Hall of fame'),
              onPressed: () =>
                  Navigator.push(context, MaterialPageRoute<void>(builder: (_) => const GameRecordsView())),
            ),
            const AddMenuButton(),
          ],
          const SizedBox(width: 4),
        ],
      ),
      floatingActionButton: only == null ? const AddEntityFab() : null,
      body: data.when(
        skipLoadingOnReload: true,
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => Center(child: Text('$e')),
        data: (family) {
          final rows = _rows(family);
          final all = [for (final i in family.items) if (i.isGame) i];
          final extensions = FamilyData.count(all.where((i) => i.extensionOf != null)).paper;
          final owned = FamilyData.count(all).paper - extensions;
          final rail = rows.length >= 12;
          final scaler = MediaQuery.textScalerOf(context);
          final rowHeight = max(80.0, scaler.scale(16) * 1.35 + scaler.scale(14) * 2.7 + 20);
          // Headings and games, each with a known height, to jump to a letter.
          final entries = <(String?, _GameRow?)>[];
          final offsets = <String, double>{};
          var offset = 0.0;
          for (final row in rows) {
            if (rail && !offsets.containsKey(row.letter)) {
              offsets[row.letter] = offset;
              entries.add((row.letter, null));
              offset += _headerHeight;
            }
            entries.add((null, row));
            offset += rowHeight;
          }
          // Above the list, as in the library: the letters stay clear of it.
          final header = [
            if (only == null) ...[
              if (_searchVisible)
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                  child: DecoratedBox(
                    decoration: SearchBox.decorationOf(context),
                    child: SearchBox(
                      controller: _query,
                      hint: t('Chercher un jeu', 'Search a game'),
                      onChanged: (_) => setState(() {}),
                      actions: [
                        IconButton(
                          icon: const Icon(Icons.close, size: 20),
                          tooltip: t('Effacer', 'Clear'),
                          onPressed: () => _query.text.isEmpty ? _closeSearch() : setState(_query.clear),
                        ),
                      ],
                    ),
                  ),
                ),
              GameFilterBar(
                filter: _filter,
                onChanged: (filter) => setState(() => _filter = filter),
                onDraw: () => Navigator.push(
                    context, MaterialPageRoute<void>(builder: (_) => GameDrawView(filter: _filter))),
                count: owned + extensions == 0
                    ? null
                    : Text(
                        [
                          t('$owned jeu(x) à vous', '$owned game(s) of yours'),
                          if (extensions > 0) t('$extensions extension(s)', '$extensions expansion(s)'),
                        ].join(' · '),
                        style: Theme.of(context).textTheme.bodySmall),
              ),
              if (!_searchVisible) const ParcelBanner(),
            ],
            if (_filter.needsDetails)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Text(t('Les jeux sans cette information ne sont pas affichés.',
                    'Games without this information are not shown.')),
              ),
          ];
          final list = CustomScrollView(
            controller: _scroll,
            physics: const AlwaysScrollableScrollPhysics(),
            slivers: [
              if (rows.isEmpty)
                SliverToBoxAdapter(
                  child: Padding(
                    padding: const EdgeInsets.all(32),
                    child: Column(
                      children: [
                        Text(
                          all.isNotEmpty
                              ? t('Aucun jeu ne correspond.', 'No matching game.')
                              : t('Aucun jeu. Touche + puis scanne une boîte.', 'No games yet. Tap + and scan a box.'),
                          textAlign: TextAlign.center,
                        ),
                        if (_query.text.trim() case final name when name.isNotEmpty) ...[
                          const SizedBox(height: 16),
                          OutlinedButton.icon(
                            onPressed: () => addGameByName(Navigator.of(context, rootNavigator: true), title: name),
                            icon: const Icon(Icons.search),
                            label: Text(t('Chercher ce jeu pour l\'ajouter', 'Search this game to add it')),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
              SliverPadding(
                padding: EdgeInsets.only(right: rail ? 24 : 0),
                sliver: SliverVariedExtentList.builder(
                  itemCount: entries.length,
                  itemExtentBuilder: (index, _) =>
                      index >= entries.length ? null : (entries[index].$1 == null ? rowHeight : _headerHeight),
                  itemBuilder: (context, index) {
                    final (letter, row) = entries[index];
                    if (row != null) return _tile(row);
                    return Padding(
                      padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                      child: Text(letter!,
                          style: Theme.of(context).textTheme.titleMedium?.copyWith(
                              color: Theme.of(context).colorScheme.primary, fontWeight: FontWeight.bold)),
                    );
                  },
                ),
              ),
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(8, 0, 8, 96),
                  child: ref.watch(bggServiceProvider) == null ? null : const BggCredit(),
                ),
              ),
            ],
          );
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              ...header,
              Expanded(
                child: Stack(
                  children: [
                    PullToSync(child: list),
                    if (rail)
                      Positioned(
                        right: 0,
                        top: 4,
                        bottom: LetterRail.clearOfButton,
                        width: 28,
                        child: LetterRail(
                          present: offsets.keys.toSet(),
                          touched: _touched,
                          onLetter: (letter) => _jump(letter, offsets),
                          onEnd: () => setState(() => _touched = null),
                        ),
                      ),
                    if (_touched case final letter?)
                      IgnorePointer(
                        child: Center(
                          child: CircleAvatar(
                            radius: 36,
                            child: Text(letter, style: const TextStyle(fontSize: 34, fontWeight: FontWeight.bold)),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

/// Adds or edits a game.
class GameFormView extends ConsumerStatefulWidget {
  final BookSearchResult? prefill;
  final Book? existing;
  final GameDetails game;
  const GameFormView({super.key, this.prefill, this.existing, this.game = const GameDetails()});

  @override
  ConsumerState<GameFormView> createState() => _GameFormViewState();
}

class _GameFormViewState extends ConsumerState<GameFormView> {
  final _form = GlobalKey<FormState>();
  late final _title = TextEditingController(text: widget.existing?.title ?? widget.prefill?.title ?? '');
  late final _author =
      TextEditingController(text: widget.existing?.author ?? widget.prefill?.authors.join(', ') ?? '');
  late final _min = TextEditingController(text: widget.game.minPlayers?.toString() ?? '');
  late final _max = TextEditingController(text: widget.game.maxPlayers?.toString() ?? '');
  late final _minutes = TextEditingController(text: widget.game.minutes?.toString() ?? '');
  late final _age = TextEditingController(text: widget.game.age?.toString() ?? '');
  late final _weight = TextEditingController(text: _shown(widget.game.weight));

  /// Null until somebody ticks one, or BoardGameGeek says so.
  late Set<String>? _modes = widget.game.modes;

  /// What only comes from BoardGameGeek.
  late GameDetails _found = widget.game;
  late String? _cover = widget.existing?.coverPath;
  bool _busy = false;
  bool _saved = false;

  @override
  void initState() {
    super.initState();
    if (widget.prefill?.coverUrl case final url?) _download(url);
  }

  @override
  void dispose() {
    for (final c in [_title, _author, _min, _max, _minutes, _age, _weight]) {
      c.dispose();
    }
    final cover = _cover;
    if (!_saved && cover != null && cover != widget.existing?.coverPath) CoverService.deleteCover(cover);
    super.dispose();
  }

  static String _shown(double? weight) => weight?.toStringAsFixed(1).replaceFirst('.', ',') ?? '';

  /// Typed with a comma or a point, from 1 to 5.
  static double? _weightOf(String text) {
    final value = double.tryParse(text.trim().replaceFirst(',', '.'));
    return value == null || value < 1 || value > 5 ? null : value;
  }

  /// What the form holds now.
  GameDetails get _typed => GameDetails(
          minPlayers: int.tryParse(_min.text),
          maxPlayers: int.tryParse(_max.text),
          minutes: int.tryParse(_minutes.text),
          age: int.tryParse(_age.text),
          modes: _modes,
          weight: _weightOf(_weight.text))
      .linkedTo(_found);

  Future<void> _download(String url) async {
    final path = await CoverService.saveCoverFromUrl(url, shouldCrop: false);
    if (path == null) return;
    if (!mounted || _cover != null) {
      await CoverService.deleteCover(path);
      return;
    }
    setState(() => _cover = path);
  }

  /// Fills the empty fields from a game chosen on BoardGameGeek.
  Future<void> _find() async {
    final found = await Navigator.push<GameMatch>(
        context, MaterialPageRoute(builder: (_) => GamePickerView(title: _title.text.trim())));
    if (found == null || !mounted) return;
    final known = _typed.completedBy(found.details);
    setState(() {
      if (_title.text.trim().isEmpty) _title.text = found.name;
      if (_author.text.trim().isEmpty) _author.text = found.designers;
      _min.text = known.minPlayers?.toString() ?? '';
      _max.text = known.maxPlayers?.toString() ?? '';
      _minutes.text = known.minutes?.toString() ?? '';
      _age.text = known.age?.toString() ?? '';
      _weight.text = _shown(known.weight);
      _modes = known.modes;
      if (found.details.bggId != null) _found = found.details;
    });
    if (_cover == null && found.imageUrl != null) await _download(found.imageUrl!);
  }

  Future<void> _photo({required bool camera}) async {
    final l10n = context.l10n;
    final messenger = ScaffoldMessenger.of(context);
    final controller = ref.read(bookFormControllerProvider);
    try {
      final path = camera
          ? await controller.takePhoto(
              cropTitle: l10n.cropCoverTitle, doneTitle: l10n.done, cancelTitle: l10n.cancel)
          : await controller.pickCoverFromGallery(
              cropTitle: l10n.cropCoverTitle, doneTitle: l10n.done, cancelTitle: l10n.cancel);
      if (path != null && mounted) setState(() => _cover = path);
    } catch (e) {
      debugPrint('Game photo failed: $e');
      messenger.showSnackBar(SnackBar(content: Text(l10n.imageProcessError)));
    }
  }

  Future<void> _save() async {
    if (_busy || !_form.currentState!.validate()) return;
    setState(() => _busy = true);
    final navigator = Navigator.of(context);
    final messenger = ScaffoldMessenger.of(context);
    final failed = familyText(context, 'L\'enregistrement a échoué.', 'Saving failed.');
    final db = ref.read(databaseProvider);
    final library = ref.read(familyLibraryProvider);
    final pending = ref.read(pendingAddProvider.notifier);
    var game = _typed;
    if (game case GameDetails(minPlayers: final low?, maxPlayers: final high?) when low > high) {
      game = GameDetails(minPlayers: high, maxPlayers: low).completedBy(game);
    }
    try {
      final existing = widget.existing;
      final int id;
      if (existing == null) {
        id = await db.bookDao.insertBook(BooksCompanion.insert(
          title: _title.text.trim(),
          author: _author.text.trim(),
          status: ReadingStatus.wantToRead,
          isbn: Value(widget.prefill?.isbn),
          coverPath: Value(_cover),
          coverUrl: Value(widget.prefill?.coverUrl),
        ));
        await library.addCategory(id, FamilyLibrary.gameCategory);
      } else {
        id = existing.id;
        await (db.update(db.books)..where((b) => b.id.equals(id))).write(BooksCompanion(
            title: Value(_title.text.trim()), author: Value(_author.text.trim()), coverPath: Value(_cover)));
        await library.renameGame(existing.title, _title.text.trim());
      }
      _saved = true;
      if (!game.isEmpty || existing != null) await library.setGame(id, game);
      if (existing == null) {
        await pending.applyTo(id);
      } else if (existing.coverPath != _cover) {
        await CoverService.deleteUnreferencedCovers(db, [existing.coverPath]);
      }
      navigator.pop();
    } catch (e) {
      debugPrint('Saving a game failed: $e');
      messenger.showSnackBar(SnackBar(content: Text(failed)));
      if (mounted) setState(() => _busy = false);
    }
  }

  Widget _number(TextEditingController controller, String label) => Expanded(
        child: TextFormField(
          controller: controller,
          keyboardType: TextInputType.number,
          inputFormatters: [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(3)],
          decoration: InputDecoration(labelText: label),
        ),
      );

  @override
  Widget build(BuildContext context) {
    String t(String fr, String en) => familyText(context, fr, en);
    return Scaffold(
      appBar: AppBar(
          title: Text(widget.existing == null ? t('Ajouter un jeu', 'Add a game') : t('Modifier le jeu', 'Edit game'))),
      body: Form(
        key: _form,
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Row(
              children: [
                BookCover(coverPath: _cover, width: 96, height: 96, borderRadius: BorderRadius.circular(8)),
                const SizedBox(width: 16),
                Expanded(
                  child: Wrap(
                    spacing: 8, runSpacing: 8,
                    children: [
                      OutlinedButton.icon(
                          onPressed: () => _photo(camera: true),
                          icon: const Icon(Icons.photo_camera_outlined),
                          label: Text(t('Photo de la boîte', 'Photo of the box'))),
                      OutlinedButton.icon(
                          onPressed: () => _photo(camera: false),
                          icon: const Icon(Icons.photo_outlined),
                          label: Text(t('Galerie', 'Gallery'))),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),
            if (ref.watch(bggServiceProvider) != null)
              Padding(
                padding: const EdgeInsets.only(bottom: 16),
                child: OutlinedButton.icon(
                    onPressed: _busy ? null : _find,
                    icon: const Icon(Icons.travel_explore),
                    label: Text(t('Compléter avec BoardGameGeek', 'Complete with BoardGameGeek'))),
              ),
            TextFormField(
                controller: _title,
                textCapitalization: TextCapitalization.sentences,
                validator: (v) => (v ?? '').trim().isEmpty ? t('À remplir', 'Required') : null,
                decoration: InputDecoration(labelText: t('Nom du jeu', 'Game name'))),
            const SizedBox(height: 12),
            TextFormField(
                controller: _author,
                textCapitalization: TextCapitalization.words,
                decoration: InputDecoration(labelText: t('Auteur ou éditeur', 'Author or publisher'))),
            const SizedBox(height: 12),
            Row(children: [
              _number(_min, t('Joueurs, de', 'Players, from')),
              const SizedBox(width: 16),
              _number(_max, t('à', 'to')),
            ]),
            const SizedBox(height: 12),
            Row(children: [
              _number(_minutes, t('Durée (minutes)', 'Time (minutes)')),
              const SizedBox(width: 16),
              _number(_age, t('Âge minimum', 'Minimum age')),
            ]),
            const SizedBox(height: 12),
            TextFormField(
              controller: _weight,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              validator: (v) => (v ?? '').trim().isEmpty || _weightOf(v!) != null
                  ? null
                  : t('Un nombre de 1 à 5', 'A number from 1 to 5'),
              decoration: InputDecoration(
                  labelText: t('Difficulté, de 1 (simple) à 5 (expert)', 'Difficulty, from 1 (simple) to 5 (expert)')),
            ),
            const SizedBox(height: 12),
            Wrap(spacing: 8, children: [
              for (final mode in GameMode.values)
                FilterChip(
                    label: Text(t(mode.fr, mode.en)),
                    selected: _modes?.contains(mode.name) ?? false,
                    onSelected: (on) => setState(() => _modes = {
                          ...?_modes?.where((m) => m != mode.name),
                          if (on) mode.name,
                        })),
            ]),
            const SizedBox(height: 24),
            FilledButton(onPressed: _busy ? null : _save, child: Text(t('Enregistrer', 'Save'))),
          ],
        ),
      ),
    );
  }
}
