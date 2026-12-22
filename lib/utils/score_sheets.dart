import 'dart:math' as math;

import 'text_fold.dart';

/// Points of the board games we play. No widgets here, so that every rule can
/// be tested on its own.
enum ScoreSheet {
  akropolis('Akropolis', ['akropolis'], 'Le plus de pierres restantes gagne.', 'Most stones left wins.'),
  carcassonne('Carcassonne', ['carcassonne'], 'La victoire est partagée.', 'The victory is shared.'),
  rail(
      'Les Aventuriers du Rail',
      ['aventuriers du rail', 'ticket to ride'],
      'Le plus de destinations réussies gagne, puis (Europe) le moins de gares posées, puis le chemin le plus long.',
      'Most completed tickets wins, then (Europe) fewest stations built, then the longest route.'),
  faraway('Faraway', ['faraway'], 'La plus petite somme des durées d\'exploration gagne.',
      'The lowest sum of exploration durations wins.'),
  naishi('Naishi', ['naishi'], 'Le plus de types de cartes différents gagne.', 'Most different kinds of cards wins.'),
  free('Points par manche', [], 'Regardez la règle du jeu.', 'See the rules of the game.');

  final String label;
  final List<String> _titles;
  final String tieFr, tieEn;
  const ScoreSheet(this.label, this._titles, this.tieFr, this.tieEn);

  /// The sheet for a game, from its title. Any other game counts by rounds.
  static ScoreSheet of(String title) {
    final folded = foldText(title);
    return values.firstWhere((s) => s._titles.any(folded.contains), orElse: () => free);
  }

  int get minPlayers => this == free ? 1 : 2;
  int get maxPlayers => this == naishi ? 2 : 10;
}

/// One row of the result.
typedef ScoreLine = ({String fr, String en, int points});

class PlayerScore {
  final String name;

  /// What was typed, by field.
  final Map<String, int> values;

  /// Naishi: ten places, 0 to 4 on the line and 5 to 9 in the hand.
  final List<NaishiCard?> cards;

  /// Naishi: what the ninja at a place copies.
  final Map<int, NaishiCard> copies;

  PlayerScore(this.name, {Map<String, int>? values, List<NaishiCard?>? cards, Map<int, NaishiCard>? copies})
      : values = values ?? {},
        cards = cards ?? List.filled(10, null),
        copies = copies ?? {};

  int operator [](String field) => values[field] ?? 0;

  Map<String, Object?> toJson() => {
        'name': name,
        'values': values,
        'cards': [for (final c in cards) c?.name],
        'copies': {for (final MapEntry(:key, :value) in copies.entries) '$key': value.name},
      };

  factory PlayerScore.fromJson(Map<String, Object?> json) => PlayerScore(
        json['name'] as String,
        values: (json['values'] as Map).cast<String, int>(),
        cards: [for (final c in json['cards'] as List) c == null ? null : NaishiCard.values.byName(c as String)],
        copies: {
          for (final MapEntry(:key, :value) in (json['copies'] as Map).entries)
            int.parse(key as String): NaishiCard.values.byName(value as String),
        },
      );
}

/// Points added during a game of Carcassonne, to take back a mistake.
typedef ScoreMove = ({int player, String zone, int points});

/// A game being counted.
class ScoreGame {
  final ScoreSheet sheet;

  /// Ticket to Ride: the map of Europe has stations and longer routes.
  final bool europe;

  /// Counting by rounds: the lowest total wins.
  final bool lowWins;
  final List<PlayerScore> players;
  final List<ScoreMove> moves;

  ScoreGame(this.sheet, this.players, {this.europe = false, this.lowWins = false, List<ScoreMove>? moves})
      : moves = moves ?? [];

  static const quarters = [
    ('hab', 'Habitations', 'Houses'),
    ('mar', 'Marchés', 'Markets'),
    ('cas', 'Casernes', 'Barracks'),
    ('tem', 'Temples', 'Temples'),
    ('jar', 'Jardins', 'Gardens'),
  ];

  static const zones = [
    ('routes', 'Routes', 'Roads'),
    ('villes', 'Villes', 'Cities'),
    ('abbayes', 'Abbayes', 'Monasteries'),
    ('pres', 'Prés', 'Fields'),
    ('autre', 'Autre', 'Other'),
  ];

  static const _routes = [(1, 1), (2, 2), (3, 4), (4, 7), (5, 10), (6, 15), (8, 21)];

  /// Length and points of the routes of this map.
  List<(int, int)> get routes => [for (final r in _routes) if (r.$1 < 8 || europe) r];

  int wagons(PlayerScore p) => routes.fold(0, (sum, r) => sum + r.$1 * p['r${r.$1}']);

  /// Rounds already open, at least one.
  int get rounds {
    var last = 0;
    for (final field in players.expand((p) => p.values.keys)) {
      if (field.startsWith('m')) last = math.max(last, int.tryParse(field.substring(1)) ?? 0);
    }
    return last + 1;
  }

  List<ScoreLine> lines(PlayerScore p) => switch (sheet) {
        ScoreSheet.akropolis => [
            for (final (id, fr, en) in quarters) (fr: fr, en: en, points: p[id] * p['$id*']),
            (fr: 'Pierres', en: 'Stones', points: p['pierres']),
          ],
        ScoreSheet.carcassonne => [for (final (id, fr, en) in zones) (fr: fr, en: en, points: p[id])],
        ScoreSheet.rail => [
            (fr: 'Routes', en: 'Routes', points: routes.fold(0, (sum, r) => sum + r.$2 * p['r${r.$1}'])),
            (fr: 'Destinations réussies', en: 'Completed tickets', points: p['ok']),
            (fr: 'Destinations ratées', en: 'Failed tickets', points: -p['ko'].abs()),
            (fr: 'Chemin le plus long', en: 'Longest route', points: 10 * p['long']),
            if (europe) (fr: 'Gares en réserve', en: 'Stations left', points: 4 * p['gares']),
          ],
        ScoreSheet.faraway => [
            for (var i = 8; i > 0; i--) (fr: 'Région $i', en: 'Region $i', points: p['c$i']),
            (fr: 'Sanctuaires', en: 'Sanctuaries', points: p['sanct']),
          ],
        ScoreSheet.naishi => [
            for (final MapEntry(key: card, value: points) in naishiPoints(p.cards, p.copies).entries)
              if (points != 0 || p.cards.contains(card)) (fr: card.fr, en: card.en, points: points),
          ],
        ScoreSheet.free => [
            for (var i = 0; i < rounds; i++) (fr: 'Manche ${i + 1}', en: 'Round ${i + 1}', points: p['m$i']),
          ],
      };

  int total(PlayerScore p) => lines(p).fold(0, (sum, line) => sum + line.points);

  /// Best first. Equal totals share a rank: 1, 2, 2, 4.
  List<({PlayerScore player, int total, int rank})> get ranking {
    final sorted = [for (final (i, p) in players.indexed) (i, p, total(p))]..sort((a, b) {
        final byTotal = lowWins ? a.$3.compareTo(b.$3) : b.$3.compareTo(a.$3);
        return byTotal != 0 ? byTotal : a.$1.compareTo(b.$1);
      });
    return [
      for (final (_, player, total) in sorted)
        (player: player, total: total, rank: sorted.indexWhere((other) => other.$3 == total) + 1),
    ];
  }

  /// "Ann 52, Bob 48", kept in the note of the play: the other phone shows it
  /// whatever its version.
  String get summary => [for (final r in ranking) '${r.player.name} ${r.total}'].join(', ');

  void addMove(ScoreMove move) {
    moves.add(move);
    players[move.player].values.update(move.zone, (v) => v + move.points, ifAbsent: () => move.points);
  }

  void undoMove() {
    final move = moves.removeLast();
    players[move.player].values.update(move.zone, (v) => v - move.points);
  }

  Map<String, Object?> toJson() => {
        'sheet': sheet.name,
        'europe': europe,
        'lowWins': lowWins,
        'players': [for (final p in players) p.toJson()],
        'moves': [for (final m in moves) [m.player, m.zone, m.points]],
      };

  factory ScoreGame.fromJson(Map<String, Object?> json) => ScoreGame(
        ScoreSheet.values.firstWhere((s) => s.name == json['sheet']),
        [for (final p in json['players'] as List) PlayerScore.fromJson((p as Map).cast())],
        europe: json['europe'] as bool,
        lowWins: json['lowWins'] as bool,
        moves: [
          for (final m in (json['moves'] as List).cast<List>())
            (player: m[0] as int, zone: m[1] as String, points: m[2] as int),
        ],
      );
}

/// Points of one zone of Carcassonne. [tiles] is the number of completed
/// cities for a field, and plain points for anything else.
int carcassonnePoints(String zone, int tiles, {int shields = 0, bool completed = true}) => switch (zone) {
      'villes' => (tiles + shields) * (completed ? 2 : 1),
      'pres' => 3 * tiles,
      _ => tiles,
    };

enum NaishiCard {
  mountain('Montagne', 'Mountain', 0xFFF3F1EC, false),
  naishi('Naishi', 'Naishi', 0xFFE983AD, true),
  counselor('Conseiller', 'Counselor', 0xFF7C4FA3, true),
  fort('Fortin', 'Fort', 0xFF7A5230, false),
  sentinel('Sentinelle', 'Sentinel', 0xFF3F8F4F, true),
  torii('Torii', 'Torii', 0xFFC9382E, false),
  monk('Moine', 'Monk', 0xFFEA8A2F, true),
  rice('Rizière', 'Rice field', 0xFFF2CF4A, false),
  banner('Étendard', 'Banner', 0xFF8FD3EA, false),
  rider('Cavalier', 'Rider', 0xFF2D5EA8, true),
  ronin('Ronin', 'Ronin', 0xFF2FA79B, true),
  ninja('Ninja', 'Ninja', 0xFF1D1D22, false);

  final String fr, en;
  final int color;

  /// Somebody a ninja can copy.
  final bool person;
  const NaishiCard(this.fr, this.en, this.color, this.person);
}

Iterable<int> _beside(int i) => [if (i % 5 > 0) i - 1, if (i % 5 < 4) i + 1, (i + 5) % 10];

Map<NaishiCard, int> naishiPoints(List<NaishiCard?> cards, Map<int, NaishiCard> copies) {
  final grid = [for (final (i, c) in cards.indexed) c == NaishiCard.ninja ? copies[i] ?? c : c];
  List<int> at(NaishiCard card) => [for (var i = 0; i < 10; i++) if (grid[i] == card) i];
  int around(int i, NaishiCard card) => _beside(i).where((j) => grid[j] == card).length;
  int sum(NaishiCard card, int Function(int i) points) => at(card).fold(0, (sum, i) => sum + points(i));

  var rice = 0;
  final seen = <int>{};
  for (final start in at(NaishiCard.rice)) {
    if (!seen.add(start)) continue;
    final todo = [start];
    var size = 0;
    while (todo.isNotEmpty) {
      size++;
      todo.addAll(_beside(todo.removeLast()).where((j) => grid[j] == NaishiCard.rice && seen.add(j)).toList());
    }
    rice += switch (size) { 1 => 0, 2 => 10, 3 => 20, _ => 30 };
  }
  // Mountains do not count as a kind, nor does the ninja itself.
  final kinds = {...cards.nonNulls}..removeAll([NaishiCard.mountain, NaishiCard.ninja]);
  return {
    NaishiCard.mountain: switch (at(NaishiCard.mountain).length) { 0 => 0, 1 => 5, _ => -5 },
    NaishiCard.naishi: sum(NaishiCard.naishi, (i) => switch (i) { 2 => 12, 7 => 8, _ => 0 }),
    NaishiCard.counselor:
        sum(NaishiCard.counselor, (i) => const [2, 4, 3, 4, 2][i % 5] + 4 * around(i, NaishiCard.naishi)),
    NaishiCard.fort: sum(NaishiCard.fort, (i) => i % 5 == 0 || i % 5 == 4 ? 6 : 0),
    NaishiCard.sentinel: sum(NaishiCard.sentinel,
        (i) => (around(i, NaishiCard.sentinel) > 0 ? 0 : 3) + 4 * around(i, NaishiCard.fort)),
    NaishiCard.torii: switch (at(NaishiCard.torii).length) { 0 || 2 => 0, 1 => -5, _ => 30 },
    NaishiCard.monk: sum(NaishiCard.monk, (i) => (i > 4 ? 5 : 0) + 2 * around(i, NaishiCard.torii)),
    NaishiCard.rice: rice,
    NaishiCard.banner: switch (at(NaishiCard.banner).where((i) => i < 5).length) { 0 => 0, 1 => 3, _ => 8 },
    NaishiCard.rider: sum(NaishiCard.rider, (i) => i < 5 ? 0 : grid[i - 5] == NaishiCard.banner ? 13 : 3),
    NaishiCard.ronin:
        at(NaishiCard.ronin).length * switch (kinds.length) { >= 10 => 45, 9 => 15, 8 => 8, _ => 0 },
  };
}
