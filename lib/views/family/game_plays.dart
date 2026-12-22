import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../controllers/family_library_controller.dart';
import '../../controllers/family_sync_controller.dart';
import '../../controllers/shared_prefs_provider.dart';
import '../../services/database.dart';
import '../../services/family_library.dart';
import '../../services/family_sync_service.dart' show FamilySyncService;
import '../../services/permission_service.dart';
import '../../utils/text_fold.dart';
import '../settings/sections/family_section.dart' show familyText;
import 'family_dialogs.dart' show formatDay;
import 'score_sheet_view.dart';

/// Address of the web page of the score sheets, if any.
class ScorePageController extends Notifier<String?> {
  static const _key = 'family_score_page';

  @override
  String? build() => ref.watch(sharedPrefsProvider).getString(_key);

  /// Only https pages. Returns false when the address cannot be used.
  bool set(String text) {
    final clean = text.trim();
    if (clean.isEmpty) {
      state = null;
      ref.read(sharedPrefsProvider).remove(_key);
      return true;
    }
    final uri = Uri.tryParse(clean);
    if (uri == null || uri.scheme != 'https' || uri.host.isEmpty) return false;
    state = clean;
    ref.read(sharedPrefsProvider).setString(_key, clean);
    return true;
  }
}

final scorePageProvider = NotifierProvider<ScorePageController, String?>(ScorePageController.new);

String _line(BuildContext context, GamePlay play) => [
      if (play.players.isNotEmpty) play.players.join(', '),
      if (play.winners.isNotEmpty)
        familyText(context, 'Gagné par ${play.winners.join(', ')}', 'Won by ${play.winners.join(', ')}'),
      if (play.note.isNotEmpty) play.note,
    ].join('\n');

/// When a game was played, with whom and who won. Shared with the others.
class GamePlays extends ConsumerWidget {
  final Book book;
  final List<String> members;

  /// Whether we have an expansion of this game.
  final bool extended;
  const GamePlays({super.key, required this.book, required this.members, this.extended = false});

  /// Names to offer, and those who usually play.
  Future<({List<String> names, Set<String> usual})> _people(WidgetRef ref) async {
    final me = ref.read(familySyncProvider).config?.name;
    final known = [for (final p in await ref.read(familyLibraryProvider).plays()) ...p.players];
    final names = <String>[];
    for (final name in [?me, ...members, ...known]) {
      if (names.length < 12 && !names.any((n) => foldText(n) == foldText(name))) names.add(name);
    }
    return (names: names, usual: {?me, ...members});
  }

  Future<void> _record(FamilyLibrary library, String? me,
      {required DateTime at, required List<String> players, required List<String> winners, required String note}) async {
    await library.addPlay(book.id,
        id: FamilySyncService.randomId(), at: at, players: players, winners: winners, note: note);
    // Played: no need to say it twice.
    if (me == null || players.contains(me)) await library.setRead(book.id, true, at: at);
  }

  Future<void> _add(BuildContext context, WidgetRef ref) async {
    final library = ref.read(familyLibraryProvider);
    final me = ref.read(familySyncProvider).config?.name;
    final people = await _people(ref);
    if (!context.mounted) return;
    final answer = await showDialog<({DateTime at, List<String> players, List<String> winners, String note})>(
        context: context, builder: (_) => _PlayDialog(people.names, people.usual));
    if (answer == null) return;
    await _record(library, me,
        at: answer.at, players: answer.players, winners: answer.winners, note: answer.note);
  }

  Future<void> _count(BuildContext context, WidgetRef ref) async {
    final library = ref.read(familyLibraryProvider);
    final me = ref.read(familySyncProvider).config?.name;
    final drafts = ref.read(scoreDraftsProvider.notifier);
    final people = await _people(ref);
    if (!context.mounted) return;
    final play = await Navigator.push(
        context,
        MaterialPageRoute<CountedPlay>(
            builder: (_) => ScoreSheetView(
                book: book, names: people.names, usual: people.usual, extended: extended)));
    if (play == null) return;
    await _record(library, me,
        at: DateUtils.dateOnly(DateTime.now()), players: play.players, winners: play.winners, note: play.note);
    // Only once the play is safe.
    drafts.remove(book.id);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    String t(String fr, String en) => familyText(context, fr, en);
    final plays = ref.watch(gamePlaysProvider(book.id)).value ?? const <GamePlay>[];
    final page = ref.watch(scorePageProvider);
    final counting = ref.watch(scoreDraftsProvider).containsKey('${book.id}');
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(plays.isEmpty ? t('Parties', 'Plays') : t('Parties (${plays.length})', 'Plays (${plays.length})'),
            style: Theme.of(context).textTheme.titleMedium),
        for (final play in plays.take(3)) _PlayTile(play),
        Wrap(spacing: 8, children: [
          OutlinedButton.icon(
              onPressed: () => _add(context, ref),
              icon: const Icon(Icons.add),
              label: Text(t('Noter une partie', 'Record a play'))),
          OutlinedButton.icon(
              onPressed: () => _count(context, ref),
              icon: const Icon(Icons.calculate_outlined),
              label: Text(counting ? t('Reprendre le comptage', 'Go on counting') : t('Compter les points', 'Keep score'))),
          if (page != null)
            TextButton.icon(
                onPressed: () => PermissionService.openWebPage(page),
                icon: const Icon(Icons.open_in_new),
                label: Text(t('Page web des scores', 'Web score page'))),
          if (plays.length > 3)
            TextButton(
                onPressed: () => Navigator.push(
                    context, MaterialPageRoute<void>(builder: (_) => _PlaysView(book))),
                child: Text(t('Toutes les parties', 'Every play'))),
        ]),
        const SizedBox(height: 12),
      ],
    );
  }
}

class _PlayTile extends ConsumerWidget {
  final GamePlay play;
  const _PlayTile(this.play);

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final text = _line(context, play);
    return ListTile(
      contentPadding: EdgeInsets.zero,
      visualDensity: VisualDensity.compact,
      leading: const Icon(Icons.casino_outlined),
      title: Text(formatDay(context, play.at)),
      subtitle: text.isEmpty ? null : Text(text),
      trailing: IconButton(
        icon: const Icon(Icons.close),
        tooltip: familyText(context, 'Effacer cette partie', 'Remove this play'),
        onPressed: () async {
          final library = ref.read(familyLibraryProvider);
          final sure = await showDialog<bool>(
            context: context,
            builder: (context) => AlertDialog(
              title: Text(familyText(context, 'Effacer cette partie ?', 'Remove this play?')),
              content: Text([formatDay(context, play.at), if (text.isNotEmpty) text].join('\n')),
              actions: [
                TextButton(
                    onPressed: () => Navigator.pop(context, false), child: Text(familyText(context, 'Annuler', 'Cancel'))),
                FilledButton(
                    onPressed: () => Navigator.pop(context, true), child: Text(familyText(context, 'Effacer', 'Remove'))),
              ],
            ),
          );
          if (sure == true) await library.removePlay(play.id);
        },
      ),
    );
  }
}

class _PlaysView extends ConsumerWidget {
  final Book book;
  const _PlaysView(this.book);

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final plays = ref.watch(gamePlaysProvider(book.id)).value ?? const <GamePlay>[];
    final wins = <String, int>{};
    for (final name in plays.expand((p) => p.winners)) {
      wins.update(name, (n) => n + 1, ifAbsent: () => 1);
    }
    return Scaffold(
      appBar: AppBar(title: Text(book.title)),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 32),
        children: [
          if (wins.isNotEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Text(familyText(context, 'Victoires : ', 'Wins: ') +
                  [for (final MapEntry(:key, :value) in wins.entries) '$key $value'].join(', ')),
            ),
          for (final play in plays) _PlayTile(play),
        ],
      ),
    );
  }
}

class _PlayDialog extends StatefulWidget {
  final List<String> names;
  final Set<String> usual;
  const _PlayDialog(this.names, this.usual);

  @override
  State<_PlayDialog> createState() => _PlayDialogState();
}

class _PlayDialogState extends State<_PlayDialog> {
  late final _names = [...widget.names];
  late final _players = {...widget.usual};
  final _winners = <String>{};
  final _other = TextEditingController();
  final _note = TextEditingController();
  DateTime _at = DateUtils.dateOnly(DateTime.now());

  @override
  void dispose() {
    _other.dispose();
    _note.dispose();
    super.dispose();
  }

  void _addName() {
    final name = _other.text.trim();
    if (name.isEmpty) return;
    setState(() {
      final known = _names.where((n) => foldText(n) == foldText(name)).firstOrNull;
      if (known == null) _names.add(name);
      _players.add(known ?? name);
      _other.clear();
    });
  }

  @override
  Widget build(BuildContext context) {
    String t(String fr, String en) => familyText(context, fr, en);
    return AlertDialog(
      title: Text(t('Noter une partie', 'Record a play')),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            TextButton.icon(
              icon: const Icon(Icons.event_outlined),
              label: Text(formatDay(context, _at)),
              onPressed: () async {
                final today = DateTime.now();
                final day = await showDatePicker(
                    context: context, initialDate: _at, firstDate: DateTime(today.year - 20), lastDate: today);
                if (day != null && mounted) setState(() => _at = day);
              },
            ),
            Text(t('Qui a joué ?', 'Who played?')),
            Wrap(spacing: 6, children: [
              for (final name in _names)
                FilterChip(
                  label: Text(name),
                  selected: _players.contains(name),
                  onSelected: (on) => setState(() {
                    on ? _players.add(name) : _players.remove(name);
                    if (!on) _winners.remove(name);
                  }),
                ),
            ]),
            Row(children: [
              Expanded(
                child: TextField(
                  controller: _other,
                  textCapitalization: TextCapitalization.words,
                  onSubmitted: (_) => _addName(),
                  decoration: InputDecoration(labelText: t('Quelqu\'un d\'autre', 'Somebody else')),
                ),
              ),
              IconButton(icon: const Icon(Icons.add), tooltip: t('Ajouter', 'Add'), onPressed: _addName),
            ]),
            const SizedBox(height: 12),
            if (_players.isNotEmpty) ...[
              Text(t('Qui a gagné ? (facultatif)', 'Who won? (optional)')),
              Wrap(spacing: 6, children: [
                for (final name in _names)
                  if (_players.contains(name))
                    FilterChip(
                      label: Text(name),
                      selected: _winners.contains(name),
                      onSelected: (on) => setState(() => on ? _winners.add(name) : _winners.remove(name)),
                    ),
              ]),
            ],
            TextField(
              controller: _note,
              textCapitalization: TextCapitalization.sentences,
              decoration: InputDecoration(labelText: t('Note, scores (facultatif)', 'Note, scores (optional)')),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: Text(t('Annuler', 'Cancel'))),
        FilledButton(
          onPressed: () {
            _addName();
            Navigator.pop(context, (
              at: _at,
              players: [for (final n in _names) if (_players.contains(n)) n],
              winners: [for (final n in _names) if (_winners.contains(n)) n],
              note: _note.text.trim(),
            ));
          },
          child: Text(t('Enregistrer', 'Save')),
        ),
      ],
    );
  }
}
