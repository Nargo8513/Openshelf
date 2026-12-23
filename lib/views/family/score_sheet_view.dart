import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../controllers/shared_prefs_provider.dart';
import '../../services/database.dart';
import '../../utils/score_sheets.dart';
import '../../utils/text_fold.dart';
import '../../widgets/book_cover.dart';
import '../settings/sections/family_section.dart' show familyText;
import 'akropolis_pad.dart';
import 'game_rules_sheet.dart';
import 'score_scenery.dart';
import 'score_table.dart';
import 'tarot_deal_form.dart';

/// Games being counted, by book, kept on this phone: a call or a locked screen
/// must not lose the points.
class ScoreDrafts extends Notifier<Map<String, Object?>> {
  static const _key = 'family_score_drafts';

  @override
  Map<String, Object?> build() {
    try {
      return (jsonDecode(ref.watch(sharedPrefsProvider).getString(_key) ?? '{}') as Map).cast();
    } on Object {
      return const {};
    }
  }

  ScoreGame? of(int bookId) {
    try {
      final json = state['$bookId'];
      return json == null ? null : ScoreGame.fromJson((json as Map).cast());
    } on Object {
      // Written by another version of the app.
      return null;
    }
  }

  void keep(int bookId, ScoreGame game) => _save({...state, '$bookId': jsonDecode(jsonEncode(game.toJson()))});

  void remove(int bookId) => _save({...state}..remove('$bookId'));

  void _save(Map<String, Object?> drafts) {
    state = drafts;
    ref.read(sharedPrefsProvider).setString(_key, jsonEncode(drafts));
  }
}

final scoreDraftsProvider = NotifierProvider<ScoreDrafts, Map<String, Object?>>(ScoreDrafts.new);

typedef CountedPlay = ({List<String> players, List<String> winners, String note});

enum _Step { players, points, result }

/// Counts the points of one game, then gives the play to record.
class ScoreSheetView extends ConsumerStatefulWidget {
  final Book book;

  /// Names offered, and those who usually play.
  final List<String> names;
  final Set<String> usual;

  /// Whether we have an expansion of this game.
  final bool extended;
  const ScoreSheetView(
      {super.key, required this.book, required this.names, required this.usual, this.extended = false});

  @override
  ConsumerState<ScoreSheetView> createState() => _ScoreSheetViewState();
}

/// Dresses the page as the chosen sheet, which may not be that of the title.
class _ScoreSheetViewState extends ConsumerState<ScoreSheetView> {
  late ScoreSheet _chosen = ref.read(scoreDraftsProvider.notifier).of(widget.book.id)?.sheet ??
      ScoreSheet.of(widget.book.title);

  @override
  Widget build(BuildContext context) {
    final scenery = ScoreScenery.of(_chosen);
    return Theme(
        data: scenery.theme(Theme.of(context)),
        child: _ScoreSheetPage(widget, scenery, _chosen, (sheet) => setState(() => _chosen = sheet)));
  }
}

class _ScoreSheetPage extends ConsumerStatefulWidget {
  final ScoreSheetView sheet;
  final ScoreScenery scenery;
  final ScoreSheet chosen;
  final ValueChanged<ScoreSheet> onChosen;
  const _ScoreSheetPage(this.sheet, this.scenery, this.chosen, this.onChosen);

  Book get book => sheet.book;

  @override
  ConsumerState<_ScoreSheetPage> createState() => _ScoreSheetPageState();
}

class _ScoreSheetPageState extends ConsumerState<_ScoreSheetPage> {
  static const _colors = [
    Color(0xFF2F6FB0), Color(0xFFC8402F), Color(0xFFE3B22C), Color(0xFF3F8F4F), Color(0xFF55555F),
    Color(0xFF8B57A8), Color(0xFFE07FA6), Color(0xFFE8862F), Color(0xFF2FA79B), Color(0xFF8A6A4A),
  ];

  late ScoreGame? _game = ref.read(scoreDraftsProvider.notifier).of(widget.book.id);
  late _Step _step = _game == null ? _Step.players : _Step.points;

  // Before the game.
  ScoreSheet get _sheet => widget.chosen;
  late final _limit = TextEditingController(text: '${_sheet.limit ?? ''}');
  late bool _europe = foldText(widget.book.title).contains('europe');
  bool _lowWins = false;
  late bool _extension = widget.sheet.extended || foldText(widget.book.title).contains('legendes');
  late final _names = [...widget.sheet.names];
  late final _chosen = [for (final n in widget.sheet.names) if (widget.sheet.usual.contains(n)) n];
  final _other = TextEditingController();

  // During the game.
  int _on = 0;
  int _place = 0;
  String _zone = 'routes';
  int _tiles = 1;
  int _shields = 0;
  bool _completed = true;

  /// The cell being typed: a player and a field.
  (int, String)? _cell;
  final _scroll = ScrollController();

  /// Who wins a tie, once the players have checked the rule.
  String? _tieWinner;

  String _t(String fr, String en) => familyText(context, fr, en);
  ScoreGame get _g => _game!;
  PlayerScore get _p => _g.players[_on];

  @override
  void dispose() {
    _other.dispose();
    _limit.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _change(VoidCallback change) {
    setState(change);
    ref.read(scoreDraftsProvider.notifier).keep(widget.book.id, _g);
  }

  void _go(_Step step) {
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() {
      _step = step;
      _tieWinner = null;
      _cell = null;
    });
    if (_scroll.hasClients) _scroll.jumpTo(0);
  }

  @override
  Widget build(BuildContext context) => PopScope(
        canPop: _step != _Step.result,
        onPopInvokedWithResult: (popped, _) {
          if (!popped) _go(_Step.points);
        },
        child: SceneryBackground(
          scenery: widget.scenery,
          height: _step == _Step.points ? 150 : 230,
          child: Scaffold(
            appBar: AppBar(
                title: Row(children: [
                  // The picture already on this phone: it is not part of the app.
                  if (widget.book.coverPath?.isNotEmpty ?? false) ...[
                    BookCover(
                        coverPath: widget.book.coverPath, width: 36, height: 36, borderRadius: BorderRadius.circular(6)),
                    const SizedBox(width: 10),
                  ],
                  Flexible(
                      child: Text(widget.book.title,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: widget.book.title.length > 16
                              ? const TextStyle(fontSize: 17, letterSpacing: 0, height: 1.15)
                              : null)),
                ]),
                actions: [
                  IconButton(
                      icon: const Icon(Icons.menu_book_outlined),
                      tooltip: _t('Rappel des règles', 'Reminder of the rules'),
                      onPressed: () => showGameRules(context, _game?.sheet ?? _sheet, widget.book.title)),
                  if (_game != null)
                    IconButton(
                        icon: const Icon(Icons.delete_outline),
                        tooltip: _t('Abandonner le comptage', 'Give up counting'),
                        onPressed: _giveUp),
                ]),
            body: SafeArea(
              child: Column(children: [
                if (_step != _Step.points)
                  const SizedBox(height: 150)
                else if (_g.sheet == ScoreSheet.carcassonne || _g.sheet == ScoreSheet.rail)
                  _tabs()
                else
                  const SizedBox(height: 16),
                if (_step == _Step.points && _g.over)
                  Container(
                    width: double.infinity,
                    color: Theme.of(context).colorScheme.primaryContainer,
                    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                    child: Text(
                        _t('${_g.limit} points atteints : termine la manche, puis touche « Résultat ».',
                            '${_g.limit} points reached: finish the round, then tap "Result".'),
                        style: TextStyle(
                            color: Theme.of(context).colorScheme.onPrimaryContainer, fontWeight: FontWeight.w600)),
                  ),
                Expanded(
                  child: _step == _Step.points && _isTable ? _table() : SingleChildScrollView(
                    controller: _scroll,
                    padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: switch (_step) {
                        _Step.players => _setup(),
                        _Step.points => switch (_g.sheet) {
                            ScoreSheet.naishi => _naishi(),
                            ScoreSheet.rail => _rail(),
                            _ => _carcassonne(),
                          },
                        _Step.result => _result(),
                      },
                    ),
                  ),
                ),
                if (_step == _Step.points && _cell != null) ?_tools(),
                // The keyboard leaves little room for the cells.
                if (_step != _Step.points || !_isTable || _isRounds || MediaQuery.viewInsetsOf(context).bottom == 0)
                  Padding(padding: const EdgeInsets.fromLTRB(16, 8, 16, 12), child: _buttons()),
              ]),
            ),
          ),
        ),
      );

  Widget _buttons() => switch (_step) {
        _Step.players => SizedBox(
            width: double.infinity,
            child: FilledButton(
                onPressed: _chosen.length >= _sheet.minPlayers && _chosen.length <= _sheet.maxPlayers ? _start : null,
                child: Text(_t('Commencer', 'Start')))),
        _Step.points => Row(children: [
            if (_secondAction(_g.sheet) case (final text, final action)?) ...[
              Expanded(child: OutlinedButton(onPressed: action, child: Text(text, textAlign: TextAlign.center))),
              const SizedBox(width: 12),
            ],
            Expanded(child: FilledButton(onPressed: () => _go(_Step.result), child: Text(_t('Résultat', 'Result')))),
          ]),
        _Step.result => Row(children: [
            Expanded(
                child: OutlinedButton(onPressed: () => _go(_Step.points), child: Text(_t('Corriger', 'Correct')))),
            const SizedBox(width: 12),
            Expanded(child: FilledButton(onPressed: _save, child: Text(_t('Enregistrer', 'Save')))),
          ]),
      };

  /// What else can be done while counting.
  (String, VoidCallback)? _secondAction(ScoreSheet sheet) => switch (sheet) {
        ScoreSheet.carcassonne || ScoreSheet.rail => (_t('Suivant', 'Next'), () => setState(() => _on = (_on + 1) % _g.players.length)),
        ScoreSheet.tarot => (_t('Ajouter une donne', 'Add a deal'), _addDeal),
        _ when _isRounds => (_t('Nouvelle manche', 'New round'), _addRound),
        _ => null,
      };

  Future<void> _giveUp() async {
    final sure = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(familyText(context, 'Abandonner le comptage ?', 'Give up counting?')),
        content: Text(familyText(context, 'Les points saisis seront effacés.', 'The points typed will be erased.')),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context, false), child: Text(familyText(context, 'Annuler', 'Cancel'))),
          FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: Text(familyText(context, 'Abandonner', 'Give up'))),
        ],
      ),
    );
    if (sure != true || !mounted) return;
    ref.read(scoreDraftsProvider.notifier).remove(widget.book.id);
    setState(() {
      _game = null;
      _on = 0;
      _step = _Step.players;
    });
  }

  void _save() {
    final ranking = _g.ranking;
    final play = (
      players: [for (final p in _g.players) p.name],
      winners: _tieWinner != null
          ? [_tieWinner!]
          // Alone, there is nobody to beat.
          : [for (final r in ranking) if (r.rank == 1 && ranking.length > 1) r.player.name],
      note: _g.summary,
    );
    Navigator.pop<CountedPlay>(context, play);
  }

  // Players

  void _start() {
    FocusManager.instance.primaryFocus?.unfocus();
    _game = ScoreGame(_sheet, [for (final n in _chosen) PlayerScore(n)],
        europe: _europe,
        extension: _extension,
        lowWins: _lowWins,
        limit: _sheet.hasLimit ? int.tryParse(_limit.text) ?? 0 : null);
    _change(() => _step = _Step.points);
  }

  void _addName() {
    final name = _other.text.trim();
    if (name.isEmpty) return;
    setState(() {
      final known = _names.where((n) => foldText(n) == foldText(name)).firstOrNull;
      if (known == null) _names.add(name);
      if (!_chosen.contains(known ?? name)) _chosen.add(known ?? name);
      _other.clear();
    });
  }

  String _sheetName(ScoreSheet sheet) => sheet == ScoreSheet.free ? _t(sheet.label, 'Points by round') : sheet.label;

  List<Widget> _setup() => [
        DropdownButtonFormField<ScoreSheet>(
          initialValue: _sheet,
          isExpanded: true,
          decoration: InputDecoration(labelText: _t('Feuille de scores', 'Score sheet')),
          items: [for (final s in ScoreSheet.values) DropdownMenuItem(value: s, child: Text(_sheetName(s)))],
          onChanged: (s) {
            if (s == null) return;
            _limit.text = '${s.limit ?? ''}';
            widget.onChosen(s);
          },
        ),
        const SizedBox(height: 12),
        if (_sheet == ScoreSheet.rail)
          Wrap(spacing: 8, children: [
            for (final (europe, name) in [(false, _t('États-Unis', 'United States')), (true, 'Europe')])
              ChoiceChip(
                  label: Text(name), selected: _europe == europe, onSelected: (_) => setState(() => _europe = europe)),
          ]),
        if (_sheet == ScoreSheet.free)
          Wrap(spacing: 8, children: [
            for (final (low, name) in [
              (false, _t('Le plus haut gagne', 'Highest wins')),
              (true, _t('Le plus bas gagne', 'Lowest wins')),
            ])
              ChoiceChip(label: Text(name), selected: _lowWins == low, onSelected: (_) => setState(() => _lowWins = low)),
          ]),
        if (_sheet == ScoreSheet.naishi || _sheet == ScoreSheet.carcassonne)
          SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(_sheet == ScoreSheet.naishi
                  ? _t('Avec Légendes et Voyageurs', 'With Legends and Travellers')
                  : _t('Avec La Tour, Princesse et Dragon', 'With The Tower, The Princess & the Dragon')),
              value: _extension,
              onChanged: (on) => setState(() => _extension = on)),
        if (_sheet.hasLimit)
          TextField(
            controller: _limit,
            keyboardType: TextInputType.number,
            inputFormatters: [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(5)],
            decoration: InputDecoration(
                labelText: _t('La partie se termine à', 'The game ends at'),
                suffixText: 'points',
                helperText: _t('Laisse vide pour jouer sans limite.', 'Leave empty to play without a limit.')),
          ),
        const SizedBox(height: 12),
        Text(_t('Qui joue ?', 'Who plays?'), style: Theme.of(context).textTheme.titleMedium),
        Text(switch (_sheet) {
          ScoreSheet.naishi => _t('Ce jeu se joue à 2.', 'This game is for 2 players.'),
          ScoreSheet.tarot => _t('La feuille compte à 3, 4 ou 5 joueurs.', 'The sheet counts for 3, 4 or 5 players.'),
          _ => _t('Coche les joueurs dans l\'ordre du tour.', 'Tick the players in turn order.'),
        }),
        const SizedBox(height: 4),
        Wrap(spacing: 6, children: [
          for (final name in _names)
            FilterChip(
              label: Text(_chosen.contains(name) ? '${_chosen.indexOf(name) + 1}. $name' : name),
              showCheckmark: false,
              selected: _chosen.contains(name),
              onSelected: (on) => setState(() => on ? _chosen.add(name) : _chosen.remove(name)),
            ),
        ]),
        Row(children: [
          Expanded(
            child: TextField(
              controller: _other,
              textCapitalization: TextCapitalization.words,
              onSubmitted: (_) => _addName(),
              decoration: InputDecoration(labelText: _t('Quelqu\'un d\'autre', 'Somebody else')),
            ),
          ),
          IconButton(icon: const Icon(Icons.add), tooltip: _t('Ajouter', 'Add'), onPressed: _addName),
        ]),
      ];

  // Points

  Widget _tabs() {
    final tabs = [for (final (i, p) in _g.players.indexed) _tab(i, p)];
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 4, 12, 8),
      child: tabs.length <= 4
          ? Row(children: [for (final tab in tabs) Expanded(child: tab)])
          : SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(children: [for (final tab in tabs) SizedBox(width: 96, child: tab)])),
    );
  }

  Widget _tab(int i, PlayerScore p) => Padding(
              padding: const EdgeInsets.symmetric(horizontal: 3),
              child: Semantics(
                selected: i == _on,
                button: true,
                child: Material(
                  color: i == _on
                      ? Theme.of(context).colorScheme.secondaryContainer
                      : Theme.of(context).colorScheme.surfaceContainerHighest,
                  shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                      side: BorderSide(color: i == _on ? _colors[i % 10] : Colors.transparent, width: 3)),
                  clipBehavior: Clip.antiAlias,
                  child: InkWell(
                    onTap: () => setState(() => _on = i),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
                        child: Column(children: [
                          Row(mainAxisSize: MainAxisSize.min, children: [
                            Icon(Icons.circle, size: 12, color: _colors[i % 10]),
                            const SizedBox(width: 6),
                            Flexible(child: Text(p.name, overflow: TextOverflow.ellipsis)),
                          ]),
                          FittedBox(
                              fit: BoxFit.scaleDown,
                              child: Text('${_g.total(p)}', style: Theme.of(context).textTheme.headlineSmall)),
                        ]),
                      ),
                  ),
                ),
              ),
            );

  // Everybody on one page

  /// The others are counted during the game, one player at a time.
  bool get _isTable => !const {ScoreSheet.naishi, ScoreSheet.carcassonne, ScoreSheet.rail}.contains(_g.sheet);

  bool get _isRounds => const {
        ScoreSheet.rummikub,
        ScoreSheet.skyjo,
        ScoreSheet.flip7,
        ScoreSheet.sixTakes,
        ScoreSheet.dekal,
        ScoreSheet.free,
      }.contains(_g.sheet);

  Widget _table() {
    final sheet = _g.sheet;
    final pad = sheet == ScoreSheet.akropolis;
    final table = ScoreTable(
      names: [for (final p in _g.players) p.name],
      marks: [for (var i = 0; i < _g.players.length; i++) _colors[i % 10]],
      totals: [for (final p in _g.players) _g.total(p)],
      labelWidth: switch (sheet) {
        ScoreSheet.akropolis => 44,
        ScoreSheet.faraway => 104,
        _ => 40,
      },
      minColumn: pad ? 74 : 62,
      corner: pad
          ? const Icon(Icons.groups, color: Color(0xFF5D544C))
          : Text(_isRounds || sheet == ScoreSheet.tarot ? _t('N°', 'No.') : ''),
      totalLabel: pad
          ? const Text('=', style: TextStyle(fontSize: 24, fontWeight: FontWeight.w700))
          : const Text('Total', style: TextStyle(fontWeight: FontWeight.w600, fontSize: 13)),
      frieze: pad ? MeanderPainter.new : null,
      background: pad ? padPaper : null,
      controller: _scroll,
      rows: switch (sheet) {
        ScoreSheet.akropolis => _akropolis(),
        ScoreSheet.faraway => _faraway(),
        ScoreSheet.tarot => _deals(),
        _ => _rounds(),
      },
      below: switch (sheet) {
        ScoreSheet.akropolis => [
            Text.rich(TextSpan(children: [
              const WidgetSpan(alignment: PlaceholderAlignment.middle, child: PadMark(star: true, color: Color(0xFF857B71))),
              TextSpan(text: _t(' étoiles des places × ', ' stars of the plazas × ')),
              const WidgetSpan(alignment: PlaceholderAlignment.middle, child: PadMark(star: false, color: Color(0xFF857B71))),
              TextSpan(
                  text: _t(' quartiers bien placés : 1 au premier niveau, 2 au deuxième, 3 au troisième.',
                      ' well placed districts: 1 on the first level, 2 on the second, 3 on the third.')),
            ])),
          ],
        ScoreSheet.faraway => [
            Text(_t('La région 8 est la dernière posée, comptée en premier. Sanctuaires : le total de tous les tiens.',
                'Region 8 is the last one played, counted first. Sanctuaries: the total of all yours.')),
          ],
        ScoreSheet.tarot => [
            if (_g.deals == 0)
              Text(_t('Touche « Ajouter une donne » après chaque donne.', 'Tap "Add a deal" after each deal.'))
            else
              _undoButton(_t('Annuler la dernière donne', 'Undo the last deal'), _g.undoDeal),
          ],
        _ => _roundHints(),
      },
    );
    return pad
        ? Theme(data: padTheme(Theme.of(context)), child: DefaultTextStyle.merge(style: const TextStyle(color: Color(0xFF3A332D)), child: table))
        : table;
  }

  Widget _number(int player, String field, String title, {double width = 52, int? max, Widget? hint}) => ScoreNumber(
        key: ValueKey('$player $field'),
        value: _g.players[player][field],
        label: '${_g.players[player].name}, $title',
        width: width,
        max: max,
        hint: hint,
        onFocus: () => setState(() => _cell = (player, field)),
        onChanged: (v) => _change(() => _g.players[player].values[field] = v),
      );

  Widget _rowTitle(String title, [String? hint]) => Padding(
        padding: const EdgeInsets.symmetric(horizontal: 6),
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: SizedBox(
            width: 92 * MediaQuery.textScalerOf(context).scale(14) / 14,
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(title, style: Theme.of(context).textTheme.titleSmall?.copyWith(height: 1.15)),
              if (hint != null) Text(hint, style: Theme.of(context).textTheme.bodySmall),
            ]),
          ),
        ),
      );

  List<ScoreRow> _akropolis() => [
        for (final (id, fr, en) in ScoreGame.quarters)
          ScoreRow(
            height: 76,
            label: Semantics(label: _t(fr, en), child: QuarterIcon(id)),
            cell: (i) => Column(mainAxisAlignment: MainAxisAlignment.center, children: [
              Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                _number(i, '$id*', _t('étoiles, $fr', 'stars, $en'), width: 32, hint: const PadMark(star: true)),
                const Text('×', style: TextStyle(fontWeight: FontWeight.w700)),
                _number(i, id, _t('quartiers, $fr', 'districts, $en'), width: 32, hint: const PadMark(star: false)),
              ]),
              const SizedBox(height: 4),
              Text('= ${_g.players[i][id] * _g.players[i]['$id*']}',
                  style: TextStyle(
                      fontWeight: FontWeight.w700,
                      // Yellow cannot be read on the paper.
                      color: id == 'mar' ? const Color(0xFF835B00) : Color.lerp(quarterColor(id), Colors.black, .2))),
            ]),
          ),
        ScoreRow(
            label: Semantics(label: _t('Pierres', 'Stones'), child: const QuarterIcon('pierres', size: 32)),
            cell: (i) => _number(i, 'pierres', _t('pierres', 'stones'), width: 40)),
      ];

  /// Counted route after route: one touch adds what was just built.
  List<Widget> _rail() {
    Widget stepper(String field, int max, String label) => _Stepper(
        value: _p[field], max: max, label: label, onChanged: (v) => _change(() => _p.values[field] = v));
    return [
      for (final (length, points) in _g.routes)
        _Field(
            length == 1 ? _t('1 wagon', '1 train') : _t('$length wagons', '$length trains'),
            stepper('r$length', 45, _t('routes de $length', 'routes of $length')),
            hint: points == 1
                ? _t('1 point par route', '1 point per route')
                : _t('$points points par route', '$points points per route')),
      Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Text(
          _t('Wagons posés : ${_g.wagons(_p)} sur 45', 'Trains placed: ${_g.wagons(_p)} of 45'),
          style: _g.wagons(_p) > 45 ? TextStyle(color: Theme.of(context).colorScheme.error) : null,
        ),
      ),
      _Field(_t('Destinations réussies', 'Completed tickets'),
          _number(_on, 'ok', _t('destinations réussies', 'completed tickets'), width: 88),
          hint: _t('Total des points', 'Total points')),
      _Field(_t('Destinations ratées', 'Failed tickets'),
          _number(_on, 'ko', _t('destinations ratées', 'failed tickets'), width: 88),
          hint: _t('Total, sans le signe moins', 'Total, without the minus sign')),
      if (_g.europe)
        _Field(_t('Gares en réserve', 'Stations left'), stepper('gares', 3, _t('gares', 'stations')),
            hint: _t('4 points chacune', '4 points each')),
      _Field(_t('Chemin le plus long', 'Longest route'),
          Switch(value: _p['long'] == 1, onChanged: (on) => _change(() => _p.values['long'] = on ? 1 : 0)),
          hint: _t('10 points, aussi en cas d\'égalité', '10 points, also when tied')),
    ];
  }

  List<ScoreRow> _faraway() => [
        for (var n = 8; n > 0; n--)
          ScoreRow(
              label: _rowTitle(_t('Région $n', 'Region $n')),
              cell: (i) => _number(i, 'c$n', _t('région $n', 'region $n'))),
        ScoreRow(
            label: _rowTitle(_t('Sanctuaires', 'Sanctuaries')),
            cell: (i) => _number(i, 'sanct', _t('sanctuaires', 'sanctuaries'))),
      ];

  List<ScoreRow> _deals() => [
        for (var n = 0; n < _g.deals; n++)
          ScoreRow(
              height: 36,
              label: Text('${n + 1}'),
              cell: (i) => Text(_signed(_g.players[i]['m$n']),
                  style: _g.players[i]['m$n'] < 0 ? TextStyle(color: Theme.of(context).colorScheme.error) : null)),
      ];

  List<ScoreRow> _rounds() {
    final lines = [for (final p in _g.players) _g.lines(p)];
    // What was typed is not always what is counted.
    final worked = _g.sheet == ScoreSheet.rummikub || _g.sheet == ScoreSheet.skyjo;
    return [
      for (var n = 0; n < _g.rounds; n++)
        ScoreRow(
          height: worked ? 68 : 52,
          label: Text('${n + 1}'),
          cell: (i) {
            final points = lines[i][n].points;
            final typed = _g.players[i]['m$n'];
            return Column(mainAxisAlignment: MainAxisAlignment.center, children: [
              _number(i, 'm$n', _t('manche ${n + 1}', 'round ${n + 1}')),
              if (worked)
                Text(
                    points == typed ? '' : _g.sheet == ScoreSheet.skyjo ? '×2 = $points' : _signed(points),
                    style: Theme.of(context).textTheme.labelMedium),
            ]);
          },
        ),
    ];
  }

  List<Widget> _roundHints() {
    final sheet = _g.sheet;
    final hint = switch (sheet) {
      ScoreSheet.rummikub => _t(
          'Tape les points restés sur chaque chevalet (joker : 30), 0 pour qui a fini. Le gagnant reçoit le total des autres.',
          'Type the points left on each rack (joker: 30), 0 for who went out. The winner gets the total of the others.'),
      ScoreSheet.skyjo => _t(
          'Pour doubler un score ou changer son signe, touche la case. ×2 pour qui a fini la manche sans avoir seul le plus petit score. Un score nul ou négatif ne double pas.',
          'To double a score or change its sign, tap the cell. ×2 for who ended the round without the single lowest score. Zero or less is not doubled.'),
      ScoreSheet.flip7 => _t('Cartes Numéro (doublées avec ×2), puis les bonus +, puis 15 pour un Flip 7.',
          'Number cards (doubled with ×2), then the + bonuses, then 15 for a Flip 7.'),
      ScoreSheet.sixTakes => _t('Les têtes de bœufs ramassées.', 'The bull heads taken.'),
      ScoreSheet.dekal => _t('Le total des cartes restées dans la grille.', 'The total of the cards left in the grid.'),
      _ => null,
    };
    return [
      if (_g.limit > 0 && !_g.over)
        Text(
            _t('La partie se termine à ${_g.limit} points. Le plus ${_g.lowWins ? 'bas' : 'haut'} gagne.',
                'The game ends at ${_g.limit} points. The ${_g.lowWins ? 'lowest' : 'highest'} wins.'),
            style: Theme.of(context).textTheme.titleSmall),
      if (hint != null) Padding(padding: const EdgeInsets.only(top: 8), child: Text(hint)),
    ];
  }

  void _addRound() {
    _change(() => _g.players.first.values['m${_g.rounds}'] = 0);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scroll.hasClients) _scroll.jumpTo(_scroll.position.maxScrollExtent);
    });
  }

  /// What number keyboards lack, for the cell being typed.
  Widget? _tools() {
    final (player, field) = _cell!;
    if (_g.sheet != ScoreSheet.skyjo && _g.sheet != ScoreSheet.free) return null;
    final p = _g.players[player];
    final round = field.substring(1);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
      child: Row(children: [
        Expanded(
            child: Text(_t('${p.name}, manche ${int.parse(round) + 1}', '${p.name}, round ${int.parse(round) + 1}'),
                overflow: TextOverflow.ellipsis)),
        ActionChip(
            label: const Text('+/−'),
            tooltip: _t('Changer le signe', 'Change the sign'),
            onPressed: () => _change(() {
                  p.values[field] = -p[field];
                  p.values.remove('d$round');
                })),
        if (_g.sheet == ScoreSheet.skyjo) ...[
          const SizedBox(width: 8),
          FilterChip(
              label: const Text('×2'),
              showCheckmark: false,
              selected: p[field] > 0 && p['d$round'] == 1,
              onSelected: p[field] > 0
                  ? (on) => _change(() {
                        // Only one player ends a round.
                        for (final other in _g.players) {
                          other.values.remove('d$round');
                        }
                        if (on) p.values['d$round'] = 1;
                      })
                  : null),
        ],
      ]),
    );
  }

  Future<void> _addDeal() async {
    final deal = await showModalBottomSheet<TarotDeal>(
        context: context,
        isScrollControlled: true,
        useSafeArea: true,
        showDragHandle: true,
        builder: (_) => TarotDealForm([for (final p in _g.players) p.name]));
    if (deal == null || !mounted) return;
    _change(() => _g.addDeal(deal));
  }

  Widget _undoButton(String text, VoidCallback undo) =>
      TextButton.icon(onPressed: () => _change(undo), icon: const Icon(Icons.undo), label: Text(text));

  static String _signed(int points) => points > 0 ? '+$points' : '$points';

  Widget _undoRow(String title, VoidCallback undo) => Row(children: [
        Expanded(child: Text(title, style: Theme.of(context).textTheme.titleMedium)),
        TextButton.icon(
            onPressed: () => _change(undo), icon: const Icon(Icons.undo), label: Text(_t('Annuler', 'Undo'))),
      ]);

  List<Widget> _carcassonne() {
    final points = carcassonnePoints(_zone, _tiles, shields: _shields, completed: _completed);
    return [
      Wrap(spacing: 6, children: [
        for (final (id, fr, en) in ScoreGame.zones)
          ChoiceChip(
              label: Text(_t(fr, en)),
              showCheckmark: false,
              selected: _zone == id,
              onSelected: (_) => setState(() {
                    _zone = id;
                    _tiles = id == 'abbayes' ? 9 : 1;
                    _shields = 0;
                    _completed = true;
                  })),
      ]),
      _Field(
          switch (_zone) {
            'abbayes' => _t('Tuiles, abbaye comprise', 'Tiles, with the monastery'),
            'pres' => _t('Villes terminées touchées', 'Completed cities touched'),
            'autre' => 'Points',
            _ => _t('Tuiles', 'Tiles'),
          },
          _Stepper(
              value: _tiles,
              min: 1,
              max: _zone == 'abbayes' ? 9 : 200,
              label: _t('nombre', 'number'),
              onChanged: (v) => setState(() => _tiles = v))),
      if (_zone == 'villes') ...[
        _Field(
            _t('Blasons', 'Shields'),
            _Stepper(
                value: _shields,
                max: 30,
                label: _t('blasons', 'shields'),
                onChanged: (v) => setState(() => _shields = v))),
        _Field(_t('Ville terminée', 'Completed city'),
            Switch(value: _completed, onChanged: (on) => setState(() => _completed = on)),
            hint: _t('2 points par tuile et blason, sinon 1', '2 points per tile and shield, otherwise 1')),
      ],
      const SizedBox(height: 8),
      SizedBox(
        width: double.infinity,
        child: FilledButton.tonal(
            onPressed: () => _change(() => _g.addMove((player: _on, zone: _zone, points: points))),
            child: Text(_t('Ajouter $points à ${_p.name}', 'Add $points to ${_p.name}'))),
      ),
      if (_g.extension) ...[
        const SizedBox(height: 12),
        Text(_t('Fée', 'Fairy'), style: Theme.of(context).textTheme.titleSmall),
        Wrap(spacing: 8, children: [
          for (final (points, text) in [
            (1, _t('Début du tour : +1', 'Start of the turn: +1')),
            (3, _t('Évaluation : +3', 'Scoring: +3')),
          ])
            ActionChip(
                label: Text(text),
                onPressed: () => _change(() => _g.addMove((player: _on, zone: 'fee', points: points)))),
        ]),
        const SizedBox(height: 8),
        Text(_t('Tour : ${_p.name} rachète un pion à… (3 points)', 'Tower: ${_p.name} buys back a meeple from… (3 points)'),
            style: Theme.of(context).textTheme.titleSmall),
        Wrap(spacing: 8, children: [
          for (final (i, p) in _g.players.indexed)
            if (i != _on)
              ActionChip(
                  label: Text(p.name),
                  // Without 3 points, nothing can be bought back.
                  onPressed: _g.total(_p) < 3 ? null : () => _change(() => _g.payRansom(from: _on, to: i))),
        ]),
      ],
      const SizedBox(height: 8),
      Text(_t('Zone partagée à égalité ? Ajoute les mêmes points à chaque joueur concerné.',
          'Shared zone? Add the same points to each player.')),
      if (_g.moves.isNotEmpty) ...[
        const SizedBox(height: 12),
        _undoRow(_t('Derniers points', 'Last points'), _g.undoMove),
        for (final move in _g.moves.reversed.take(6))
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Text('${_g.players[move.player].name} : ${_signed(move.points)} (${_zoneName(move.zone)})'),
          ),
        const SizedBox(height: 12),
        _details(),
      ],
    ];
  }

  String _zoneName(String id) {
    final (_, fr, en) = [...ScoreGame.zones, ...ScoreGame.extensionZones].firstWhere((z) => z.$1 == id);
    return _t(fr, en);
  }

  List<Widget> _naishi() {
    Widget tile(NaishiCard? card, String text, VoidCallback onTap, {bool selected = false, String? label}) {
      final color = card == null ? Theme.of(context).colorScheme.surfaceContainerHighest : Color(card.color);
      final ink = card == null
          ? Theme.of(context).colorScheme.onSurface
          : ThemeData.estimateBrightnessForColor(color) == Brightness.dark
              ? Colors.white
              : Colors.black;
      return Semantics(
        button: true,
        selected: selected,
        label: label,
        excludeSemantics: label != null,
        child: Material(
          color: color,
          shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(8),
              side: BorderSide(
                  color: selected ? Theme.of(context).colorScheme.primary : Theme.of(context).dividerColor,
                  width: selected ? 4 : 1)),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onTap,
            child: SizedBox(
              height: 50,
              child: Padding(
                padding: const EdgeInsets.all(5),
                // Long names on a narrow phone.
                child: Center(
                    child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(text, textAlign: TextAlign.center, style: TextStyle(color: ink)))),
              ),
            ),
          ),
        ),
      );
    }

    String name(NaishiCard card) => _t(card.fr, card.en);
    Widget row(int player, int from) {
      final p = _g.players[player];
      final line = from == 0 ? _t('Ligne', 'Line') : _t('Main', 'Hand');
      return Row(children: [
        SizedBox(
            width: 40,
            child: FittedBox(
                fit: BoxFit.scaleDown,
                alignment: AlignmentDirectional.centerStart,
                child: Text(line, style: Theme.of(context).textTheme.bodySmall))),
        for (var i = from; i < from + 5; i++)
          Expanded(
            child: Padding(
              padding: const EdgeInsets.all(2),
              child: tile(
                  p.cards[i],
                  switch ((p.cards[i], p.copies[i])) {
                    (null, _) => '${i - from + 1}',
                    (final card?, null) => card.legendOf == null ? name(card) : name(card).replaceFirst(' ', '\n'),
                    (final card?, final copy?) => '${name(card)}\n= ${name(copy)}',
                  },
                  () => setState(() {
                        _on = player;
                        _place = i;
                      }),
                  selected: player == _on && i == _place,
                  label: '${p.name}, $line, ${i - from + 1} : '
                      '${p.cards[i] == null ? _t('vide', 'empty') : name(p.cards[i]!)}'),
            ),
          ),
      ]);
    }

    void put(NaishiCard? card) => _change(() {
          _p.cards[_place] = card;
          _p.copies.remove(_place);
          // A ninja still has to say whom it copies.
          if (card == null || card.isNinja) return;
          if (_place < 9) {
            _place++;
          } else if (_on == 0 && _g.players[1].cards.every((c) => c == null)) {
            _on = 1;
            _place = 0;
          }
        });

    Widget palette(List<Widget> cards) => GridView(
        shrinkWrap: true,
        physics: const NeverScrollableScrollPhysics(),
        gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
            maxCrossAxisExtent: 90, mainAxisExtent: 44, mainAxisSpacing: 6, crossAxisSpacing: 6),
        children: cards);

    final title = Theme.of(context).textTheme.titleMedium;
    return [
      for (final (i, p) in _g.players.indexed) ...[
        if (i > 0) const SizedBox(height: 8),
        Row(children: [
          Icon(Icons.circle, size: 12, color: _colors[i]),
          const SizedBox(width: 6),
          Expanded(child: Text(p.name, style: title, overflow: TextOverflow.ellipsis)),
          Text('${_g.total(p)}', style: Theme.of(context).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w700)),
        ]),
        row(i, 0),
        row(i, 5),
      ],
      if (_p.cards[_place]?.isNinja ?? false) ...[
        const SizedBox(height: 12),
        Text(
            _p.cards[_place] == NaishiCard.legendNinja
                ? _t('Le ninja copie, chez l\'adversaire', 'The ninja copies, from the opponent')
                : _t('Le ninja copie', 'The ninja copies'),
            style: title),
        Wrap(spacing: 6, children: [
          for (final card in NaishiCard.values)
            if (card.person)
              ChoiceChip(
                  label: Text(name(card)),
                  selected: _p.copies[_place] == card,
                  onSelected: (_) => _change(() => _p.copies[_place] = card)),
        ]),
      ],
      const SizedBox(height: 12),
      Text(_t('Carte de la place choisie, chez ${_p.name}', 'Card at the chosen place, ${_p.name}'), style: title),
      const SizedBox(height: 4),
      palette([
        for (final card in NaishiCard.values) if (!card.isExtension) tile(card, name(card), () => put(card)),
        tile(null, _t('Vider', 'Clear'), () => put(null)),
      ]),
      if (_g.extension) ...[
        const SizedBox(height: 12),
        Text(_t('Légendes et Voyageurs', 'Legends and Travellers'), style: title),
        const SizedBox(height: 4),
        palette([
          for (final card in NaishiCard.values)
            if (card.isExtension) tile(card, name(card).replaceFirst(' ', '\n'), () => put(card), label: name(card)),
        ]),
        const SizedBox(height: 12),
        Text('Ryokan', style: title),
        Wrap(spacing: 6, children: [
          for (final (player, points) in [
            (null, 0),
            for (final p in _g.players) ...[(p, 4), (p, 7)],
          ])
            ChoiceChip(
                label: Text(player == null ? _t('À personne', 'Nobody') : '${player.name} : $points'),
                showCheckmark: false,
                selected: player == null
                    ? _g.players.every((p) => p['ryokan'] == 0)
                    : player['ryokan'] == points,
                onSelected: (_) => _change(() {
                      // There is only one.
                      for (final p in _g.players) {
                        p.values.remove('ryokan');
                      }
                      if (player != null) player.values['ryokan'] = points;
                    })),
        ]),
      ],
      const SizedBox(height: 12),
      _details(),
    ];
  }

  // Result

  List<Widget> _result() {
    final ranking = _g.ranking;
    final first = [for (final r in ranking) if (r.rank == 1) r.player.name];
    final theme = Theme.of(context);
    final losers = _g.losers;
    return [
      if (ranking.length > 1)
        Text(
            _tieWinner == null && first.length > 1
                ? _t('Égalité !', 'A tie!')
                : _t('${_tieWinner ?? first.first} gagne', '${_tieWinner ?? first.first} wins'),
            style: theme.textTheme.headlineMedium),
      if (losers.isNotEmpty)
        Text(
            _t('${losers.map((p) => p.name).join(' et ')} ${losers.length > 1 ? 'perdent' : 'perd'} avec ${_g.total(losers.first)} points',
                '${losers.map((p) => p.name).join(' and ')} ${losers.length > 1 ? 'lose' : 'loses'} with ${_g.total(losers.first)} points'),
            style: theme.textTheme.titleMedium),
      const SizedBox(height: 8),
      for (final r in ranking)
        Card(
          margin: const EdgeInsets.only(bottom: 8),
          color: r.rank == 1 ? theme.colorScheme.primaryContainer : null,
          child: ListTile(
            leading: Icon(Icons.circle, color: _colors[_g.players.indexOf(r.player) % 10]),
            title: Text('${r.rank}. ${r.player.name}'),
            trailing: Text('${r.total}', style: theme.textTheme.headlineSmall),
          ),
        ),
      if (first.length > 1 && ranking.length > 1) ...[
        Text(_t('Égalité : ${_g.sheet.tieFr}', 'Tie: ${_g.sheet.tieEn}')),
        Wrap(spacing: 6, children: [
          for (final name in first)
            ChoiceChip(
                label: Text(_t('$name l\'emporte', '$name wins')),
                selected: _tieWinner == name,
                onSelected: (on) => setState(() => _tieWinner = on ? name : null)),
        ]),
      ],
      const SizedBox(height: 12),
      _details(),
    ];
  }

  Widget _details() {
    final lines = [for (final p in _g.players) {for (final l in _g.lines(p)) _t(l.fr, l.en): l.points}];
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text(_t('Détail', 'Details'), style: Theme.of(context).textTheme.titleMedium),
      SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: DataTable(
          columnSpacing: 20,
          horizontalMargin: 0,
          columns: [
            const DataColumn(label: Text('')),
            for (final p in _g.players) DataColumn(label: Text(p.name), numeric: true),
          ],
          rows: [
            for (final title in {for (final l in lines) ...l.keys})
              DataRow(cells: [
                DataCell(Text(title)),
                for (final l in lines) DataCell(Text('${l[title] ?? 0}')),
              ]),
          ],
        ),
      ),
    ]);
  }
}

/// A line of the sheet: what to count on the left, the input on the right.
class _Field extends StatelessWidget {
  final String title;
  final String? hint;
  final Widget input;
  const _Field(this.title, this.input, {this.hint});

  @override
  Widget build(BuildContext context) => Container(
        decoration: BoxDecoration(border: Border(top: BorderSide(color: Theme.of(context).dividerColor))),
        padding: const EdgeInsets.symmetric(vertical: 8),
        constraints: const BoxConstraints(minHeight: 56),
        child: Row(children: [Expanded(child: _label(context)), const SizedBox(width: 8), input]),
      );

  Widget _label(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(title, style: Theme.of(context).textTheme.titleSmall),
        if (hint != null) Text(hint!, style: Theme.of(context).textTheme.bodySmall),
      ]);
}

class _Stepper extends StatelessWidget {
  final int value;
  final int min;
  final int max;
  final String label;
  final ValueChanged<int> onChanged;
  const _Stepper(
      {required this.value, this.min = 0, required this.max, required this.label, required this.onChanged});

  @override
  Widget build(BuildContext context) => Row(mainAxisSize: MainAxisSize.min, children: [
        IconButton(
            icon: const Icon(Icons.remove),
            tooltip: familyText(context, 'Moins, $label', 'Less, $label'),
            onPressed: value > min ? () => onChanged(value - 1) : null),
        ConstrainedBox(
            constraints: const BoxConstraints(minWidth: 28),
            child: Text('$value', textAlign: TextAlign.center, style: Theme.of(context).textTheme.titleMedium)),
        IconButton(
            icon: const Icon(Icons.add),
            tooltip: familyText(context, 'Plus, $label', 'More, $label'),
            onPressed: value < max ? () => onChanged(value + 1) : null),
      ]);
}
