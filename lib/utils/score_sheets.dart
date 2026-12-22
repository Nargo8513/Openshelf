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
  faraway('Faraway', ['faraway'], 'La région avec la plus petite durée d\'exploration gagne.',
      'The region with the shortest exploration duration wins.'),
  naishi('Naishi', ['naishi'], 'Le plus de types de cartes différents gagne.', 'Most different kinds of cards wins.'),
  tarot('Tarot', ['tarot'], 'La victoire est partagée.', 'The victory is shared.'),
  rummikub('Rummikub', ['rummikub'], 'La victoire est partagée.', 'The victory is shared.'),
  skyjo('Skyjo', ['skyjo'], 'La victoire est partagée.', 'The victory is shared.', lowWins: true, limit: 100),
  flip7('Flip 7', ['flip 7'], 'Les joueurs à égalité jouent une manche de plus.', 'Tied players play one more round.',
      lowWins: false, limit: 200),
  sixTakes('6 qui prend', ['6 qui prend', '6 qui surprend', '6 nimmt'], 'La victoire est partagée.',
      'The victory is shared.', lowWins: true, limit: 66),
  dekal('Dékal', ['dekal'], 'Le moins de cartes restantes dans la grille gagne.',
      'Fewest cards left in the grid wins.', lowWins: true, limit: 100),
  free('Points par manche', [], 'Regardez la règle du jeu.', 'See the rules of the game.');

  final String label;
  final List<String> _titles;
  final String tieFr, tieEn;

  /// Who wins, when the rules of the game say so. Otherwise the players choose.
  final bool? lowWins;

  /// Total that ends the game, by the rules.
  final int? limit;
  const ScoreSheet(this.label, this._titles, this.tieFr, this.tieEn, {this.lowWins, this.limit});

  /// The sheet for a game, from its title. Any other game counts by rounds.
  static ScoreSheet of(String title) {
    final folded = foldText(title);
    return values.firstWhere((s) => s._titles.any(folded.contains), orElse: () => free);
  }

  int get minPlayers => switch (this) { free => 1, tarot => 3, _ => 2 };
  int get maxPlayers => switch (this) { naishi => 2, tarot => 5, _ => 18 };

  /// Whether a total can end the game.
  bool get hasLimit => limit != null || this == free;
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

/// Points added during the game, to take back a mistake.
typedef ScoreMove = ({int player, String zone, int points});

/// A game being counted.
class ScoreGame {
  final ScoreSheet sheet;

  /// Ticket to Ride: the map of Europe has stations and longer routes.
  final bool europe;

  /// Naishi with the Legends and Travellers, or Carcassonne with The Tower and
  /// The Princess & the Dragon.
  final bool extension;

  final bool _lowWins;

  /// Total that ends this game, 0 without any.
  final int limit;
  final List<PlayerScore> players;
  final List<ScoreMove> moves;

  ScoreGame(this.sheet, this.players,
      {this.europe = false, this.extension = false, bool lowWins = false, int? limit, List<ScoreMove>? moves})
      : _lowWins = lowWins,
        limit = limit ?? sheet.limit ?? 0,
        moves = moves ?? [];

  /// Counting by rounds: the lowest total wins.
  bool get lowWins => sheet.lowWins ?? _lowWins;

  /// Somebody reached the total that ends the game.
  bool get over => limit > 0 && players.any((p) => total(p) >= limit);

  /// Those with the worst total once the game is over. Nobody when all are tied.
  List<PlayerScore> get losers {
    final sorted = ranking;
    if (!over || sorted.first.total == sorted.last.total) return const [];
    return [for (final r in sorted) if (r.total == sorted.last.total) r.player];
  }

  /// Tarot: a deal gives points to everybody.
  int get deals => moves.length ~/ players.length;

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

  /// The fairy of The Princess & the Dragon, and the prisoners of The Tower.
  static const extensionZones = [('fee', 'Fée', 'Fairy'), ('rancon', 'Rançons', 'Ransoms')];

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
        ScoreSheet.carcassonne => [
            for (final (id, fr, en) in [...zones, if (extension) ...extensionZones]) (fr: fr, en: en, points: p[id]),
          ],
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
            for (final MapEntry(key: card, value: points) in naishiPoints(p.cards, p.copies, ryokan: extension && p['ryokan'] > 0).entries)
              if (points != 0 || p.cards.contains(card)) (fr: card.fr, en: card.en, points: points),
            if (extension) (fr: 'Ryokan', en: 'Ryokan', points: p['ryokan']),
          ],
        ScoreSheet.tarot => [
            for (var i = 0; i < deals; i++) (fr: 'Donne ${i + 1}', en: 'Deal ${i + 1}', points: p['m$i']),
          ],
        ScoreSheet.rummikub => [
            for (var i = 0; i < rounds; i++) (fr: 'Manche ${i + 1}', en: 'Round ${i + 1}', points: _rummikub(p, i)),
          ],
        ScoreSheet.skyjo || ScoreSheet.flip7 || ScoreSheet.sixTakes || ScoreSheet.dekal || ScoreSheet.free => [
            for (var i = 0; i < rounds; i++)
              // Skyjo: doubled for the one who ended the round without the lowest score.
              (fr: 'Manche ${i + 1}', en: 'Round ${i + 1}', points: p['m$i'] * (1 + p['d$i'])),
          ],
      };

  /// Fields have the tiles left on each rack. The lowest rack takes what the
  /// others have above it, also when the pool runs out before anybody is done.
  int _rummikub(PlayerScore p, int round) {
    final racks = [for (final other in players) other['m$round']];
    final lowest = racks.reduce(math.min);
    if (p['m$round'] > lowest) return lowest - p['m$round'];
    final gain = racks.fold(0, (sum, rack) => sum + rack - lowest);
    return gain ~/ racks.where((rack) => rack == lowest).length;
  }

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

  /// Carcassonne: buying back a prisoner costs 3 points, given to its keeper.
  void payRansom({required int from, required int to}) {
    addMove((player: from, zone: 'rancon', points: -3));
    addMove((player: to, zone: 'rancon', points: 3));
  }

  void undoMove() {
    // A ransom is paid and received at once.
    if (moves.last.zone == 'rancon') _undoOne();
    _undoOne();
  }

  void _undoOne() {
    final move = moves.removeLast();
    players[move.player].values.update(move.zone, (v) => v - move.points);
  }

  void addDeal(TarotDeal deal) {
    final round = deals;
    for (final (i, points) in deal.points(players.length).indexed) {
      addMove((player: i, zone: 'm$round', points: points));
    }
  }

  void undoDeal() {
    for (var i = 0; i < players.length; i++) {
      _undoOne();
    }
  }

  Map<String, Object?> toJson() => {
        'sheet': sheet.name,
        'europe': europe,
        'extension': extension,
        'lowWins': _lowWins,
        'limit': limit,
        'players': [for (final p in players) p.toJson()],
        'moves': [for (final m in moves) [m.player, m.zone, m.points]],
      };

  factory ScoreGame.fromJson(Map<String, Object?> json) => ScoreGame(
        ScoreSheet.values.firstWhere((s) => s.name == json['sheet']),
        [for (final p in json['players'] as List) PlayerScore.fromJson((p as Map).cast())],
        europe: json['europe'] as bool,
        extension: json['extension'] == true,
        lowWins: json['lowWins'] as bool,
        limit: json['limit'] as int?,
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

enum TarotContract {
  take('Prise', 'Take', 1),
  guard('Garde', 'Guard', 2),
  without('Garde sans', 'Guard without', 4),
  against('Garde contre', 'Guard against', 6);

  final String fr, en;
  final int times;
  const TarotContract(this.fr, this.en, this.times);
}

enum TarotSlam {
  none('Aucun', 'None', 0),
  announced('Annoncé, réussi', 'Announced, made', 400),
  silent('Non annoncé, réussi', 'Not announced, made', 200),
  failed('Annoncé, raté', 'Announced, failed', -200);

  final String fr, en;
  final int points;
  const TarotSlam(this.fr, this.en, this.points);
}

/// One deal of tarot, with the points of the French federation.
class TarotDeal {
  final int taker;

  /// With five players: who has the called card. Null when the taker is alone.
  final int? partner;
  final TarotContract contract;
  final int oudlers;
  final int won;

  /// Last trick won with the 1 of trumps, by the attack (1) or the defence (-1).
  final int petit;

  /// Trumps shown by anybody: 0 none, 1 single, 2 double, 3 triple.
  final int handful;
  final TarotSlam slam;
  const TarotDeal(
      {required this.taker,
      this.partner,
      required this.contract,
      required this.oudlers,
      required this.won,
      this.petit = 0,
      this.handful = 0,
      this.slam = TarotSlam.none});

  /// Above or below what the contract asks for.
  int get margin => won - const [56, 51, 41, 36][oudlers];

  /// What each defender pays, or gets when negative.
  int get stake {
    final sign = margin >= 0 ? 1 : -1;
    return sign * (25 + margin.abs()) * contract.times +
        10 * petit * contract.times +
        // A handful goes to the side that wins the deal.
        sign * const [0, 20, 30, 40][handful] +
        slam.points;
  }

  List<int> points(int players) {
    final ally = players == 5 && partner != taker ? partner : null;
    final defenders = players - (ally == null ? 1 : 2);
    return [
      for (var i = 0; i < players; i++)
        i == taker
            ? stake * (defenders - (ally == null ? 0 : 1))
            : i == ally
                ? stake
                : -stake,
    ];
  }
}

enum NaishiCard {
  mountain('Montagne', 'Mountain', 0xFFF3F1EC),
  naishi('Naishi', 'Naishi', 0xFFE983AD, person: true),
  counselor('Conseiller', 'Counselor', 0xFF7C4FA3, person: true),
  fort('Fortin', 'Fort', 0xFF7A5230),
  sentinel('Sentinelle', 'Sentinel', 0xFF3F8F4F, person: true),
  torii('Torii', 'Torii', 0xFFC9382E),
  monk('Moine', 'Monk', 0xFFEA8A2F, person: true),
  rice('Rizière', 'Rice field', 0xFFF2CF4A),
  banner('Étendard', 'Banner', 0xFF8FD3EA),
  rider('Cavalier', 'Rider', 0xFF2D5EA8, person: true),
  ronin('Ronin', 'Ronin', 0xFF2FA79B, person: true),
  ninja('Ninja', 'Ninja', 0xFF1D1D22),

  // Legends and Travellers.
  legendNaishi('Naishi légende', 'Legend Naishi', 0xFFE983AD, legendOf: naishi),
  legendCounselor('Conseiller légende', 'Legend Counselor', 0xFF7C4FA3, legendOf: counselor),
  legendSentinel('Sentinelle légende', 'Legend Sentinel', 0xFF3F8F4F, legendOf: sentinel),
  legendMonk('Moine légende', 'Legend Monk', 0xFFEA8A2F, legendOf: monk),
  legendRider('Cavalier légende', 'Legend Rider', 0xFF2D5EA8, legendOf: rider),
  legendRonin('Ronin légende', 'Legend Ronin', 0xFF2FA79B, legendOf: ronin),
  legendNinja('Ninja légende', 'Legend Ninja', 0xFF1D1D22, legendOf: ninja),
  traveler('Voyageur', 'Traveller', 0xFF9A9A94);

  final String fr, en;
  final int color;

  /// Somebody a ninja can copy: never a legend nor a traveller.
  final bool person;

  /// The card of the first box that this one replaces.
  final NaishiCard? legendOf;
  const NaishiCard(this.fr, this.en, this.color, {this.person = false, this.legendOf});

  bool get isNinja => this == ninja || this == legendNinja;
  bool get isExtension => legendOf != null || this == traveler;

  /// What the other cards see. The legendary monk is also a torii, and a
  /// traveller is nothing.
  Set<NaishiCard> get icons => switch (this) {
        legendMonk => const {monk, torii},
        traveler => const {},
        _ => {legendOf ?? this},
      };
}

Iterable<int> _beside(int i) => [if (i % 5 > 0) i - 1, if (i % 5 < 4) i + 1, (i + 5) % 10];

/// Points of a territory, by card. The points of the ryokan itself are not
/// here: with it, the territory only has one more kind of card.
Map<NaishiCard, int> naishiPoints(List<NaishiCard?> cards, Map<int, NaishiCard> copies, {bool ryokan = false}) {
  final grid = [for (final (i, c) in cards.indexed) c != null && c.isNinja ? copies[i] ?? c : c];
  final icons = [for (final c in grid) c?.icons ?? const <NaishiCard>{}];
  bool has(int i, NaishiCard icon) => icons[i].contains(icon);
  int count(NaishiCard icon) => icons.where((set) => set.contains(icon)).length;
  int around(int i, NaishiCard icon) => _beside(i).where((j) => has(j, icon)).length;
  List<int> at(NaishiCard card) => [for (var i = 0; i < 10; i++) if (grid[i] == card) i];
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
  // Mountains do not count as a kind, nor does the ninja itself. The legendary
  // ninja brings the kind it copied from the other player.
  final kinds = {
    for (final (i, c) in cards.indexed) ...?(c == NaishiCard.legendNinja ? grid[i] : c)?.icons,
  }..removeAll([NaishiCard.mountain, NaishiCard.ninja]);
  final kindCount = kinds.length + (ryokan ? 1 : 0);
  final largest = NaishiCard.values.map(count).reduce(math.max);

  return {
    NaishiCard.mountain: switch (count(NaishiCard.mountain)) { 0 => 0, 1 => 5, _ => -5 },
    NaishiCard.naishi: sum(NaishiCard.naishi, (i) => switch (i) { 2 => 12, 7 => 8, _ => 0 }),
    NaishiCard.counselor:
        sum(NaishiCard.counselor, (i) => const [2, 4, 3, 4, 2][i % 5] + 4 * around(i, NaishiCard.naishi)),
    NaishiCard.fort: sum(NaishiCard.fort, (i) => i % 5 == 0 || i % 5 == 4 ? 6 : 0),
    NaishiCard.sentinel: sum(NaishiCard.sentinel,
        (i) => (around(i, NaishiCard.sentinel) > 0 ? 0 : 3) + 4 * around(i, NaishiCard.fort)),
    NaishiCard.torii: switch (count(NaishiCard.torii)) { 0 || 2 => 0, 1 => -5, _ => 30 },
    NaishiCard.monk: sum(NaishiCard.monk, (i) => (i > 4 ? 5 : 0) + 2 * around(i, NaishiCard.torii)),
    NaishiCard.rice: rice,
    NaishiCard.banner: switch (at(NaishiCard.banner).where((i) => i < 5).length) { 0 => 0, 1 => 3, _ => 8 },
    NaishiCard.rider: sum(NaishiCard.rider, (i) => i < 5 ? 0 : grid[i - 5] == NaishiCard.banner ? 13 : 3),
    NaishiCard.ronin:
        at(NaishiCard.ronin).length * switch (kindCount) { >= 10 => 45, 9 => 15, 8 => 8, _ => 0 },
    NaishiCard.legendNaishi: sum(NaishiCard.legendNaishi, (i) => const [0, 2, 4, 7].contains(i) ? 10 : 0),
    NaishiCard.legendCounselor: sum(NaishiCard.legendCounselor,
        (i) => count(NaishiCard.naishi) > 0 ? 0 : 5 * count(NaishiCard.counselor)),
    NaishiCard.legendSentinel: sum(
        NaishiCard.legendSentinel,
        (i) =>
            (around(i, NaishiCard.sentinel) > 0 ? 0 : 5) +
            3 * [for (var j = i - i % 5; j < i - i % 5 + 5; j++) j]
                .where((j) => has(j, NaishiCard.rice) || has(j, NaishiCard.fort)).length),
    NaishiCard.legendMonk: sum(NaishiCard.legendMonk,
        (i) => 2 * _beside(i).where((j) => icons[j].any((icon) => icon.person || icon.isNinja)).length),
    // Forts, torii, rice fields and banners are in a hexagon, worth 4. The card
    // gives 4 more for a banner. The ryokan is beside the territory: it touches nobody.
    NaishiCard.legendRider: sum(
        NaishiCard.legendRider,
        (i) =>
            4 *
            (_beside(i)
                    .where((j) => const [NaishiCard.fort, NaishiCard.torii, NaishiCard.rice, NaishiCard.banner]
                        .any((card) => has(j, card)))
                    .length +
                around(i, NaishiCard.banner))),
    NaishiCard.legendRonin:
        at(NaishiCard.legendRonin).length * switch (largest) { >= 5 => 25, 4 => 15, 3 => 8, _ => 0 },
  };
}
