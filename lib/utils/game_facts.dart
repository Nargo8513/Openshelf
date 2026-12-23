import '../services/family_library.dart';
import 'game_draw.dart';

/// How a game is won. Nothing is said of the games where everybody plays for
/// themselves.
enum GameMode {
  coop('Collaboratif', 'Cooperative', 'Cooperative Game'),
  team('En équipe', 'In teams', 'Team-Based Game');

  final String fr, en;

  /// The mechanic of BoardGameGeek that says so.
  final String bgg;
  const GameMode(this.fr, this.en, this.bgg);
}

/// What a game is made of. Only the usual terms of BoardGameGeek, which has
/// hundreds of them. The names of these values are stored and shared.
enum GameKind {
  cards('Cartes', 'Cards', ['Card Game']),
  dice('Dés', 'Dice', ['Dice', 'Dice Rolling']),
  tiles('Tuiles', 'Tiles', ['Tile Placement']),
  workers('Placement d\'ouvriers', 'Worker placement',
      ['Worker Placement', 'Worker Placement with Dice Workers', 'Worker Placement, Different Worker Types']),
  auction('Enchères', 'Auction', ['Auction/Bidding', 'Auction / Bidding']),
  drafting('Draft', 'Drafting', ['Card Drafting', 'Closed Drafting', 'Open Drafting']),
  deck('Construction de deck', 'Deck building', ['Deck, Bag, and Pool Building', 'Deck / Pool Building', 'Deck Construction']),
  tricks('Plis', 'Trick-taking', ['Trick-taking']),
  area('Majorité', 'Area majority', ['Area Majority / Influence', 'Area Control / Area Influence']),
  network('Réseau', 'Network building', ['Network and Route Building', 'Route/Network Building']),
  bluff('Bluff', 'Bluffing', ['Bluffing']),
  deduction('Déduction', 'Deduction', ['Deduction']),
  memory('Mémoire', 'Memory', ['Memory']),
  dexterity('Adresse', 'Dexterity', ['Action / Dexterity']),
  speed('Rapidité', 'Speed', ['Real-time', 'Real-Time']),
  words('Mots', 'Words', ['Word Game']),
  quiz('Quiz', 'Trivia', ['Trivia']),
  party('Ambiance', 'Party', ['Party Game']),
  luck('Stop ou encore', 'Push your luck', ['Push Your Luck', 'Press Your Luck']),
  roll('Parcours', 'Roll and move', ['Roll / Spin and Move']),
  economy('Gestion', 'Economic', ['Economic']),
  puzzle('Casse-tête', 'Puzzle', ['Puzzle']),
  abstract('Stratégie abstraite', 'Abstract strategy', ['Abstract Strategy']),
  wargame('Wargame', 'Wargame', ['Wargame']);

  final String fr, en;
  final List<String> _bgg;
  const GameKind(this.fr, this.en, this._bgg);

  /// Those among the categories and mechanics of BoardGameGeek.
  static List<GameKind> among(Iterable<String> terms) {
    final known = {for (final t in terms) t.toLowerCase()};
    return [for (final k in values) if (k._bgg.any((t) => known.contains(t.toLowerCase()))) k];
  }

  /// A newer version of the app may have stored others.
  static List<GameKind> of(GameDetails game) {
    final names = (game.kinds ?? '').split(',');
    return [for (final k in values) if (names.contains(k.name)) k];
  }
}

/// The difficulty of BoardGameGeek, from 1 to 5, in three steps.
enum GameLevel {
  easy('Facile', 'Easy', 0, 2),
  medium('Moyen', 'Medium', 2, 3),
  hard('Difficile', 'Hard', 3, 6);

  final String fr, en;
  final double _from, _to;
  const GameLevel(this.fr, this.en, this._from, this._to);

  bool has(double weight) => weight >= _from && weight < _to;
}

/// What is asked of the games, in the list and before drawing one.
class GameFilter {
  final int? players;
  final int? minutes;
  final GameMode? mode;
  final GameLevel? level;

  /// Only those not played for a long time.
  final bool forgotten;
  const GameFilter({this.players, this.minutes, this.mode, this.level, this.forgotten = false});

  GameFilter withPlayers(int? value) =>
      GameFilter(players: value, minutes: minutes, mode: mode, level: level, forgotten: forgotten);
  GameFilter withMinutes(int? value) =>
      GameFilter(players: players, minutes: value, mode: mode, level: level, forgotten: forgotten);
  GameFilter withMode(GameMode? value) =>
      GameFilter(players: players, minutes: minutes, mode: value, level: level, forgotten: forgotten);
  GameFilter withLevel(GameLevel? value) =>
      GameFilter(players: players, minutes: minutes, mode: mode, level: value, forgotten: forgotten);
  GameFilter withForgotten(bool value) =>
      GameFilter(players: players, minutes: minutes, mode: mode, level: level, forgotten: value);

  /// A game that says nothing about what is asked cannot be judged.
  bool lacksDetails(FamilyItem item) =>
      GameDraw.lacksDetails(item, players: players, minutes: minutes) ||
      (mode != null && item.game.modes == null) ||
      (level != null && item.game.weight == null);

  /// Whether something is asked that a game may not say.
  bool get needsDetails => players != null || minutes != null || mode != null || level != null;

  /// [extensions] are those we have: they may allow more players.
  bool fits(FamilyItem item, {List<FamilyItem> extensions = const [], required DateTime now}) =>
      GameDraw.fits(item, players: players, minutes: minutes, extensions: extensions) &&
      (mode == null || (item.game.modes?.contains(mode!.name) ?? false)) &&
      (level == null || (item.game.weight != null && level!.has(item.game.weight!))) &&
      (!forgotten || isForgotten(item, extensions, now));

  /// At home, and without a known game in the last six months, nor with an
  /// expansion.
  static bool isForgotten(FamilyItem item, List<FamilyItem> extensions, DateTime now) {
    if (!item.isGame || item.extensionOf != null || item.place != ItemPlace.owned) return false;
    final limit = DateTime(now.year, now.month - 6, now.day);
    return ![item, ...extensions].any((i) =>
        (i.lastPlayed?.isAfter(limit) ?? false) || (i.readByMe && (i.book.finishedAt?.isAfter(limit) ?? false)));
  }
}
