import 'dart:math';

import '../services/family_library.dart';

/// Draws a board game at random among those that can be played now.
class GameDraw {
  final Random _random;
  final _seen = <int>{};
  GameDraw({Random? random}) : _random = random ?? Random();

  /// Games at hand: ours, not lent, or borrowed. With [home], those of
  /// another house are left out; a borrowed game is wherever we are.
  static List<FamilyItem> atHand(Iterable<FamilyItem> items, {String? home}) => [
        for (final i in items)
          if (i.isGame &&
              i.extensionOf == null &&
              (i.place == ItemPlace.borrowed ||
                  (i.place == ItemPlace.owned &&
                      (home == null || i.home == null || FamilyLibrary.sameLabel(i.home!, home)))))
            i,
      ];

  /// A game without the number of players or the time cannot be judged.
  /// An expansion we have may allow more players.
  static bool fits(FamilyItem item, {int? players, int? minutes, List<FamilyItem> extensions = const []}) {
    final time = item.game.minutes;
    return (players == null || item.game.playableBy(players) || extensionFor(players, extensions) != null) && (minutes == null || (time != null && time <= minutes));
  }

  static FamilyItem? extensionFor(int players, List<FamilyItem> extensions) =>
      extensions.where((e) => e.game.playableBy(players)).firstOrNull;

  static bool lacksDetails(FamilyItem item, {int? players, int? minutes}) =>
      (players != null && item.game.minPlayers == null && item.game.maxPlayers == null) ||
      (minutes != null && item.game.minutes == null);

  /// Every game comes out once before any comes back, and never twice in a
  /// row unless it is the only one.
  FamilyItem? next(List<FamilyItem> games, {FamilyItem? current}) {
    if (games.isEmpty) return null;
    var left = [for (final g in games) if (!_seen.contains(g.book.id)) g];
    if (left.isEmpty) {
      _seen.clear();
      left = [for (final g in games) if (games.length == 1 || g.book.id != current?.book.id) g];
    }
    final drawn = left[_random.nextInt(left.length)];
    _seen.add(drawn.book.id);
    return drawn;
  }
}
