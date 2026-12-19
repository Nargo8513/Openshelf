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
import '../../utils/text_fold.dart';
import '../../widgets/add_entity_fab.dart';
import '../../widgets/book_cover.dart';
import '../../widgets/read_only_field.dart';
import '../book_detail/book_detail_view.dart';
import '../book_detail/widgets/family_card.dart';
import '../book_form/widgets/form_components.dart' show RatingSelector;
import '../settings/sections/family_section.dart' show familyText;
import 'bgg_widgets.dart';
import 'family_dialogs.dart';
import 'game_draw_view.dart';
import 'game_picker_view.dart';
import 'package:drift/drift.dart' show Value;

/// "2-4 joueurs · 45 min · 10+", from what is known.
String gameSummary(BuildContext context, GameDetails game) {
  final low = game.minPlayers ?? game.maxPlayers;
  final high = game.maxPlayers ?? game.minPlayers;
  return [
    if (low != null)
      low == high
          ? familyText(context, '$low joueur(s)', '$low player(s)')
          : familyText(context, '$low-$high joueurs', '$low-$high players'),
    if (game.minutes case final minutes?) '$minutes min',
    if (game.age case final age?) familyText(context, 'dès $age ans', 'ages $age+'),
  ].join(' · ');
}

/// The board games, apart from the books.
class GamesView extends ConsumerStatefulWidget {
  const GamesView({super.key});

  @override
  ConsumerState<GamesView> createState() => _GamesViewState();
}

class _GamesViewState extends ConsumerState<GamesView> {
  final _query = TextEditingController();
  int? _players;
  int? _minutes;

  @override
  void dispose() {
    _query.dispose();
    super.dispose();
  }

  bool _matches(FamilyItem item) {
    if (!item.isGame) return false;
    final words = foldText(_query.text).split(' ').where((w) => w.isNotEmpty);
    final text = foldText('${item.book.title} ${item.book.author}');
    if (!words.every(text.contains)) return false;
    // Like in the library, these only show up in a search.
    final away = item.place == ItemPlace.wish || item.place == ItemPlace.returned || item.place == ItemPlace.gone;
    if (away && words.isEmpty) return false;
    if (_players case final players? when !item.game.playableBy(players)) return false;
    if (_minutes case final limit?) {
      final minutes = item.game.minutes;
      if (minutes == null || minutes > limit) return false;
    }
    return true;
  }

  @override
  Widget build(BuildContext context) {
    String t(String fr, String en) => familyText(context, fr, en);
    final data = ref.watch(familyDataProvider);
    return Scaffold(
      appBar: AppBar(
        title: Text(t('Ludothèque', 'Games')),
        actions: [
          TextButton.icon(
            onPressed: () => Navigator.push(context,
                MaterialPageRoute<void>(builder: (_) => GameDrawView(players: _players, minutes: _minutes))),
            icon: const Icon(Icons.casino_outlined),
            label: Text(t('On joue à quoi ?', 'What do we play?')),
          ),
          const SizedBox(width: 8),
        ],
      ),
      floatingActionButton: const AddEntityFab(),
      body: data.when(
        skipLoadingOnReload: true,
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => Center(child: Text('$e')),
        data: (family) {
          final games = family.items.where(_matches).toList()
            ..sort((a, b) => foldText(a.book.title).compareTo(foldText(b.book.title)));
          final filtering = _players != null || _minutes != null;
          return ListView(
            padding: const EdgeInsets.only(bottom: 96),
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
                child: TextField(
                  controller: _query,
                  onChanged: (_) => setState(() {}),
                  decoration: InputDecoration(
                      prefixIcon: const Icon(Icons.search), hintText: t('Chercher un jeu', 'Search a game')),
                ),
              ),
              ChipRow<int>(
                label: t('Joueurs', 'Players'),
                values: const [1, 2, 3, 4, 5, 6, 8],
                text: (v) => '$v',
                selected: _players,
                onSelected: (v) => setState(() => _players = v),
              ),
              ChipRow<int>(
                label: t('Durée', 'Time'),
                values: const [15, 30, 60, 90, 120],
                text: (v) => '≤ $v min',
                selected: _minutes,
                onSelected: (v) => setState(() => _minutes = v),
              ),
              if (filtering)
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: Text(t('Les jeux sans cette information ne sont pas affichés.',
                      'Games without this information are not shown.')),
                ),
              if (games.isEmpty)
                Padding(
                  padding: const EdgeInsets.all(32),
                  child: Text(
                    family.items.any((i) => i.isGame)
                        ? t('Aucun jeu ne correspond.', 'No matching game.')
                        : t('Aucun jeu. Touche + puis scanne une boîte.', 'No games yet. Tap + and scan a box.'),
                    textAlign: TextAlign.center,
                  ),
                ),
              for (final item in games)
                ListTile(
                  leading: BookCover(
                      coverPath: item.book.coverPath,
                      coverUrl: item.book.coverUrl,
                      width: 56,
                      height: 56,
                      borderRadius: BorderRadius.circular(6)),
                  title: Text(item.book.title),
                  subtitle: Text([
                    gameSummary(context, item.game),
                    ?placeLabel(context, item),
                    if (item.forSale) familyText(context, 'À vendre', 'For sale'),
                  ].where((s) => s.isNotEmpty).join('\n')),
                  trailing: item.readByMe ? const Icon(Icons.check) : null,
                  onTap: () =>
                      Navigator.push(context, MaterialPageRoute<void>(builder: (_) => BookDetailView(book: item.book))),
                ),
              if (ref.watch(bggServiceProvider) != null)
                const Padding(padding: EdgeInsets.symmetric(horizontal: 8), child: BggCredit()),
            ],
          );
        },
      ),
    );
  }
}

/// One choice among a few values, or none.
class ChipRow<T> extends StatelessWidget {
  final String label;
  final List<T> values;
  final String Function(T) text;
  final T? selected;
  final ValueChanged<T?> onSelected;
  const ChipRow(
      {super.key,
      required this.label, required this.values, required this.text, required this.selected, required this.onSelected});

  @override
  Widget build(BuildContext context) => SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: Row(
          children: [
            SizedBox(width: 68, child: Text(label)),
            for (final value in values)
              Padding(
                padding: const EdgeInsets.only(right: 6),
                child: ChoiceChip(
                  label: Text(text(value)),
                  selected: selected == value,
                  onSelected: (on) => onSelected(on ? value : null),
                ),
              ),
          ],
        ),
      );
}

/// Details of a game: no pages, translator or reading progress.
class GameTab extends ConsumerWidget {
  final Book book;
  const GameTab({super.key, required this.book});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final items = ref.watch(familyDataProvider).value?.items ?? const <FamilyItem>[];
    final game = items.where((i) => i.book.id == book.id).firstOrNull?.game ?? const GameDetails();
    final summary = gameSummary(context, game);
    final db = ref.read(databaseProvider);
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        FamilyCard(book: book, game: true),
        ReadOnlyField(
            label: familyText(context, 'Joueurs, durée, âge', 'Players, time, age'), value: summary.isEmpty ? '—' : summary),
        const SizedBox(height: 20),
        if (book.author.trim().isNotEmpty) ...[
          ReadOnlyField(label: familyText(context, 'Auteur ou éditeur', 'Author or publisher'), value: book.author),
          const SizedBox(height: 20),
        ],
        if (book.description case final text? when text.isNotEmpty) ...[
          ReadOnlyField(label: context.l10n.fieldDescription, value: text),
          const SizedBox(height: 20),
        ],
        RatingSelector(
          rating: book.rating,
          onChanged: (rating) => (db.update(db.books)..where((b) => b.id.equals(book.id)))
              .write(BooksCompanion(rating: Value(rating))),
        ),
        const SizedBox(height: 12),
        OutlinedButton.icon(
          onPressed: () =>
              Navigator.push(context, MaterialPageRoute<void>(builder: (_) => GameFormView(existing: book, game: game))),
          icon: const Icon(Icons.edit_outlined),
          label: Text(familyText(context, 'Modifier le jeu', 'Edit game')),
        ),
      ],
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
    for (final c in [_title, _author, _min, _max, _minutes, _age]) {
      c.dispose();
    }
    final cover = _cover;
    if (!_saved && cover != null && cover != widget.existing?.coverPath) CoverService.deleteCover(cover);
    super.dispose();
  }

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
    final known = GameDetails(
            minPlayers: int.tryParse(_min.text),
            maxPlayers: int.tryParse(_max.text),
            minutes: int.tryParse(_minutes.text),
            age: int.tryParse(_age.text))
        .completedBy(found.details);
    setState(() {
      if (_title.text.trim().isEmpty) _title.text = found.name;
      if (_author.text.trim().isEmpty) _author.text = found.designers;
      _min.text = known.minPlayers?.toString() ?? '';
      _max.text = known.maxPlayers?.toString() ?? '';
      _minutes.text = known.minutes?.toString() ?? '';
      _age.text = known.age?.toString() ?? '';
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
    var low = int.tryParse(_min.text), high = int.tryParse(_max.text);
    if (low != null && high != null && low > high) (low, high) = (high, low);
    final game =
        GameDetails(minPlayers: low, maxPlayers: high, minutes: int.tryParse(_minutes.text), age: int.tryParse(_age.text));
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
                    spacing: 8,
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
            const SizedBox(height: 24),
            FilledButton(onPressed: _busy ? null : _save, child: Text(t('Enregistrer', 'Save'))),
          ],
        ),
      ),
    );
  }
}
