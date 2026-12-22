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
import 'game_rules_sheet.dart';
import 'score_scenery.dart';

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
class ScoreSheetView extends StatelessWidget {
  final Book book;

  /// Names offered, and those who usually play.
  final List<String> names;
  final Set<String> usual;

  /// Whether we have an expansion of this game.
  final bool extended;
  const ScoreSheetView(
      {super.key, required this.book, required this.names, required this.usual, this.extended = false});

  @override
  Widget build(BuildContext context) {
    final scenery = ScoreScenery.of(ScoreSheet.of(book.title));
    return Theme(data: scenery.theme(Theme.of(context)), child: _ScoreSheetPage(this, scenery));
  }
}

class _ScoreSheetPage extends ConsumerStatefulWidget {
  final ScoreSheetView sheet;
  final ScoreScenery scenery;
  const _ScoreSheetPage(this.sheet, this.scenery);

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
  late ScoreSheet _sheet = ScoreSheet.of(widget.book.title);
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

  // The deal of tarot being typed. The taker is the player shown.
  int? _partner;
  TarotContract _contract = TarotContract.guard;
  int _oudlers = 1;
  int? _won;
  int _petit = 0;
  int _handful = 0;
  TarotSlam _slam = TarotSlam.none;
  final _scroll = ScrollController();

  /// Who wins a tie, once the players have checked the rule.
  String? _tieWinner;

  String _t(String fr, String en) => familyText(context, fr, en);
  ScoreGame get _g => _game!;
  PlayerScore get _p => _g.players[_on];

  @override
  void dispose() {
    _other.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _change(VoidCallback change) {
    setState(change);
    ref.read(scoreDraftsProvider.notifier).keep(widget.book.id, _g);
  }

  void _show(int player) {
    setState(() {
      _on = player;
      _place = 0;
    });
    // At the end of a game each player starts at the top of the sheet.
    if (_g.sheet != ScoreSheet.carcassonne && _scroll.hasClients) _scroll.jumpTo(0);
  }

  void _go(_Step step) {
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() {
      _step = step;
      _tieWinner = null;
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
                if (_step == _Step.points)
                  _tabs()
                else
                  const SizedBox(height: 150),
                Expanded(
                  child: SingleChildScrollView(
                    controller: _scroll,
                    padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: switch (_step) {
                        _Step.players => _setup(),
                        _Step.points => _points(),
                        _Step.result => _result(),
                      },
                    ),
                  ),
                ),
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
            // At tarot the players are chosen as takers.
            if (_g.players.length > 1 && _g.sheet != ScoreSheet.tarot) ...[
              Expanded(
                  child: OutlinedButton(
                      onPressed: () => _show((_on + 1) % _g.players.length),
                      child: Text(_t('Suivant', 'Next')))),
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
        europe: _europe, extension: _extension, lowWins: _lowWins);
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
          onChanged: (s) => setState(() => _sheet = s ?? _sheet),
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

  Widget _tabs() => SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
        child: Row(children: [
          for (final (i, p) in _g.players.indexed)
            Padding(
              padding: const EdgeInsets.only(right: 8),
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
                    onTap: () => _show(i),
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(minWidth: 88, maxWidth: 140),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                        child: Column(children: [
                          Row(mainAxisSize: MainAxisSize.min, children: [
                            Icon(Icons.circle, size: 12, color: _colors[i % 10]),
                            const SizedBox(width: 6),
                            Flexible(child: Text(p.name, overflow: TextOverflow.ellipsis)),
                          ]),
                          Text('${_g.total(p)}', style: Theme.of(context).textTheme.headlineSmall),
                        ]),
                      ),
                    ),
                  ),
                ),
              ),
            ),
        ]),
      );

  List<Widget> _points() => switch (_g.sheet) {
        ScoreSheet.akropolis => [
            for (final (id, fr, en) in ScoreGame.quarters)
              _Field(
                  _t(fr, en),
                  Row(children: [
                    _number(id, label: _t('Quartiers', 'Districts'), width: 104),
                    const Padding(padding: EdgeInsets.symmetric(horizontal: 8), child: Text('×')),
                    _number('$id*', label: _t('Étoiles', 'Stars'), width: 104),
                  ]),
                  hint: id == 'hab' ? _t('Seulement le plus grand groupe', 'Only the largest group') : null,
                  points: _p[id] * _p['$id*']),
            _numberField('pierres', _t('Pierres restantes', 'Stones left'), _t('1 point chacune', '1 point each')),
            Text(_t(
                'Quartiers : ceux qui sont bien placés comptent 1 au premier niveau, 2 au deuxième, 3 au troisième.\n'
                    'Étoiles : le total des étoiles sur tes places de cette couleur.',
                'Districts: well placed ones count 1 on the first level, 2 on the second, 3 on the third.\n'
                    'Stars: all the stars on your plazas of this colour.')),
          ],
        ScoreSheet.carcassonne => _carcassonne(),
        ScoreSheet.rail => [
            for (final (length, points) in _g.routes)
              _Field(
                  length == 1 ? _t('1 wagon', '1 train') : _t('$length wagons', '$length trains'),
                  _stepper('r$length', 45, _t('routes de $length', 'routes of $length')),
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
            _numberField('ok', _t('Destinations réussies', 'Completed tickets'), _t('Total des points', 'Total points')),
            _numberField('ko', _t('Destinations ratées', 'Failed tickets'),
                _t('Total, sans le signe moins', 'Total, without the minus sign')),
            if (_g.europe)
              _Field(_t('Gares en réserve', 'Stations left'), _stepper('gares', 3, _t('gares', 'stations')),
                  hint: _t('4 points chacune', '4 points each')),
            _Field(
                _t('Chemin le plus long', 'Longest route'),
                Switch(value: _p['long'] == 1, onChanged: (on) => _change(() => _p.values['long'] = on ? 1 : 0)),
                hint: _t('10 points, aussi en cas d\'égalité', '10 points, also when tied')),
          ],
        ScoreSheet.faraway => [
            for (var i = 8; i > 0; i--)
              _numberField(
                  'c$i',
                  _t('Région $i', 'Region $i'),
                  switch (i) {
                    8 => _t('La dernière posée, comptée en premier', 'The last one played, counted first'),
                    1 => _t('La première posée', 'The first one played'),
                    _ => null,
                  }),
            _numberField('sanct', _t('Sanctuaires', 'Sanctuaries'),
                _t('Total de tous tes sanctuaires', 'Total of all your sanctuaries')),
          ],
        ScoreSheet.naishi => _naishi(),
        ScoreSheet.tarot => _tarot(),
        ScoreSheet.rummikub ||
        ScoreSheet.skyjo ||
        ScoreSheet.flip7 ||
        ScoreSheet.sixTakes ||
        ScoreSheet.dekal ||
        ScoreSheet.free =>
          _rounds(),
      };

  List<Widget> _rounds() {
    final sheet = _g.sheet;
    final hint = switch (sheet) {
      ScoreSheet.rummikub => _t(
          'Tape les points restés sur chaque chevalet (joker : 30), 0 pour qui a fini. Le gagnant reçoit le total des autres.',
          'Type the points left on each rack (joker: 30), 0 for who went out. The winner gets the total of the others.'),
      ScoreSheet.skyjo => _t(
          '×2 pour qui a fini la manche sans avoir seul le plus petit score. Un score nul ou négatif ne double pas.',
          '×2 for who ended the round without the single lowest score. Zero or less is not doubled.'),
      ScoreSheet.flip7 => _t('Cartes Numéro (doublées avec ×2), puis les bonus +, puis 15 pour un Flip 7.',
          'Number cards (doubled with ×2), then the + bonuses, then 15 for a Flip 7.'),
      ScoreSheet.sixTakes => _t('Les têtes de bœufs ramassées.', 'The bull heads taken.'),
      ScoreSheet.dekal => _t('Le total des cartes restées dans la grille.', 'The total of the cards left in the grid.'),
      _ => null,
    };
    return [
      if (sheet.limit case final limit?)
        Text(
            _g.over
                ? _t('$limit points atteints : la partie se termine avec cette manche.',
                    '$limit points reached: the game ends with this round.')
                : _t('La partie se termine à $limit points. Le plus ${_g.lowWins ? 'bas' : 'haut'} gagne.',
                    'The game ends at $limit points. The ${_g.lowWins ? 'lowest' : 'highest'} wins.'),
            style: Theme.of(context).textTheme.titleSmall),
      if (hint != null) Padding(padding: const EdgeInsets.symmetric(vertical: 8), child: Text(hint)),
      for (var i = 0; i < _g.rounds; i++)
        _Field(
            _t('Manche ${i + 1}', 'Round ${i + 1}'),
            Row(mainAxisSize: MainAxisSize.min, children: [
              if (sheet == ScoreSheet.skyjo)
                Padding(
                  padding: const EdgeInsets.only(right: 4),
                  child: FilterChip(
                      label: const Text('×2'),
                      showCheckmark: false,
                      selected: _p['m$i'] > 0 && _p['d$i'] == 1,
                      onSelected: _p['m$i'] > 0 ? (on) => _change(() => _p.values['d$i'] = on ? 1 : 0) : null),
                ),
              if (sheet == ScoreSheet.skyjo || sheet == ScoreSheet.free)
                IconButton(
                    // Number keyboards often have no minus sign.
                    icon: const Icon(Icons.exposure),
                    tooltip: _t('Changer le signe', 'Change the sign'),
                    onPressed: () => _change(() {
                          _p.values['m$i'] = -_p['m$i'];
                          _p.values.remove('d$i');
                        })),
              _number('m$i'),
            ])),
      OutlinedButton.icon(
          onPressed: () => _change(() => _p.values['m${_g.rounds}'] = 0),
          icon: const Icon(Icons.add),
          label: Text(_t('Ajouter une manche', 'Add a round'))),
    ];
  }

  Widget _choice<T>(String title, List<(T, String)> values, T selected, ValueChanged<T> onSelected) => Padding(
        padding: const EdgeInsets.only(top: 8),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(title, style: Theme.of(context).textTheme.titleSmall),
          Wrap(spacing: 6, children: [
            for (final (value, name) in values)
              ChoiceChip(
                  label: Text(name),
                  showCheckmark: false,
                  selected: value == selected,
                  onSelected: (_) => setState(() => onSelected(value))),
          ]),
        ]),
      );

  List<Widget> _tarot() {
    final players = _g.players;
    final partner = _partner == _on ? null : _partner;
    final deal = _won == null
        ? null
        : TarotDeal(
            taker: _on,
            partner: partner,
            contract: _contract,
            oudlers: _oudlers,
            won: _won!,
            petit: _petit,
            handful: _handful,
            slam: _slam);
    final trumps = switch (players.length) { 3 => (13, 15, 18), 4 => (10, 13, 15), _ => (8, 10, 13) };
    return [
      Text(_t('Preneur : ${_p.name}', 'Taker: ${_p.name}'), style: Theme.of(context).textTheme.titleMedium),
      Text(_t('Touche un autre joueur en haut pour changer.', 'Tap another player above to change.')),
      if (players.length == 5)
        _choice<int?>(
            _t('Avec', 'With'),
            [
              (null, _t('Seul', 'Alone')),
              for (final (i, p) in players.indexed) if (i != _on) (i, p.name),
            ],
            partner,
            (v) => _partner = v),
      _choice(_t('Contrat', 'Contract'), [for (final c in TarotContract.values) (c, _t(c.fr, c.en))], _contract,
          (v) => _contract = v),
      _choice(_t('Bouts du preneur', 'Oudlers of the taker'), [for (var i = 0; i < 4; i++) (i, '$i')], _oudlers,
          (v) => _oudlers = v),
      const SizedBox(height: 8),
      _Field(
          _t('Points du preneur', 'Points of the taker'),
          _NumberInput(
              // A new field for each deal.
              key: ValueKey('deal ${_g.deals}'),
              value: _won ?? 0,
              onChanged: (v) => setState(() => _won = v < 0 || v > 91 ? null : v)),
          hint: _t('Sur 91. Un demi-point va au camp qui gagne.', 'Out of 91. Half a point goes to the winning side.')),
      _choice(
          _t('Petit au bout', 'Petit in the last trick'),
          [(0, _t('Non', 'No')), (1, _t('Attaque', 'Attack')), (-1, _t('Défense', 'Defence'))],
          _petit,
          (v) => _petit = v),
      _choice(
          _t('Poignée (${trumps.$1}, ${trumps.$2} ou ${trumps.$3} atouts)',
              'Handful (${trumps.$1}, ${trumps.$2} or ${trumps.$3} trumps)'),
          [(0, _t('Non', 'No')), (1, 'Simple'), (2, 'Double'), (3, 'Triple')],
          _handful,
          (v) => _handful = v),
      _choice(_t('Chelem', 'Slam'), [for (final s in TarotSlam.values) (s, _t(s.fr, s.en))], _slam, (v) => _slam = v),
      const SizedBox(height: 12),
      SizedBox(
        width: double.infinity,
        child: FilledButton.tonal(
            onPressed: deal == null
                ? null
                : () {
                    FocusManager.instance.primaryFocus?.unfocus();
                    _change(() {
                      _g.addDeal(deal);
                      _won = null;
                      _partner = null;
                      _petit = _handful = 0;
                      _slam = TarotSlam.none;
                    });
                  },
            child: Text(
                deal == null
                    ? _t('Tape les points du preneur', 'Type the points of the taker')
                    : _t(
                        'Ajouter : ${deal.margin >= 0 ? 'réussi de ${deal.margin}' : 'chute de ${-deal.margin}'}, '
                            '${_p.name} ${_signed(deal.points(players.length)[_on])}',
                        'Add: ${deal.margin >= 0 ? 'made by ${deal.margin}' : 'down ${-deal.margin}'}, '
                            '${_p.name} ${_signed(deal.points(players.length)[_on])}'),
                textAlign: TextAlign.center)),
      ),
      if (_g.deals > 0) ...[
        const SizedBox(height: 12),
        _undoRow(_t('Donnes jouées', 'Deals played'), _g.undoDeal),
        for (var i = _g.deals - 1; i >= 0; i--)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Text('${i + 1}. ${[for (final p in players) '${p.name} ${_signed(p['m$i'])}'].join(', ')}'),
          ),
      ],
    ];
  }

  static String _signed(int points) => points > 0 ? '+$points' : '$points';

  Widget _undoRow(String title, VoidCallback undo) => Row(children: [
        Expanded(child: Text(title, style: Theme.of(context).textTheme.titleMedium)),
        TextButton.icon(
            onPressed: () => _change(undo), icon: const Icon(Icons.undo), label: Text(_t('Annuler', 'Undo'))),
      ]);

  Widget _number(String field, {String? label, double width = 88}) => _NumberInput(
        key: ValueKey('$_on $field'),
        value: _p[field],
        label: label,
        width: width,
        onChanged: (v) => _change(() => _p.values[field] = v),
      );

  Widget _numberField(String field, String title, [String? hint]) => _Field(title, _number(field), hint: hint);

  Widget _stepper(String field, int max, String label) => _Stepper(
      value: _p[field], max: max, label: label, onChanged: (v) => _change(() => _p.values[field] = v));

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
              height: 60,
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
    Widget row(int from) => Row(children: [
          for (var i = from; i < from + 5; i++)
            Expanded(
              child: Padding(
                padding: const EdgeInsets.all(2),
                child: tile(
                    _p.cards[i],
                    switch ((_p.cards[i], _p.copies[i])) {
                      (null, _) => '${i - from + 1}',
                      (final card?, null) => card.legendOf == null ? name(card) : name(card).replaceFirst(' ', '\n'),
                      (final card?, final copy?) => '${name(card)}\n= ${name(copy)}',
                    },
                    () => setState(() => _place = i),
                    selected: i == _place,
                    label: '${from == 0 ? _t('Ligne', 'Line') : _t('Main', 'Hand')}, ${i - from + 1} : '
                        '${_p.cards[i] == null ? _t('vide', 'empty') : name(_p.cards[i]!)}'),
              ),
            ),
        ]);

    void put(NaishiCard? card) => _change(() {
          _p.cards[_place] = card;
          _p.copies.remove(_place);
          // A ninja still has to say whom it copies.
          if (card != null && !card.isNinja && _place < 9) _place++;
        });

    Widget palette(List<Widget> cards) => GridView(
        shrinkWrap: true,
        physics: const NeverScrollableScrollPhysics(),
        gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
            maxCrossAxisExtent: 110, mainAxisExtent: 48, mainAxisSpacing: 6, crossAxisSpacing: 6),
        children: cards);

    final title = Theme.of(context).textTheme.titleMedium;
    return [
      Text(_t('Ligne', 'Line'), style: title),
      row(0),
      const SizedBox(height: 8),
      Text(_t('Main', 'Hand'), style: title),
      row(5),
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
      Text(_t('Carte de la place choisie', 'Card at the chosen place'), style: title),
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
          for (final (points, text) in [
            (0, _t('Pas à moi', 'Not mine')),
            (4, _t('4 points', '4 points')),
            (7, _t('7 points', '7 points')),
          ])
            ChoiceChip(
                label: Text(text),
                showCheckmark: false,
                selected: _p['ryokan'] == points,
                onSelected: (_) => _change(() {
                      // There is only one.
                      if (points > 0) {
                        for (final p in _g.players) {
                          p.values.remove('ryokan');
                        }
                      }
                      _p.values['ryokan'] = points;
                    })),
        ]),
        const SizedBox(height: 4),
        // The booklets we could read do not show these icons.
        Text(
            _t(
                'À vérifier sur vos cartes : le Cavalier légende compte ici les fortins et les torii comme bâtiments, '
                    'et le Ryokan est un type de carte de plus pour le Ronin.',
                'To check on your cards: here the Legend Rider counts forts and torii as buildings, '
                    'and the Ryokan is one more kind of card for the Ronin.'),
            style: Theme.of(context).textTheme.bodySmall),
      ],
      const SizedBox(height: 12),
      for (final line in _g.lines(_p)) _Field(_t(line.fr, line.en), Text('${line.points}')),
    ];
  }

  // Result

  List<Widget> _result() {
    final ranking = _g.ranking;
    final first = [for (final r in ranking) if (r.rank == 1) r.player.name];
    final theme = Theme.of(context);
    final lines = [for (final p in _g.players) {for (final l in _g.lines(p)) _t(l.fr, l.en): l.points}];
    return [
      if (ranking.length > 1)
        Text(
            _tieWinner == null && first.length > 1
                ? _t('Égalité !', 'A tie!')
                : _t('${_tieWinner ?? first.first} gagne', '${_tieWinner ?? first.first} wins'),
            style: theme.textTheme.headlineMedium),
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
      Text(_t('Détail', 'Details'), style: theme.textTheme.titleMedium),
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
    ];
  }
}

/// A line of the sheet: what to count on the left, the input on the right.
class _Field extends StatelessWidget {
  final String title;
  final String? hint;
  final Widget input;
  final int? points;
  const _Field(this.title, this.input, {this.hint, this.points});

  @override
  Widget build(BuildContext context) => Container(
        decoration: BoxDecoration(border: Border(top: BorderSide(color: Theme.of(context).dividerColor))),
        padding: const EdgeInsets.symmetric(vertical: 8),
        constraints: const BoxConstraints(minHeight: 56),
        child: points == null
            ? Row(children: [Expanded(child: _label(context)), const SizedBox(width: 8), input])
            : Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(children: [Expanded(child: _label(context)), Text('$points pts')]),
                const SizedBox(height: 8),
                input,
              ]),
      );

  Widget _label(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(title, style: Theme.of(context).textTheme.titleSmall),
        if (hint != null) Text(hint!, style: Theme.of(context).textTheme.bodySmall),
      ]);
}

class _NumberInput extends StatefulWidget {
  final int value;
  final String? label;
  final double width;
  final ValueChanged<int> onChanged;
  const _NumberInput({super.key, required this.value, required this.onChanged, this.label, this.width = 88});

  @override
  State<_NumberInput> createState() => _NumberInputState();
}

class _NumberInputState extends State<_NumberInput> {
  late final _text = TextEditingController(text: _show(widget.value));

  static String _show(int value) => value == 0 ? '' : '$value';

  @override
  void didUpdateWidget(_NumberInput old) {
    super.didUpdateWidget(old);
    // Changed from outside, such as by the sign button.
    if (widget.value != (int.tryParse(_text.text) ?? 0)) _text.text = _show(widget.value);
  }

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => SizedBox(
        width: widget.width,
        child: TextField(
          controller: _text,
          keyboardType: TextInputType.number,
          textInputAction: TextInputAction.next,
          textAlign: TextAlign.center,
          inputFormatters: [
            FilteringTextInputFormatter.allow(RegExp(r'^-?\d*')),
            LengthLimitingTextInputFormatter(5),
          ],
          decoration: InputDecoration(
              isDense: true, hintText: '0', labelText: widget.label, border: const OutlineInputBorder()),
          onChanged: (text) => widget.onChanged(int.tryParse(text) ?? 0),
        ),
      );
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
