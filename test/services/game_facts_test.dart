import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:openshelf/services/bgg_service.dart';
import 'package:openshelf/services/database.dart';
import 'package:openshelf/services/family_library.dart';
import 'package:openshelf/utils/book_draw.dart';
import 'package:openshelf/utils/game_facts.dart';
import 'package:openshelf/utils/game_records.dart';

void main() {
  late AppDatabase db;
  late FamilyLibrary library;
  final today = DateTime(2026, 12, 23);

  setUp(() {
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
    db = AppDatabase(NativeDatabase.memory());
    library = FamilyLibrary(db);
  });
  tearDown(() => db.close());

  Future<int> add(String title, {ReadingStatus status = ReadingStatus.wantToRead}) =>
      db.bookDao.insertBook(BooksCompanion.insert(title: title, author: 'A', status: status));
  Future<int> game(String title, [GameDetails details = const GameDetails()]) async {
    final id = await add(title);
    await library.addCategory(id, FamilyLibrary.gameCategory);
    await library.setGame(id, details);
    return id;
  }

  test('BoardGameGeek: way of playing, difficulty, best number, kinds and expansions', () {
    const votes = '<results numplayers="2"><result value="Best" numvotes="10" /><result value="Recommended" numvotes="60" />'
        '<result value="Not Recommended" numvotes="5" /></results>'
        '<results numplayers="4"><result value="Best" numvotes="80" /><result value="Recommended" numvotes="20" />'
        '<result value="Not Recommended" numvotes="1" /></results>'
        '<results numplayers="4+"><result value="Best" numvotes="99" /></results>';
    final found = BggService.parseThings('<items><item type="boardgame" id="30549">'
        '<name type="primary" value="Pandemic" /><name type="alternate" value="Pandémie" />'
        // Newer answers have a summary, before or after the votes.
        '<poll-summary name="suggested_numplayers" title="x"><result name="bestwith" value="Best with 9 players" /></poll-summary>'
        '<poll name="suggested_numplayers" title="x" totalvotes="100">$votes</poll>'
        '<minage value="8" />'
        '<link type="boardgamecategory" id="1" value="Card Game" />'
        '<link type="boardgamemechanic" id="2" value="Cooperative Game" />'
        '<link type="boardgamemechanic" id="3" value="Something new" />'
        '<link type="boardgameexpansion" id="4" value="On the Brink" />'
        '<link type="boardgameexpansion" id="5" value="The base game" inbound="true" />'
        '<statistics><ratings><averageweight value="2.3974" /></ratings></statistics></item></items>')[30549]!;
    expect(found.details,
        const GameDetails(age: 8, modes: {'coop'}, weight: 2.4, best: '4', kinds: 'cards', bggId: 30549));
    expect(found.expansions, {4: 'On the Brink'});
    expect(found.names, ['Pandemic', 'Pandémie']);

    // Nothing said: left open, and never "each for themselves".
    final silent = BggService.parseThings('<items><item type="boardgame" id="7"><averageweight value="0" />'
        '<poll name="suggested_numplayers" title="x" totalvotes="2">$votes</poll></item></items>')[7]!;
    expect(silent.details, const GameDetails(bggId: 7));
  });

  test('games are filtered by way of playing, difficulty and last play', () async {
    final coop = await game('Pandemic', const GameDetails(modes: {'coop'}, weight: 2.4));
    final hard = await game('Lourd', const GameDetails(weight: 3));
    final unknown = await game('Inconnu');
    final extension = await game('Extension');
    await library.setExtensionOf(extension, 'Lourd');
    Future<void> play(int id, DateTime at) => library.addPlay(id, id: '$id $at', at: at);
    await play(coop, DateTime(2026, 6, 22));
    Future<Set<int>> fitting(GameFilter filter) async {
      final data = await library.load();
      return {
        for (final i in data.items)
          if (filter.fits(i, extensions: data.extensionsOf(i), now: today)) i.book.id,
      };
    }

    expect(await fitting(const GameFilter(mode: GameMode.coop)), {coop});
    expect(await fitting(const GameFilter(level: GameLevel.medium)), {coop});
    expect(await fitting(const GameFilter(level: GameLevel.hard)), {hard});
    expect(await fitting(const GameFilter(forgotten: true)), {coop, hard, unknown});
    // Recently, or with an expansion.
    await play(coop, DateTime(2026, 6, 24));
    await play(extension, DateTime(2026, 12, 1));
    expect(await fitting(const GameFilter(forgotten: true)), {unknown});
    await library.removePlay('$coop ${DateTime(2026, 6, 24)}');
    expect(await fitting(const GameFilter(forgotten: true)), {coop, unknown});
  });

  test('wins, most played games and best scores', () async {
    final high = await game('Akropolis');
    final low = await game('Skyjo');
    final own = await game('Uno');
    final gone = await game('Supprimé');
    var n = 0;
    Future<void> play(int id, List<String> players, List<String> winners, String note) =>
        library.addPlay(id, id: '${n++}', at: DateTime(2026, 1, n), players: players, winners: winners, note: note);
    await play(high, ['Ann', 'Bob'], ['Bob'], 'Bob 120, Ann 90');
    await play(high, ['ann', 'Bob'], ['ann'], 'ann 121, Bob 90');
    await play(high, ['Ann'], ['Ann'], 'belle partie, 300');
    await play(low, ['Ann', 'Bob'], ['Bob'], 'Bob -3, Ann 40');
    // Only the winner tells that the lowest wins.
    await play(own, ['Ann', 'Bob'], ['Bob'], 'Bob 5, Ann 60');
    await play(gone, ['Zoé', 'Bob'], ['Zoé'], '');
    await db.bookDao.deleteBook(gone, pruneEnabled: false);
    final records = GameRecords.of(await library.plays(), (await library.load()).items);
    expect(records.players.map((p) => (p.name.toLowerCase(), p.wins, p.plays)), [('bob', 3, 4), ('ann', 1, 5)]);
    expect(records.games.map((r) => (r.game.book.title, r.plays, r.best?.name, r.best?.points)),
        [('Akropolis', 3, 'ann', 121), ('Skyjo', 1, 'Bob', -3), ('Uno', 1, 'Bob', 5)]);
  });

  test('only books at hand and not read are drawn, and the next volume of a series', () async {
    Future<int> volume(String series, int number, {ReadingStatus status = ReadingStatus.wantToRead}) async {
      final id = await add('$series $number', status: status);
      await library.setSeriesOf(series, {id: number});
      return id;
    }

    final single = await add('Seul');
    await add('Lu', status: ReadingStatus.read);
    await library.addWish(await add('Envie'));
    await library.lend(await add('Prêté'), person: 'Marc');
    await game('Jeu');
    await volume('Cycle', 1, status: ReadingStatus.read);
    await volume('Cycle', 3);
    final next = await volume('Cycle', 2);
    await volume('En cours', 1, status: ReadingStatus.reading);
    await volume('En cours', 2);
    final away = await add('Ailleurs');
    await library.setHome(away, 'Chez maman');
    final data = await library.load();
    expect({for (final i in BookDraw.atHand(data)) i.book.id}, {single, next, away});
    expect({for (final i in BookDraw.atHand(data, home: FamilyLibrary.mainHome)) i.book.id}, {single, next});
  });
}
