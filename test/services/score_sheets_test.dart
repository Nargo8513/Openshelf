import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:openshelf/utils/game_rules.dart';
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
    expect(ScoreSheet.of('6 qui Surprend'), ScoreSheet.sixTakes);
    expect(ScoreSheet.of('Dékal'), ScoreSheet.dekal);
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

    final more = ScoreGame(ScoreSheet.carcassonne, game.players, extension: true)
      ..addMove((player: 1, zone: 'fee', points: 3))
      ..payRansom(from: 0, to: 1);
    expect(more.summary, 'Bob 10, Ann 7');
    // Both sides of the ransom go together.
    more.undoMove();
    expect(more.summary, 'Ann 10, Bob 7');
  });

  test('Naishi: every card', () {
    int of(List<NaishiCard?> cards, NaishiCard card, [Map<int, NaishiCard> copies = const {}]) =>
        naishiPoints([...cards, for (var i = cards.length; i < 10; i++) null], copies)[card]!;
    const c = NaishiCard.values;
    final [mountain, naishi, counselor, fort, sentinel, torii, monk, rice, banner, rider, ronin, ninja, ...] = c;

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

  test('Naishi: Legends and Travellers', () {
    int of(List<NaishiCard?> cards, NaishiCard card, {Map<int, NaishiCard> copies = const {}, bool ryokan = false}) =>
        naishiPoints([...cards, for (var i = cards.length; i < 10; i++) null], copies, ryokan: ryokan)[card]!;
    const n = NaishiCard.naishi, c = NaishiCard.counselor, f = NaishiCard.fort, s = NaishiCard.sentinel;
    const t = NaishiCard.torii, m = NaishiCard.monk, r = NaishiCard.rice, b = NaishiCard.banner;
    const h = NaishiCard.rider, o = NaishiCard.ronin, traveler = NaishiCard.traveler;

    const naishi = NaishiCard.legendNaishi;
    expect([for (var i = 0; i < 10; i++) of([...List.filled(i, null), naishi], naishi)], [10, 0, 10, 0, 10, 0, 0, 10, 0, 0]);
    // The others see a legend as the card it replaces.
    expect(of([c, naishi], c), 6);
    const counselor = NaishiCard.legendCounselor;
    expect((of([counselor, c, c], counselor), of([counselor, c, n], counselor)), (15, 0));
    const sentinel = NaishiCard.legendSentinel;
    expect(of([sentinel, r, null, f, null, r], sentinel), 11);
    expect(of([sentinel, s, r], sentinel), 3);
    const monk = NaishiCard.legendMonk;
    expect(of([n, monk, traveler, null, null, null, m], monk), 4);
    // It is one more torii.
    expect((of([t, monk, t], t), of([t, monk], t), of([m, monk], m)), (30, 0, 2));
    const rider = NaishiCard.legendRider;
    // Fort and torii 4 each, banner 8.
    expect(of([f, rider, b, null, null, null, t], rider), 16);
    expect(of([NaishiCard.mountain, rider, n], rider), 0);
    expect(of([r, rider, n], rider), 4);
    const ronin = NaishiCard.legendRonin;
    expect([for (final k in [2, 3, 4, 5, 6]) of([ronin, ...List.filled(k, r)], ronin)], [0, 8, 15, 25, 25]);
    expect(of([ronin, ...List.filled(4, traveler)], ronin), 0);

    const ninja = NaishiCard.legendNinja;
    const seven = [c, f, s, t, r, b, o];
    expect(of([...seven, ninja], o), 0);
    // A character we do not have is one more kind, and so is the ryokan.
    expect(of([...seven, ninja], o, copies: {7: h}), 8);
    expect(of([...seven, ninja], o, copies: {7: h}, ryokan: true), 15);
    expect(of([...seven, traveler], o), 0);

    final ann = PlayerScore('Ann', values: {'ryokan': 7});
    expect(ScoreGame(ScoreSheet.naishi, [ann], extension: true).total(ann), 7);
    expect(ScoreGame(ScoreSheet.naishi, [ann]).total(ann), 0);
  });

  test('Tarot: the example of the French federation, and every number of players', () {
    // Guard, 49 with 2 oudlers, single handful, petit in the last trick.
    const deal = TarotDeal(
        taker: 1, contract: TarotContract.guard, oudlers: 2, won: 49, petit: 1, handful: 1);
    expect(deal.points(4), [-106, 318, -106, -106]);
    expect(deal.points(3), [-106, 212, -106]);
    expect(deal.points(5), [-106, 424, -106, -106, -106]);
    TarotDeal five({int won = 51, int petit = 0, int handful = 0, TarotSlam slam = TarotSlam.none}) => TarotDeal(
        taker: 0, partner: 2, contract: TarotContract.take, oudlers: 1, won: won, petit: petit, handful: handful, slam: slam);
    expect(five().points(5), [50, -25, 25, -25, -25]);
    // Down by 6: the handful goes to the defence, the petit to who has it.
    expect(five(won: 45, handful: 2, petit: 1).points(5).first, 2 * (-31 - 30 + 10));
    expect(five(won: 91, slam: TarotSlam.announced).stake, 65 + 400);

    final game = ScoreGame(ScoreSheet.tarot, [for (final n in ['Ann', 'Bob', 'Cid', 'Dan']) PlayerScore(n)])
      ..addDeal(deal)
      ..addDeal(const TarotDeal(taker: 0, contract: TarotContract.take, oudlers: 0, won: 50));
    expect([for (final p in game.players) game.total(p)], [-199, 349, -75, -75]);
    game.undoDeal();
    expect((game.deals, game.total(game.players[1])), (1, 318));
  });

  test('Rummikub, Skyjo, and the total that ends a game', () {
    PlayerScore p(String name, Map<String, int> values) => PlayerScore(name, values: values);
    final rummikub = ScoreGame(ScoreSheet.rummikub, [
      p('Ann', {'m0': 0, 'm1': 5}),
      p('Bob', {'m0': 12, 'm1': 8}),
      p('Cid', {'m0': 30, 'm1': 25}),
    ]);
    expect([for (final x in rummikub.players) [for (final l in rummikub.lines(x)) l.points]],
        [[42, 23], [-12, -3], [-30, -20]]);
    final skyjo = ScoreGame(ScoreSheet.skyjo, [p('Ann', {'m0': 40, 'd0': 1, 'm1': 19}), p('Bob', {'m0': 30})]);
    expect((skyjo.over, skyjo.summary), (false, 'Bob 30, Ann 99'));
    skyjo.players.first.values['m1'] = 20;
    expect(skyjo.over, isTrue);
    expect(skyjo.losers.single.name, 'Ann');
    // Another total, or none at all.
    final longer = ScoreGame(ScoreSheet.skyjo, skyjo.players, limit: 200);
    expect(longer.over, isFalse);
    expect(longer.losers, isEmpty);
    expect(ScoreGame(ScoreSheet.skyjo, skyjo.players, limit: 0).over, isFalse);
    expect(ScoreGame.fromJson(longer.toJson()).limit, 200);
    // Kept by the first version of the sheets.
    expect(ScoreGame.fromJson(skyjo.toJson()..remove('limit')).limit, 100);
    expect(ScoreGame(ScoreSheet.free, skyjo.players).over, isFalse);
    expect(ScoreGame(ScoreSheet.flip7, [p('Ann', {'m0': 200}), p('Bob', {'m0': 210})]).ranking.first.player.name, 'Bob');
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
        extension: true,
        lowWins: true,
        moves: [(player: 1, zone: 'routes', points: 3)]);
    final back = ScoreGame.fromJson((jsonDecode(jsonEncode(game.toJson())) as Map).cast());
    expect(back.toJson(), game.toJson());
    expect(back.moves, game.moves);
    expect(back.total(back.players.first), game.total(game.players.first));
  });

  test('every sheet has a reminder of the rules, in both languages, with safe links', () {
    for (final sheet in ScoreSheet.values) {
      final rules = GameRules.of(sheet);
      if (sheet == ScoreSheet.free) {
        expect(rules, isNull);
        continue;
      }
      expect(rules!.fr, hasLength(rules.en.length), reason: sheet.name);
      expect([for (final l in rules.links) Uri.parse(l.url).scheme], everyElement('https'), reason: sheet.name);
      expect(rules.links, isNotEmpty, reason: sheet.name);
    }
    expect(GameRules.searchUrl('Yōkaï no Mori & co'), isNot(contains('& co')));
  });
}
