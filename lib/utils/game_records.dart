import '../services/family_library.dart';
import 'score_sheets.dart';
import 'text_fold.dart';

typedef BestScore = ({String name, int points});

/// How often a game was played, and its best score.
class GameRecord {
  final FamilyItem game;
  final int plays;

  /// Null while no play has readable scores.
  final BestScore? best;
  const GameRecord(this.game, this.plays, this.best);
}

typedef PlayerRecord = ({String name, int wins, int plays});

/// Who wins, and what is played the most, from the plays recorded.
class GameRecords {
  /// Most wins first.
  final List<PlayerRecord> players;

  /// Most played first.
  final List<GameRecord> games;
  const GameRecords(this.players, this.games);

  factory GameRecords.of(Iterable<GamePlay> plays, Iterable<FamilyItem> items) {
    final games = {for (final i in items) if (i.isGame) i.book.id: i};
    final byGame = <int, List<GamePlay>>{};
    final names = <String, String>{};
    final played = <String, int>{};
    final won = <String, int>{};
    for (final play in plays) {
      // Its game may be in the trash.
      if (!games.containsKey(play.bookId)) continue;
      byGame.putIfAbsent(play.bookId, () => []).add(play);
      for (final key in {for (final name in play.players) foldText(name)}) {
        names.putIfAbsent(key, () => play.players.firstWhere((n) => foldText(n) == key));
        played.update(key, (n) => n + 1, ifAbsent: () => 1);
        // Alone, there is nobody to beat.
        if (play.players.length > 1 && play.winners.any((w) => foldText(w) == key)) {
          won.update(key, (n) => n + 1, ifAbsent: () => 1);
        }
      }
    }
    return GameRecords(
      [for (final MapEntry(:key, value: name) in names.entries) (name: name, wins: won[key] ?? 0, plays: played[key]!)]
        ..sort((a, b) {
          final byWins = b.wins.compareTo(a.wins);
          if (byWins != 0) return byWins;
          // As many wins in fewer plays is better.
          final byPlays = a.wins == 0 ? b.plays.compareTo(a.plays) : a.plays.compareTo(b.plays);
          return byPlays != 0 ? byPlays : foldText(a.name).compareTo(foldText(b.name));
        }),
      [
        for (final MapEntry(key: id, value: list) in byGame.entries)
          GameRecord(games[id]!, list.length, _best(games[id]!.book.title, list)),
      ]..sort((a, b) {
          final byPlays = b.plays.compareTo(a.plays);
          return byPlays != 0 ? byPlays : foldText(a.game.book.title).compareTo(foldText(b.game.book.title));
        }),
    );
  }

  static final _score = RegExp(r'^(.+?)\s*:?\s+(-?\d+)$');

  /// The totals written by the score sheets in the note: "Ann 52, Bob 48".
  /// Anything else in a note is not a score.
  static List<BestScore> scoresOf(GamePlay play) => [
        for (final part in play.note.split(RegExp(r'[,;\n]')))
          if (_score.firstMatch(part.trim()) case final match?)
            for (final name in play.players)
              if (foldText(name) == foldText(match.group(1)!)) (name: name, points: int.parse(match.group(2)!)),
      ];

  static BestScore? _best(String title, List<GamePlay> plays) {
    final scores = [for (final p in plays) (p, scoresOf(p))];
    // When the rules do not say it, those who won do.
    final low = ScoreSheet.of(title).lowWins ?? _lowestWins(scores);
    BestScore? best;
    // The first one to reach it keeps the record: the latest play comes first.
    for (final score in scores.reversed.expand((s) => s.$2)) {
      if (best == null || (low ? score.points < best.points : score.points > best.points)) best = score;
    }
    return best;
  }

  static bool _lowestWins(List<(GamePlay, List<BestScore>)> plays) {
    var low = 0, high = 0;
    for (final (play, scores) in plays) {
      final sorted = [for (final s in scores) s.points]..sort();
      if (sorted.isEmpty || sorted.first == sorted.last) continue;
      for (final s in scores) {
        if (!play.winners.any((w) => foldText(w) == foldText(s.name))) continue;
        if (s.points == sorted.first) low++;
        if (s.points == sorted.last) high++;
      }
    }
    return low > high;
  }
}
