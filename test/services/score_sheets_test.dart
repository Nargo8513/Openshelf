import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:openshelf/utils/score_sheets.dart';

void main() {
  int total(ScoreSheet sheet, Map<String, int> values, {bool europe = false}) {
    final player = PlayerScore('Ann', values: values);
    return ScoreGame(sheet, [player], europe: europe).total(player);
  }

  test('the title of a game chooses its sheet', () {
    expect(ScoreSheet.of('Les Aventuriers du Rail : Europe'), ScoreSheet.rail);
    expect(ScoreSheet.of('Ticket to Ride'), ScoreSheet.rail);
    expect(ScoreSheet.of('CARCASSONNE - Big Box'), ScoreSheet.carcassonne);
    expect(ScoreSheet.of('Akropolis'), ScoreSheet.akropolis);
    expect(ScoreSheet.of('Faraway'), ScoreSheet.faraway);
    expect(ScoreSheet.of('Naishi'), ScoreSheet.naishi);
    expect(ScoreSheet.of('Catane'), ScoreSheet.free);
  });

  test('Akropolis: value times stars, plus the stones', () {
    expect(total(ScoreSheet.akropolis, {'hab': 9, 'hab*': 3, 'jar': 4, 'jar*': 2, 'tem': 5, 'pierres': 6}), 41);
  });

  test('Ticket to Ride: routes, tickets, longest route, and stations in Europe', () {
    final values = {'r1': 1, 'r2': 2, 'r3': 1, 'r4': 1, 'r5': 1, 'r6': 1, 'r8': 1, 'ok': 30, 'ko': 8, 'long': 1, 'gares': 2};
    // 1 + 4 + 4 + 7 + 10 + 15 = 41 on the routes.
    expect(total(ScoreSheet.rail, values), 41 + 30 - 8 + 10);
    expect(total(ScoreSheet.rail, values, europe: true), 41 + 21 + 30 - 8 + 10 + 8);
  });

  test('Carcassonne: points are added during the game, and can be taken back', () {
    expect(carcassonnePoints('villes', 4, shields: 1), 10);
    expect(carcassonnePoints('villes', 4, shields: 1, completed: false), 5);
    expect(carcassonnePoints('pres', 3), 9);
    expect(carcassonnePoints('abbayes', 9), 9);
    final game = ScoreGame(ScoreSheet.carcassonne, [PlayerScore('Ann'), PlayerScore('Bob')])
      ..addMove((player: 0, zone: 'villes', points: 10))
      ..addMove((player: 1, zone: 'routes', points: 4))
      ..addMove((player: 0, zone: 'villes', points: 6));
    expect(game.summary, 'Ann 16, Bob 4');
    game.undoMove();
    expect(game.summary, 'Ann 10, Bob 4');
  });

  test('Naishi: every card', () {
    int of(List<NaishiCard?> cards, NaishiCard card, [Map<int, NaishiCard> copies = const {}]) =>
        naishiPoints([...cards, for (var i = cards.length; i < 10; i++) null], copies)[card]!;
    const c = NaishiCard.values;
    final [mountain, naishi, counselor, fort, sentinel, torii, monk, rice, banner, rider, ronin, ninja] = c;

    expect([of([mountain], mountain), of([mountain, mountain], mountain)], [5, -5]);
    expect(of([null, null, naishi, null, null, null, null, naishi], naishi), 20);
    expect(of([null, counselor, naishi], counselor), 8);
    expect(of([fort, fort, null, null, fort], fort), 12);
    expect(of([fort, sentinel], sentinel), 7);
    expect(of([sentinel, sentinel], sentinel), 0);
    expect([1, 2, 3].map((n) => of(List.filled(n, torii), torii)), [-5, 0, 30]);
    expect(of([torii, null, null, null, null, monk], monk), 7);
    // Three together, and one alone.
    expect(of([rice, rice, null, null, rice, rice], rice), 20);
    // The end of the line does not touch the start of the hand.
    expect(of([null, null, null, null, rice, rice], rice), 0);
    expect(of([banner, banner, null, null, null, banner], banner), 8);
    expect(of([banner, null, null, null, null, rider, rider], rider), 16);
    expect(of([naishi, counselor, fort, sentinel, torii, monk, rice, banner, rider, ronin], ronin), 45);
    expect(of([mountain, counselor, fort, sentinel, torii, monk, rice, banner, rider, ronin], ronin), 15);
    expect(of([null, null, ninja], naishi, {2: naishi}), 12);
  });

  test('equal totals share a rank, and the lowest total can win', () {
    PlayerScore p(String name, List<int> rounds) =>
        PlayerScore(name, values: {for (final (i, v) in rounds.indexed) 'm$i': v});
    final players = [p('Ann', [5, -2]), p('Bob', [1, 6]), p('Cid', [3]), p('Dan', [0, 1])];
    final high = ScoreGame(ScoreSheet.free, players);
    expect([for (final r in high.ranking) (r.player.name, r.total, r.rank)],
        [('Bob', 7, 1), ('Ann', 3, 2), ('Cid', 3, 2), ('Dan', 1, 4)]);
    expect(ScoreGame(ScoreSheet.free, players, lowWins: true).ranking.first.player.name, 'Dan');
    expect(high.rounds, 2);
  });

  test('a game being counted is kept as it is', () {
    final game = ScoreGame(
        ScoreSheet.naishi,
        [
          PlayerScore('Ann', cards: [NaishiCard.ninja, for (var i = 1; i < 10; i++) NaishiCard.rice], copies: {0: NaishiCard.monk}),
          PlayerScore('Bob', values: {'m0': -4}),
        ],
        europe: true,
        lowWins: true,
        moves: [(player: 1, zone: 'routes', points: 3)]);
    final back = ScoreGame.fromJson((jsonDecode(jsonEncode(game.toJson())) as Map).cast());
    expect(back.toJson(), game.toJson());
    expect(back.moves, game.moves);
    expect(back.total(back.players.first), game.total(game.players.first));
  });
}
