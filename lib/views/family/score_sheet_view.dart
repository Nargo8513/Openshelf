import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../controllers/shared_prefs_provider.dart';
import '../../services/database.dart';
import '../../utils/score_sheets.dart';
import '../../utils/text_fold.dart';
import '../settings/sections/family_section.dart' show familyText;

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
  const ScoreSheetView({super.key, required this.book, required this.names, required this.usual});

  @override
  ConsumerState<ScoreSheetView> createState() => _ScoreSheetViewState();
}

class _ScoreSheetViewState extends ConsumerState<ScoreSheetView> {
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
  late final _names = [...widget.names];
  late final _chosen = [for (final n in widget.names) if (widget.usual.contains(n)) n];
  final _other = TextEditingController();

  // During the game.
  int _on = 0;
  int _place = 0;
  String _zone = 'routes';
  int _tiles = 1;
  int _shields = 0;
  bool _completed = true;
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
        child: Scaffold(
          appBar: AppBar(title: Text(widget.book.title), actions: [
            if (_game != null)
              IconButton(
                  icon: const Icon(Icons.delete_outline),
                  tooltip: _t('Abandonner le comptage', 'Give up counting'),
                  onPressed: _giveUp),
          ]),
          body: SafeArea(
            child: Column(children: [
              if (_step == _Step.points) _tabs(),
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
      );

  Widget _buttons() => switch (_step) {
        _Step.players => SizedBox(
            width: double.infinity,
            child: FilledButton(
                onPressed: _chosen.length >= _sheet.minPlayers && _chosen.length <= _sheet.maxPlayers ? _start : null,
                child: Text(_t('Commencer', 'Start')))),
        _Step.points => Row(children: [
            if (_g.players.length > 1) ...[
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
    _game = ScoreGame(_sheet, [for (final n in _chosen) PlayerScore(n)], europe: _europe, lowWins: _lowWins);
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
        const SizedBox(height: 12),
        Text(_t('Qui joue ?', 'Who plays?'), style: Theme.of(context).textTheme.titleMedium),
        Text(_sheet == ScoreSheet.naishi
            ? _t('Ce jeu se joue à 2.', 'This game is for 2 players.')
            : _t('Coche les joueurs dans l\'ordre du tour.', 'Tick the players in turn order.')),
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
                  Wrap(crossAxisAlignment: WrapCrossAlignment.center, spacing: 4, children: [
                    _number(id, label: _t('Valeur', 'Value')),
                    const Text('×'),
                    _stepper('$id*', 30, _t('étoiles, $fr', 'stars, $en'), icon: Icons.star_outline),
                  ]),
                  hint: id == 'hab' ? _t('Seulement le plus grand groupe', 'Only the largest group') : null,
                  points: _p[id] * _p['$id*']),
            _numberField('pierres', _t('Pierres restantes', 'Stones left'), _t('1 point chacune', '1 point each')),
            Text(_t('Valeur : un quartier bien placé compte 1 au premier niveau, 2 au deuxième, 3 au troisième.',
                'Value: a well placed district counts 1 on the first level, 2 on the second, 3 on the third.')),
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
        ScoreSheet.free => [
            for (var i = 0; i < _g.rounds; i++)
              _Field(
                  _t('Manche ${i + 1}', 'Round ${i + 1}'),
                  Row(mainAxisSize: MainAxisSize.min, children: [
                    IconButton(
                        // Number keyboards often have no minus sign.
                        icon: const Icon(Icons.exposure),
                        tooltip: _t('Changer le signe', 'Change the sign'),
                        onPressed: () => _change(() => _p.values['m$i'] = -_p['m$i'])),
                    _number('m$i'),
                  ])),
            OutlinedButton.icon(
                onPressed: () => _change(() => _p.values['m${_g.rounds}'] = 0),
                icon: const Icon(Icons.add),
                label: Text(_t('Ajouter une manche', 'Add a round'))),
          ],
      };

  Widget _number(String field, {String? label}) => _NumberInput(
        key: ValueKey('$_on $field'),
        value: _p[field],
        label: label,
        onChanged: (v) => _change(() => _p.values[field] = v),
      );

  Widget _numberField(String field, String title, [String? hint]) => _Field(title, _number(field), hint: hint);

  Widget _stepper(String field, int max, String label, {IconData? icon}) => _Stepper(
      value: _p[field], max: max, label: label, icon: icon, onChanged: (v) => _change(() => _p.values[field] = v));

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
      const SizedBox(height: 8),
      Text(_t('Zone partagée à égalité ? Ajoute les mêmes points à chaque joueur concerné.',
          'Shared zone? Add the same points to each player.')),
      if (_g.moves.isNotEmpty) ...[
        const SizedBox(height: 12),
        Row(children: [
          Expanded(
              child: Text(_t('Derniers points', 'Last points'), style: Theme.of(context).textTheme.titleMedium)),
          TextButton.icon(
              onPressed: () => _change(_g.undoMove),
              icon: const Icon(Icons.undo),
              label: Text(_t('Annuler', 'Undo'))),
        ]),
        for (final move in _g.moves.reversed.take(6))
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Text('${_g.players[move.player].name} : +${move.points} (${_zoneName(move.zone)})'),
          ),
      ],
    ];
  }

  String _zoneName(String id) {
    final (_, fr, en) = ScoreGame.zones.firstWhere((z) => z.$1 == id);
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
                      (final card?, null) => name(card),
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
          if (card != null && card != NaishiCard.ninja && _place < 9) _place++;
        });

    final title = Theme.of(context).textTheme.titleMedium;
    return [
      Text(_t('Ligne', 'Line'), style: title),
      row(0),
      const SizedBox(height: 8),
      Text(_t('Main', 'Hand'), style: title),
      row(5),
      if (_p.cards[_place] == NaishiCard.ninja) ...[
        const SizedBox(height: 12),
        Text(_t('Le ninja copie', 'The ninja copies'), style: title),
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
      GridView(
        shrinkWrap: true,
        physics: const NeverScrollableScrollPhysics(),
        gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
            maxCrossAxisExtent: 110, mainAxisExtent: 48, mainAxisSpacing: 6, crossAxisSpacing: 6),
        children: [
          for (final card in NaishiCard.values) tile(card, name(card), () => put(card)),
          tile(null, _t('Vider', 'Clear'), () => put(null)),
        ],
      ),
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
  final ValueChanged<int> onChanged;
  const _NumberInput({super.key, required this.value, required this.onChanged, this.label});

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
        width: 88,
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
  final IconData? icon;
  final ValueChanged<int> onChanged;
  const _Stepper(
      {required this.value, this.min = 0, required this.max, required this.label, this.icon, required this.onChanged});

  @override
  Widget build(BuildContext context) => Row(mainAxisSize: MainAxisSize.min, children: [
        IconButton(
            icon: const Icon(Icons.remove),
            tooltip: familyText(context, 'Moins, $label', 'Less, $label'),
            onPressed: value > min ? () => onChanged(value - 1) : null),
        ConstrainedBox(
            constraints: const BoxConstraints(minWidth: 28),
            child: Text('$value', textAlign: TextAlign.center, style: Theme.of(context).textTheme.titleMedium)),
        if (icon != null) Icon(icon, size: 18),
        IconButton(
            icon: const Icon(Icons.add),
            tooltip: familyText(context, 'Plus, $label', 'More, $label'),
            onPressed: value < max ? () => onChanged(value + 1) : null),
      ]);
}
