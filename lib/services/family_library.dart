import 'dart:math';

import 'package:drift/drift.dart';

import '../utils/book_classes.dart';
import '../utils/text_fold.dart';
import 'database.dart';
import 'family_parcels.dart';

/// Where a book or game stands for the family.
enum ItemPlace { owned, lent, borrowed, returned, wish, gone }

/// What is printed on the box of a board game, and what BoardGameGeek adds.
class GameDetails {
  final int? minPlayers;
  final int? maxPlayers;
  final int? minutes;
  final int? age;

  /// Names of [GameMode]. Null while nobody said anything, empty once somebody
  /// took them off: they are then not filled in again.
  final Set<String>? modes;

  /// Difficulty, from 1 to 5.
  final double? weight;

  /// Best numbers of players by the votes, such as "3,4".
  final String? best;

  /// Names of [GameKind], separated by commas.
  final String? kinds;

  /// Its number on BoardGameGeek, once found there.
  final int? bggId;
  const GameDetails(
      {this.minPlayers, this.maxPlayers, this.minutes, this.age, this.modes, this.weight, this.best, this.kinds, this.bggId});

  bool get isEmpty => this == const GameDetails();

  /// Always written the same way, whatever was ticked first.
  String? get _modes => modes == null ? null : (modes!.toList()..sort()).join(',');

  Object get _all => (minPlayers, maxPlayers, minutes, age, _modes, weight, best, kinds, bggId);

  @override
  bool operator ==(Object other) => other is GameDetails && other._all == _all;

  @override
  int get hashCode => _all.hashCode;

  /// Keeps what is known and takes the rest from [other]. Both numbers of
  /// players go together.
  GameDetails completedBy(GameDetails other) {
    final players = minPlayers == null && maxPlayers == null;
    return GameDetails(
        minPlayers: players ? other.minPlayers : minPlayers,
        maxPlayers: players ? other.maxPlayers : maxPlayers,
        minutes: minutes ?? other.minutes,
        age: age ?? other.age,
        modes: modes ?? other.modes,
        weight: weight ?? other.weight,
        best: best ?? other.best,
        kinds: kinds ?? other.kinds,
        bggId: bggId ?? other.bggId);
  }

  /// The same as another game of BoardGameGeek, chosen by hand.
  GameDetails linkedTo(GameDetails other) => other.bggId == null
      ? this
      : GameDetails(
          minPlayers: minPlayers,
          maxPlayers: maxPlayers,
          minutes: minutes,
          age: age,
          modes: modes,
          weight: weight,
          best: other.best,
          kinds: other.kinds,
          bggId: other.bggId);

  bool playableBy(int players) {
    final low = minPlayers ?? maxPlayers;
    if (low == null) return false;
    return players >= low && players <= (maxPlayers ?? low);
  }
}

/// A book or game with everything the family screens need.
class FamilyItem {
  final Book book;
  final Set<String> categories;
  final ItemPlace place;

  /// Lender of a borrowed item, or borrower of a lent one.
  final String? person;
  final DateTime? since;
  final DateTime? due;

  /// Other members who have read or played it.
  final Set<String> readByOthers;

  /// Other members reading it now, and their page when they noted one.
  final Map<String, int?> readingByOthers;
  final GameDetails game;

  /// Read together with the others, whoever marked it.
  final bool together;

  /// Given to someone rather than sold, when it is gone.
  final bool given;

  /// Since when it waits in my reading pile, and who advised it.
  final DateTime? piledAt;
  final String? advisedBy;

  /// Members I advised it to.
  final Set<String> advisedTo;

  /// For a game, the last play recorded by anybody.
  final DateTime? lastPlayed;

  /// A present, hidden from the others until then.
  final ({DateTime at, bool teaser})? surprise;
  const FamilyItem(this.book, this.categories, this.place,
      {this.person,
      this.since,
      this.due,
      this.readByOthers = const {},
      this.readingByOthers = const {},
      this.game = const GameDetails(),
      this.together = false,
      this.given = false,
      this.piledAt,
      this.advisedBy,
      this.advisedTo = const {},
      this.lastPlayed,
      this.surprise});

  /// It leaves the pile once started or read.
  bool get inPile =>
      piledAt != null && !isGame && (book.status == ReadingStatus.wantToRead || book.status == ReadingStatus.paused);

  bool get isUnread =>
      !isGame &&
      !inPile &&
      book.status == ReadingStatus.wantToRead &&
      (place == ItemPlace.owned || place == ItemPlace.borrowed);

  /// The house where it is kept. An electronic book has none.
  String? get home => book.bookFormat == BookFormat.digital
      ? null
      : categories.where(FamilyLibrary.isHome).firstOrNull?.trim() ?? FamilyLibrary.mainHome;

  /// Added to the wish list by the weekly check of the series.
  bool get isNewVolume =>
      place == ItemPlace.wish && categories.any((c) => FamilyLibrary.sameLabel(c, FamilyLibrary.newVolumeCategory));

  /// Still ours, but we no longer want it.
  bool get forSale =>
      (place == ItemPlace.owned || place == ItemPlace.lent) &&
      categories.any((c) => FamilyLibrary.sameLabel(c, FamilyLibrary.saleCategory));

  /// Never leaves this phone.
  bool get isPrivate => categories.any((c) => FamilyLibrary.sameLabel(c, FamilyLibrary.privateCategory));

  bool get canBeLent => place == ItemPlace.owned && book.bookFormat != BookFormat.digital;

  bool get readByMe => book.status == ReadingStatus.read;

  bool get isGame => categories.any((c) => FamilyLibrary.sameLabel(c, FamilyLibrary.gameCategory));

  BookClass get classes => BookClass.of(categories);

  /// Ours, wherever it is now.
  bool get isOwned => place == ItemPlace.owned || place == ItemPlace.lent;

  /// Ours or borrowed: nothing to add.
  bool get isHere => isOwned || place == ItemPlace.borrowed;

  /// Name of the game it completes, for an expansion.
  String? get extensionOf {
    for (final c in categories) {
      if (FamilyLibrary.isExtension(c)) return c.trim().substring(FamilyLibrary.extensionPrefix.length).trim();
    }
    return null;
  }

  /// The universe of this record alone. What counts is
  /// [FamilyData.universes], where a series decides for its volumes.
  String? get ownUniverse {
    for (final c in categories) {
      if (FamilyLibrary.isUniverse(c)) return c.trim().substring(FamilyLibrary.universePrefix.length).trim();
    }
    return null;
  }

  /// "Unlock!" and the like: games that are kept together.
  String? get gameCollection {
    final name = isGame ? book.collectionName?.trim() : null;
    return name == null || name.isEmpty ? null : name;
  }

  /// Members who asked for it.
  List<String> get wantedBy => [
        for (final c in categories)
          if (c.startsWith(FamilyLibrary.wantedPrefix)) c.substring(FamilyLibrary.wantedPrefix.length),
      ]..sort();

  bool isLate(DateTime now) => due != null && due!.isBefore(DateTime(now.year, now.month, now.day));
}

/// Where new books go: ours, borrowed or to buy.
class Arrival {
  final ItemPlace place;

  /// The lender.
  final String? person;
  final DateTime? due;
  final String? home;

  /// Who wants it.
  final String? member;
  final bool read;
  final bool together;
  const Arrival(this.place, {this.person, this.due, this.home, this.member, this.read = false, this.together = false});
}

/// One time a game was played.
class GamePlay {
  final String id;
  final DateTime at;
  final List<String> players;

  /// Empty when nobody won, or when it was not said.
  final List<String> winners;
  final String note;
  final int bookId;
  const GamePlay(this.id, this.at, this.players, this.winners, this.note, {required this.bookId});

  static List<String> _names(Object? text) =>
      [for (final n in '${text ?? ''}'.split('\n')) if (n.trim().isNotEmpty) n.trim()];

  factory GamePlay.of(Map<String, Object?> row) => GamePlay(
      row['id'] as String,
      DateTime.fromMillisecondsSinceEpoch(row['at'] as int),
      _names(row['players']),
      _names(row['winners']),
      row['note'] as String? ?? '',
      bookId: row['book_id'] as int);
}

/// What the catalogues said about a series, and whether we still want to know.
class SeriesFollow {
  /// Highest volume already offered: a volume taken off the list does not
  /// come back.
  final int seen;
  final DateTime? checked;
  final int? published;
  final String source;
  final bool stopped;
  const SeriesFollow({this.seen = 0, this.checked, this.published, this.source = '', this.stopped = false});
}

/// Progress of one reader in a numbered series.
class SeriesProgress {
  final int last;

  /// Next volume to read, or null when there is nothing left for now.
  final int? next;

  /// Volumes skipped before [last].
  final List<int> gaps;
  const SeriesProgress(this.last, this.next, this.gaps);

  factory SeriesProgress.of(Iterable<int> read, {int? total}) {
    final numbers = read.where((n) => n > 0).toSet();
    final last = numbers.isEmpty ? 0 : numbers.reduce(max);
    return SeriesProgress(
      last,
      total != null && last >= total ? null : last + 1,
      [for (var n = 1; n < last; n++) if (!numbers.contains(n)) n],
    );
  }
}

/// Whether we have every volume: of a finished series, or of those published
/// so far.
enum SeriesState { complete, upToDate, missing }

/// Books to give back to one person on one day, and when to say so.
class LoanReminder {
  final String person;
  final DateTime due;
  final int count;
  final DateTime at;
  const LoanReminder(this.person, this.due, this.count, this.at);

  /// Two days before, in the evening. Too late for that: the very morning.
  static List<LoanReminder> of(Iterable<FamilyItem> items, DateTime now) {
    final groups = <(String, DateTime), int>{};
    for (final i in items) {
      if (i.place != ItemPlace.borrowed) continue;
      final due = i.due;
      if (due != null) groups.update((i.person ?? '?', due), (n) => n + 1, ifAbsent: () => 1);
    }
    final result = <LoanReminder>[];
    for (final MapEntry(key: (person, due), value: count) in groups.entries) {
      final early = DateTime(due.year, due.month, due.day - 2, 18);
      final late = DateTime(due.year, due.month, due.day, 9);
      final at = early.isAfter(now) ? early : late;
      if (at.isAfter(now)) result.add(LoanReminder(person, due, count, at));
    }
    return result..sort((a, b) => a.at.compareTo(b.at));
  }
}

/// How many books or games are ours, e-books apart.
typedef OwnedCount = ({int paper, int digital});

class SeriesInfo {
  final String name;

  /// Volumes by number. A number may exist more than once.
  final Map<int, List<FamilyItem>> volumes;

  /// Number of volumes published, when known.
  final int? total;

  /// True when no further volume is expected.
  final bool finished;

  /// Volumes read by me, and by each other member.
  final Set<int> readByMe;
  final Map<String, Set<int>> readByOthers;
  final SeriesFollow follow;

  /// Several series and single books about the same world: a spin-off keeps
  /// its own name and numbers.
  final String? universe;
  const SeriesInfo(this.name, this.volumes, this.total, this.finished, this.readByMe, this.readByOthers,
      {this.follow = const SeriesFollow(), this.universe});

  bool get isManga => volumes.values.any((v) => v.any((i) => i.classes.kind == 'Manga'));
  bool get isComic => volumes.values.any((v) => v.any((i) => const {'BD', 'Manga', 'Comics'}.contains(i.classes.kind)));

  SeriesProgress get mine => SeriesProgress.of(readByMe, total: total);
  SeriesProgress progressOf(String member) => SeriesProgress.of(readByOthers[member] ?? const {}, total: total);

  String get author {
    for (final items in volumes.values) {
      for (final item in items) {
        if (item.book.author.trim().isNotEmpty) return item.book.author;
      }
    }
    return '';
  }

  /// Volumes that are ours.
  Set<int> get owned => {
        for (final MapEntry(:key, :value) in volumes.entries)
          if (key > 0 && value.any((i) => i.isOwned)) key,
      };

  /// What to look for to have the whole series. Nothing for a series that we
  /// only borrow.
  List<int> get missing {
    final ours = owned;
    if (ours.isEmpty) return const [];
    final last = max(total ?? 0, ours.reduce(max));
    return [for (var n = 1; n <= last; n++) if (!ours.contains(n)) n];
  }

  /// Seen, but never ours: what was given back counts too.
  bool get onlyBorrowed =>
      owned.isEmpty &&
      volumes.values.any((v) => v.any((i) => i.place == ItemPlace.borrowed || i.place == ItemPlace.returned));

  /// Whether the family may hear of it: its name stays on this phone when all
  /// our volumes are private.
  bool get isShared => volumes.values.any((v) => v.any((i) => i.isOwned && !i.isPrivate));

  /// Without a number of volumes, only holes can be seen.
  SeriesState? get state {
    if (owned.isEmpty) return null;
    if (missing.isNotEmpty) return SeriesState.missing;
    if (total == null) return null;
    return finished ? SeriesState.complete : SeriesState.upToDate;
  }

  /// The most useful copy of a volume: at home first, then the other cases.
  FamilyItem? volume(int number) {
    final items = [...?volumes[number]];
    const order = [
      ItemPlace.owned, ItemPlace.borrowed, ItemPlace.lent, ItemPlace.wish, ItemPlace.returned, ItemPlace.gone,
    ];
    items.sort((a, b) => order.indexOf(a.place).compareTo(order.indexOf(b.place)));
    return items.isEmpty ? null : items.first;
  }
}

class FamilyData {
  final List<FamilyItem> items;
  final List<SeriesInfo> series;

  /// Names of the other members, as seen in the last sync.
  final List<String> members;
  FamilyData(this.items, this.series, this.members);

  late final Map<String, SeriesInfo> _seriesByName = {for (final s in series) foldText(s.name): s};

  /// Null for a book without a volume number: "Folio" is not a series.
  SeriesInfo? seriesOf(Book book) =>
      book.collectionNumber == null ? null : _seriesByName[foldText(book.collectionName ?? '')];

  /// Universe of each book that has one, by book.
  late final Map<int, String> universes = {
    for (final i in items)
      if (!i.isGame)
        if (seriesOf(i.book) case final info?) i.book.id: ?info.universe else i.book.id: ?i.ownUniverse,
  };

  /// Each universe once, from A to Z.
  List<String> get universeNames => {for (final name in universes.values) foldText(name): name}.values.toList()
    ..sort((a, b) => foldText(a).compareTo(foldText(b)));

  /// How many series and single books of a universe are here.
  int universeSize(String name) => {
        for (final i in items)
          if (i.isHere && foldText(universes[i.book.id] ?? '') == foldText(name)) seriesOf(i.book)?.name ?? i.book.id,
      }.length;

  /// Offered by the app because it just came out. The others were already
  /// missing when we got a later volume.
  bool isJustOut(FamilyItem item) {
    final number = item.book.collectionNumber;
    final info = _seriesByName[foldText(item.book.collectionName ?? '')];
    if (!item.isNewVolume || number == null || info == null) return false;
    return number > info.owned.fold(0, max) && number <= (info.follow.published ?? 0);
  }

  static OwnedCount count(Iterable<FamilyItem> items) {
    var paper = 0, digital = 0;
    for (final i in items) {
      if (!i.isOwned) continue;
      i.book.bookFormat == BookFormat.digital ? digital++ : paper += max(1, i.book.copies);
    }
    return (paper: paper, digital: digital);
  }

  /// Expansions of a game, from A to Z.
  List<FamilyItem> extensionsOf(FamilyItem game) => [
        for (final i in _extensions[foldText(game.book.title)] ?? const <FamilyItem>[])
          if (i.book.id != game.book.id) i,
      ];

  late final Map<String, List<FamilyItem>> _extensions = () {
    final result = <String, List<FamilyItem>>{};
    for (final i in items) {
      if (!i.isGame) continue;
      if (i.extensionOf case final base?) result.putIfAbsent(foldText(base), () => []).add(i);
    }
    for (final list in result.values) {
      list.sort((a, b) => foldText(a.book.title).compareTo(foldText(b.book.title)));
    }
    return result;
  }();

  /// First in, first out.
  List<FamilyItem> get pile => [for (final i in items) if (i.inPile) i]
    ..sort((a, b) => a.piledAt!.compareTo(b.piledAt!));
}

/// Loans, wish list and series, built on what Openshelf already stores:
/// the ownership log, categories and numbered collections. Only the number of
/// volumes of a series needs its own table (`family_series`).
///
/// - borrowed / returned: something that belongs to someone else;
/// - "other" with a person: our own book, lent to that person;
/// - category "À acheter": wish list;
/// - category "Chez …": the house where the book is, the main one when absent;
/// - category "Garder pour moi": never shared;
/// - category "À vendre": we no longer want it;
/// - categories of [BookClass]: type and genres.
///
/// Categories are used because backups contain them.
class FamilyLibrary {
  static const wishCategory = 'À acheter';
  static const gameCategory = 'Jeux de société';
  static const wantedPrefix = 'Envie : ';
  static const privateCategory = 'Garder pour moi';
  static const saleCategory = 'À vendre';
  static const newVolumeCategory = 'Nouveau tome';
  static const extensionPrefix = 'Extension de : ';

  /// On every book of a box set: the barcode of the box, which no book has.
  static const boxPrefix = 'Coffret : ';

  /// On a single book. A series has its universe in `family_universes`, so
  /// that its next volumes follow.
  static const universePrefix = 'Univers : ';

  /// Usual length of a loan at the library, in days.
  static const loanDays = 28;
  static const mainHome = 'Chez papa';
  static const otherHome = 'Chez maman';

  static bool isExtension(String category) =>
      category.trim().toLowerCase().startsWith(extensionPrefix.trim().toLowerCase());

  static bool isUniverse(String category) =>
      category.trim().toLowerCase().startsWith(universePrefix.trim().toLowerCase());

  /// Categories that only serve the app: nobody needs to see them.
  static bool isInternal(String category) =>
      isHome(category) ||
      isExtension(category) ||
      isUniverse(category) ||
      category.startsWith(boxPrefix) ||
      category.startsWith(wantedPrefix) ||
      const [wishCategory, gameCategory, privateCategory, saleCategory, newVolumeCategory].any((c) => sameLabel(c, category));

  static bool isHome(String category) => category.trim().toLowerCase().startsWith('chez ');

  /// "grand-maman" and "chez grand-maman" both give "Chez grand-maman".
  static String? homeName(String text) {
    final name = text.trim().replaceFirst(RegExp(r'^chez\s+', caseSensitive: false), '').trim();
    return name.isEmpty ? null : 'Chez $name';
  }

  /// SQL condition on `books.id`, aliased [alias].
  static String notPrivateSql(String alias) => 'NOT EXISTS (SELECT 1 FROM book_tags pbt JOIN tags pt ON pt.id = pbt.tag_id '
      "WHERE pbt.book_id = $alias.id AND pt.type = 'tag' AND LOWER(TRIM(pt.name)) = 'garder pour moi')";

  /// Rows of `family_universes` that may leave this phone: not those of a
  /// series kept private.
  static final sharedUniversesSql = 'SELECT u.name, u.universe, u.modified FROM family_universes u WHERE EXISTS '
      '(SELECT 1 FROM tags st JOIN book_tags sbt ON sbt.tag_id = st.id JOIN books sb ON sb.id = sbt.book_id '
      "WHERE st.type = 'collection' AND st.name = u.name AND ${notPrivateSql('sb')}) ORDER BY u.name";

  final AppDatabase db;
  final DateTime Function() now;
  FamilyLibrary(this.db, {this.now = DateTime.now});

  static Future<void> createTables(AppDatabase db) async {
    await db.customStatement('CREATE TABLE IF NOT EXISTS family_series '
        '(name TEXT PRIMARY KEY, total INTEGER, finished INTEGER NOT NULL DEFAULT 0, modified INTEGER NOT NULL)');
    // By name of series. Apart from `family_series`, which an older version on
    // the other phone would send back without it. [universe] is null once
    // taken out, so that the other phones take it out too.
    await db.customStatement('CREATE TABLE IF NOT EXISTS family_universes '
        '(name TEXT PRIMARY KEY, universe TEXT, modified INTEGER NOT NULL)');
    await db.customStatement('CREATE TABLE IF NOT EXISTS family_games '
        '(book_id INTEGER PRIMARY KEY, min_players INTEGER, max_players INTEGER, minutes INTEGER, age INTEGER)');
    // Apart from the box, with its own date: an older version of the app on
    // the other phone sends the box alone, which must not erase the rest.
    await db.customStatement('CREATE TABLE IF NOT EXISTS family_game_info '
        '(book_id INTEGER PRIMARY KEY, modes TEXT, weight REAL, best TEXT, kinds TEXT, bgg_id INTEGER, '
        'modified INTEGER NOT NULL)');
    await db.customStatement('CREATE TABLE IF NOT EXISTS family_opinions '
        '(uid TEXT NOT NULL, name TEXT NOT NULL, status TEXT NOT NULL, rating REAL, PRIMARY KEY (uid, name))');
    // Where the others are in what they read. Apart from their opinions, whose
    // table already exists on the phones.
    await db.customStatement('CREATE TABLE IF NOT EXISTS family_pages '
        '(uid TEXT NOT NULL, name TEXT NOT NULL, page INTEGER NOT NULL, PRIMARY KEY (uid, name))');
    await db.customStatement('CREATE TABLE IF NOT EXISTS family_books '
        '(book_id INTEGER PRIMARY KEY, uid TEXT NOT NULL UNIQUE, modified INTEGER NOT NULL, hash TEXT NOT NULL)');
    // Books read together. [origin] is empty when marked on this phone,
    // [read_at] is null without a date, [active] is 0 once taken back here.
    await db.customStatement('CREATE TABLE IF NOT EXISTS family_together '
        '(book_id INTEGER PRIMARY KEY, read_at INTEGER, marked INTEGER NOT NULL, origin TEXT NOT NULL, '
        'active INTEGER NOT NULL)');
    // My reading pile. [mark] is the last advice taken into account, so that
    // a book removed from the pile does not come back by itself.
    await db.customStatement('CREATE TABLE IF NOT EXISTS family_pile '
        '(book_id INTEGER PRIMARY KEY, added INTEGER NOT NULL, origin TEXT NOT NULL, mark INTEGER NOT NULL, '
        'active INTEGER NOT NULL)');
    await db.customStatement('CREATE TABLE IF NOT EXISTS family_advice '
        '(book_id INTEGER NOT NULL, member TEXT NOT NULL, at INTEGER NOT NULL, PRIMARY KEY (book_id, member))');
    // Names are separated by line breaks. [active] is 0 once removed, so that
    // the other phones remove it too.
    await db.customStatement('CREATE TABLE IF NOT EXISTS family_plays '
        '(id TEXT PRIMARY KEY, book_id INTEGER NOT NULL, at INTEGER NOT NULL, players TEXT NOT NULL, '
        'winners TEXT NOT NULL, note TEXT NOT NULL, modified INTEGER NOT NULL, active INTEGER NOT NULL)');
    await db.customStatement('CREATE TABLE IF NOT EXISTS family_follow '
        '(name TEXT PRIMARY KEY, seen INTEGER NOT NULL, checked INTEGER, published INTEGER, source TEXT NOT NULL, '
        'stopped INTEGER NOT NULL, modified INTEGER NOT NULL)');
    // Volumes the app put on the wish list, or that we threw away: it never
    // offers them again. Rows are only added, so that both phones agree.
    await db.customStatement('CREATE TABLE IF NOT EXISTS family_offered '
        '(name TEXT NOT NULL, number INTEGER NOT NULL, PRIMARY KEY (name, number))');
    // My presents: private records shared from a given moment. [uid] is the
    // one they will have, [sum] what was sent of them.
    await db.customStatement('CREATE TABLE IF NOT EXISTS family_surprises '
        '(book_id INTEGER PRIMARY KEY, uid TEXT NOT NULL, opens INTEGER NOT NULL, teaser INTEGER NOT NULL, '
        'modified INTEGER NOT NULL, sum TEXT, lifted INTEGER NOT NULL DEFAULT 0)');
    await FamilyParcels.createTables(db);
  }

  /// Books in the board game category.
  static const gameIdsSql = 'SELECT bt.book_id AS id FROM book_tags bt JOIN tags t ON t.id = bt.tag_id '
      "WHERE t.type = 'tag' AND LOWER(TRIM(t.name)) = 'jeux de société'";

  Future<Set<int>> gameIds() async =>
      {for (final row in await db.customSelect(gameIdsSql).get()) row.data['id'] as int};

  static bool sameLabel(String a, String b) => a.trim().toLowerCase() == b.trim().toLowerCase();

  // ------------------------------------------------------------ Reading

  /// [log] holds every ownership entry of the book, in any order.
  static FamilyItem describe(Book book, Iterable<String> categories, Iterable<OwnershipLogData> log,
      {Set<String> readByOthers = const {},
      Map<String, int?> readingByOthers = const {},
      GameDetails game = const GameDetails(),
      bool together = false,
      DateTime? piledAt,
      String? advisedBy,
      Set<String> advisedTo = const {},
      DateTime? lastPlayed,
      ({DateTime at, bool teaser})? surprise}) {
    final labels = categories.toSet();
    final entries = log.toList()
      ..sort((a, b) {
        final byDate = b.date.compareTo(a.date);
        return byDate != 0 ? byDate : b.id.compareTo(a.id);
      });
    final latest = entries.isEmpty ? null : entries.first;
    final person = latest?.personName?.trim();
    final hasPerson = person != null && person.isNotEmpty;

    final ItemPlace place;
    if (labels.any((c) => sameLabel(c, wishCategory))) {
      place = ItemPlace.wish;
    } else {
      place = switch (book.ownershipStatus) {
        OwnershipStatus.borrowed => ItemPlace.borrowed,
        // "Returned" on a book we bought or were given means it came back.
        OwnershipStatus.returned => entries.any(
                (e) => e.eventType == OwnershipStatus.bought || e.eventType == OwnershipStatus.gifted)
            ? ItemPlace.owned
            : ItemPlace.returned,
        OwnershipStatus.other when latest?.eventType == OwnershipStatus.other && hasPerson => ItemPlace.lent,
        OwnershipStatus.sold => ItemPlace.gone,
        _ => ItemPlace.owned,
      };
    }
    final gone = place == ItemPlace.gone;
    final onLoan = place == ItemPlace.borrowed || place == ItemPlace.lent || place == ItemPlace.returned || gone;
    return FamilyItem(
      book,
      labels,
      place,
      person: onLoan && hasPerson ? person : null,
      since: onLoan ? latest?.date : null,
      due: place == ItemPlace.returned || gone || !onLoan ? null : parseDue(latest?.notes),
      readByOthers: readByOthers,
      readingByOthers: readingByOthers,
      game: game,
      together: together && book.status == ReadingStatus.read,
      given: gone && (latest?.notes ?? '').startsWith(_givenNote),
      piledAt: piledAt,
      advisedBy: advisedBy,
      advisedTo: advisedTo,
      lastPlayed: lastPlayed,
      surprise: surprise,
    );
  }

  static String? dueNote(DateTime? due) => due == null
      ? null
      : 'À rendre le ${due.year.toString().padLeft(4, '0')}-${due.month.toString().padLeft(2, '0')}-${due.day.toString().padLeft(2, '0')}';

  static const _givenNote = 'Offert';

  static DateTime? parseDue(String? notes) {
    final match = RegExp(r'À rendre le (\d{4}-\d{2}-\d{2})').firstMatch(notes ?? '');
    return match == null ? null : DateTime.tryParse(match.group(1)!);
  }

  Future<FamilyData> load() async {
    await createTables(db);
    final books = await db.select(db.books).get();
    final tags = {for (final t in await db.select(db.tags).get()) t.id: t};
    final links = <int, List<BookTag>>{};
    for (final link in await db.select(db.bookTags).get()) {
      links.putIfAbsent(link.bookId, () => []).add(link);
    }
    final log = <int, List<OwnershipLogData>>{};
    for (final entry in await db.select(db.ownershipLog).get()) {
      log.putIfAbsent(entry.bookId, () => []).add(entry);
    }
    // Which other member has read which book, or is reading it.
    final readBy = <int, Set<String>>{};
    final readingBy = <int, Map<String, int?>>{};
    final members = <String>{};
    for (final row in await db
        .customSelect('SELECT b.book_id, o.name, o.status, p.page FROM family_opinions o '
            'JOIN family_books b ON b.uid = o.uid '
            'LEFT JOIN family_pages p ON p.uid = o.uid AND p.name = o.name')
        .get()) {
      final name = row.data['name'] as String;
      members.add(name);
      if (row.data['status'] == ReadingStatus.read.name) {
        readBy.putIfAbsent(row.data['book_id'] as int, () => {}).add(name);
      } else if (row.data['status'] == ReadingStatus.reading.name) {
        readingBy.putIfAbsent(row.data['book_id'] as int, () => {})[name] = row.data['page'] as int?;
      }
    }
    final meta = {
      for (final row in await db.customSelect('SELECT name, total, finished FROM family_series').get())
        row.data['name'] as String: (row.data['total'] as int?, row.data['finished'] == 1),
    };
    final universes = {
      for (final row in await db.customSelect('SELECT name, universe FROM family_universes').get())
        row.data['name'] as String: row.data['universe'] as String?,
    };

    final follow = {
      for (final row in await db.customSelect('SELECT * FROM family_follow').get())
        row.data['name'] as String: SeriesFollow(
          seen: row.data['seen'] as int,
          checked: switch (row.data['checked']) {
            final int at => DateTime.fromMillisecondsSinceEpoch(at),
            _ => null,
          },
          published: row.data['published'] as int?,
          source: row.data['source'] as String,
          stopped: row.data['stopped'] == 1,
        ),
    };

    final games = {
      for (final row in await db.customSelect('SELECT * FROM family_games').get())
        row.data['book_id'] as int: GameDetails(
          minPlayers: row.data['min_players'] as int?,
          maxPlayers: row.data['max_players'] as int?,
          minutes: row.data['minutes'] as int?,
          age: row.data['age'] as int?,
        ),
    };
    for (final row in await db.customSelect('SELECT * FROM family_game_info').get()) {
      games.update(row.data['book_id'] as int, (box) => box.completedBy(_info(row.data)), ifAbsent: () => _info(row.data));
    }
    final played = {
      for (final row in await db
          .customSelect('SELECT book_id, MAX(at) AS at FROM family_plays WHERE active = 1 GROUP BY book_id')
          .get())
        row.data['book_id'] as int: DateTime.fromMillisecondsSinceEpoch(row.data['at'] as int),
    };

    final together = {
      for (final row in await db.customSelect('SELECT book_id FROM family_together WHERE active = 1').get())
        row.data['book_id'] as int,
    };

    final pile = {
      for (final row in await db.customSelect('SELECT book_id, added, origin FROM family_pile WHERE active = 1').get())
        row.data['book_id'] as int: (
          DateTime.fromMillisecondsSinceEpoch(row.data['added'] as int),
          row.data['origin'] as String
        ),
    };
    final advice = <int, Set<String>>{};
    for (final row in await db.customSelect('SELECT book_id, member FROM family_advice').get()) {
      advice.putIfAbsent(row.data['book_id'] as int, () => {}).add(row.data['member'] as String);
    }

    final surprises = {
      for (final row in await db.customSelect('SELECT book_id, opens, teaser FROM family_surprises WHERE lifted = 0').get())
        row.data['book_id'] as int: (
          at: DateTime.fromMillisecondsSinceEpoch(row.data['opens'] as int),
          teaser: row.data['teaser'] == 1
        ),
    };

    final items = <FamilyItem>[];
    final volumes = <String, Map<int, List<FamilyItem>>>{};
    for (final book in books) {
      final bookLinks = links[book.id] ?? const <BookTag>[];
      final item = describe(
        book,
        [
          for (final l in bookLinks)
            if (tags[l.tagId] case final tag? when tag.type == TagType.tag) tag.name,
        ],
        log[book.id] ?? const [],
        readByOthers: readBy[book.id] ?? const {},
        readingByOthers: readingBy[book.id] ?? const {},
        game: games[book.id] ?? const GameDetails(),
        together: together.contains(book.id),
        piledAt: pile[book.id]?.$1,
        advisedBy: switch (pile[book.id]?.$2) { null || '' => null, final name => name },
        advisedTo: advice[book.id] ?? const {},
        lastPlayed: played[book.id],
        surprise: surprises[book.id],
      );
      items.add(item);
      for (final l in bookLinks) {
        final tag = tags[l.tagId];
        final number = l.collectionNumber;
        if (tag == null || tag.type != TagType.collection || number == null) continue;
        volumes.putIfAbsent(tag.name, () => {}).putIfAbsent(number, () => []).add(item);
      }
    }

    final series = [
      for (final MapEntry(key: name, value: numbers) in volumes.entries)
        SeriesInfo(
          name,
          numbers,
          meta[name]?.$1,
          meta[name]?.$2 ?? false,
          {
            for (final MapEntry(:key, :value) in numbers.entries)
              if (value.any((i) => i.book.status == ReadingStatus.read)) key,
          },
          {
            for (final member in members)
              member: {
                for (final MapEntry(:key, :value) in numbers.entries)
                  if (value.any((i) => readBy[i.book.id]?.contains(member) ?? false)) key,
              },
          },
          follow: follow[name] ?? const SeriesFollow(),
          // A single book put in a universe may become a volume later on.
          universe: universes.containsKey(name)
              ? universes[name]
              : [for (final v in numbers.values) for (final i in v) ?i.ownUniverse].firstOrNull,
        ),
    ]..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    return FamilyData(items, series, members.toList()..sort());
  }

  /// Books left out of the main list: the wish list, what was given back and
  /// what was sold or given away.
  Future<Set<int>> hiddenBookIds() async {
    final rows = await db.customSelect(
      "SELECT b.id FROM books b WHERE b.ownership_status = 'sold' OR "
      "(b.ownership_status = 'returned' AND NOT EXISTS (SELECT 1 FROM ownership_log l "
      "WHERE l.book_id = b.id AND l.event_type IN ('bought', 'gifted'))) "
      'OR EXISTS (SELECT 1 FROM book_tags bt JOIN tags t ON t.id = bt.tag_id '
      "WHERE bt.book_id = b.id AND t.type = 'tag' AND TRIM(t.name) IN (?, ?))",
      // SQLite only lowercases ASCII letters, hence the two spellings.
      variables: [const Variable<String>(wishCategory), Variable<String>(wishCategory.toLowerCase())],
    ).get();
    return {for (final row in rows) row.data['id'] as int};
  }

  /// Digits only, ISBN-10 turned into ISBN-13, leading zeros removed.
  static String normalizeCode(String? code) {
    final clean = (code ?? '').replaceAll(RegExp(r'[^0-9Xx]'), '').toUpperCase();
    if (RegExp(r'^\d{9}[\dX]$').hasMatch(clean)) {
      final body = '978${clean.substring(0, 9)}';
      var sum = 0;
      for (var i = 0; i < 12; i++) {
        sum += int.parse(body[i]) * (i.isOdd ? 3 : 1);
      }
      return '$body${(10 - sum % 10) % 10}';
    }
    return clean.replaceFirst(RegExp(r'^0+'), '');
  }

  /// Those with this barcode, an ISBN-10 and its ISBN-13 being the same.
  static List<FamilyItem> withCode(Iterable<FamilyItem> items, String code) {
    final wanted = normalizeCode(code);
    return [if (wanted.isNotEmpty) for (final i in items) if (normalizeCode(i.book.isbn) == wanted) i]
      ..sort((a, b) => a.place.index.compareTo(b.place.index));
  }

  /// Those that came in the box with this barcode.
  static List<FamilyItem> inBox(Iterable<FamilyItem> items, String code) {
    final wanted = normalizeCode(code);
    return [
      if (wanted.isNotEmpty)
        for (final i in items)
          if (i.categories.any((c) => c.startsWith(boxPrefix) && normalizeCode(c.substring(boxPrefix.length)) == wanted)) i,
    ];
  }

  Future<void> setBox(int bookId, String code) => addCategory(bookId, '$boxPrefix${normalizeCode(code)}');

  /// With a copy in each house, the one of [home] comes first.
  Future<FamilyItem?> findByCode(String code, {String? home}) async {
    if (normalizeCode(code).isEmpty) return null;
    final matches = withCode((await load()).items, code);
    // A copy we own matters more than an old loan of the same book.
    int away(FamilyItem i) => home == null || (i.home != null && sameLabel(i.home!, home)) ? 0 : 1;
    matches.sort((a, b) {
      final byPlace = a.place.index.compareTo(b.place.index);
      return byPlace != 0 ? byPlace : away(a).compareTo(away(b));
    });
    return matches.isEmpty ? null : matches.first;
  }

  // ------------------------------------------------------------ Changes

  Future<void> _event(int bookId, OwnershipStatus type, {String? person, DateTime? due, DateTime? date}) async {
    final name = person?.trim();
    await db.ownershipDao.insertEvent(OwnershipLogCompanion.insert(
      bookId: bookId,
      eventType: type,
      personName: Value(name == null || name.isEmpty ? null : name),
      date: date ?? now(),
      notes: Value(dueNote(due)),
    ));
    await (db.update(db.books)..where((b) => b.id.equals(bookId))).write(BooksCompanion(ownershipStatus: Value(type)));
  }

  /// Category changes alone do not refresh the lists of books.
  void _refresh() => db.notifyUpdates({TableUpdate.onTable(db.books), TableUpdate.onTable(db.bookTags)});

  Future<OwnershipLogData?> _latest(int bookId) async {
    final entries = await db.ownershipDao.watchLogForBook(bookId).first;
    if (entries.isEmpty) return null;
    return entries.reduce((a, b) => b.date.isAfter(a.date) || (b.date == a.date && b.id > a.id) ? b : a);
  }

  Future<void> borrow(int bookId, {required String person, DateTime? due}) => db.transaction(() async {
        await _removeWish(bookId);
        await _event(bookId, OwnershipStatus.borrowed, person: person, due: due);
      }).then((_) => _refresh());

  /// Gives a borrowed book back to its owner.
  Future<void> giveBack(int bookId) => db.transaction(() async {
        final latest = await _latest(bookId);
        await _event(bookId, OwnershipStatus.returned, person: latest?.personName);
      });

  /// It was not given back after all.
  Future<void> undoGiveBack(int bookId) => db.transaction(() async {
        final latest = await _latest(bookId);
        if (latest != null && latest.eventType == OwnershipStatus.returned) await db.ownershipDao.removeEvent(latest);
      });

  /// Changes the return date of a loan under way.
  Future<void> setDue(int bookId, DateTime? due) => db.transaction(() async {
        final latest = await _latest(bookId);
        if (latest == null ||
            (latest.eventType != OwnershipStatus.borrowed && latest.eventType != OwnershipStatus.other)) {
          return;
        }
        await (db.update(db.ownershipLog)..where((l) => l.id.equals(latest.id)))
            .write(OwnershipLogCompanion(notes: Value(dueNote(due))));
      });

  /// [date] restores an earlier loan.
  Future<void> lend(int bookId, {required String person, DateTime? due, DateTime? date}) => db.transaction(() async {
        if (person.trim().isEmpty) throw ArgumentError.value(person, 'person');
        await _event(bookId, OwnershipStatus.other, person: person, due: due, date: date);
      });

  /// A lent book came back: the loan is removed and the book gets its
  /// previous status again. Gives back what undoes it.
  Future<Future<void> Function()?> recover(int bookId) => db.transaction(() async {
        final loan = await _latest(bookId);
        if (loan == null || loan.eventType != OwnershipStatus.other) return null;
        await db.ownershipDao.removeEvent(loan);
        return () => db.transaction(() async {
              // Lent again in the meantime: that loan is the right one.
              if ((await _latest(bookId))?.eventType == OwnershipStatus.other) return;
              await _event(bookId, OwnershipStatus.other,
                  person: loan.personName, due: parseDue(loan.notes), date: loan.date);
            });
      });

  /// We no longer have it: sold, or given to someone. The readings stay.
  Future<void> partWith(int bookId, {required bool given, String? person}) => db.transaction(() async {
        final name = person?.trim() ?? '';
        await db.ownershipDao.insertEvent(OwnershipLogCompanion.insert(
          bookId: bookId,
          eventType: OwnershipStatus.sold,
          personName: Value(name.isEmpty ? null : name),
          date: now(),
          notes: Value(given ? _givenNote : null),
        ));
        await (db.update(db.books)..where((b) => b.id.equals(bookId)))
            .write(const BooksCompanion(ownershipStatus: Value(OwnershipStatus.sold)));
        await _removeCategories(bookId, (c) => sameLabel(c, saleCategory));
      });

  /// It was not gone after all.
  Future<void> takeBack(int bookId) => db.transaction(() async {
        final latest = await _latest(bookId);
        if (latest != null && latest.eventType == OwnershipStatus.sold) {
          await db.ownershipDao.removeEvent(latest);
        } else {
          await (db.update(db.books)..where((b) => b.id.equals(bookId)))
              .write(const BooksCompanion(ownershipStatus: Value(null)));
        }
      });

  // The reading pile

  /// Puts books at the end of my pile, in this order. Those already there
  /// keep their place.
  Future<void> addToPile(List<int> bookIds) async {
    await createTables(db);
    final time = now().millisecondsSinceEpoch;
    await db.transaction(() async {
      for (final (i, id) in bookIds.indexed) {
        await db.customStatement(
            "INSERT INTO family_pile (book_id, added, origin, mark, active) VALUES (?, ?, '', -1, 1) "
            "ON CONFLICT (book_id) DO UPDATE SET added = excluded.added, origin = '', active = 1 WHERE active = 0",
            [id, time + i]);
      }
    });
    _refresh();
  }

  Future<void> removeFromPile(int bookId) async {
    await createTables(db);
    await db.customStatement('UPDATE family_pile SET active = 0 WHERE book_id = ?', [bookId]);
    _refresh();
  }

  /// Sends books to the pile of another member, at the next sync.
  Future<void> advise(List<int> bookIds, String member) async {
    await createTables(db);
    final time = now().millisecondsSinceEpoch;
    await db.transaction(() async {
      for (final (i, id) in bookIds.indexed) {
        await db.customStatement(
            'INSERT INTO family_advice (book_id, member, at) VALUES (?, ?, ?) '
            'ON CONFLICT (book_id, member) DO UPDATE SET at = MAX(excluded.at, at + 1)',
            [id, member, time + i]);
      }
    });
    _refresh();
  }

  /// Takes into account the advice of another member, once. A book already in
  /// the pile keeps its place, and one already read is left out.
  Future<void> receiveAdvice(int bookId, int at, String from) async {
    final row = await db.customSelect('SELECT mark, active FROM family_pile WHERE book_id = ?',
        variables: [Variable<int>(bookId)]).getSingleOrNull();
    if (row != null && at <= (row.data['mark'] as int)) return;
    if (row != null && row.data['active'] == 1) {
      await db.customStatement('UPDATE family_pile SET mark = ? WHERE book_id = ?', [at, bookId]);
      return;
    }
    final read = (await db.bookDao.getBook(bookId))?.status == ReadingStatus.read;
    await db.customStatement(
        'INSERT OR REPLACE INTO family_pile (book_id, added, origin, mark, active) VALUES (?, ?, ?, ?, ?)',
        [bookId, at, from, at, read ? 0 : 1]);
  }

  /// Starts reading a book now, or reads it again. Gives back what undoes it.
  Future<Future<void> Function()?> startReading(int bookId) => db.transaction(() async {
        final book = await db.bookDao.getBook(bookId);
        if (book == null || book.status == ReadingStatus.reading) return null;
        final history = await db.readHistoryDao.getHistoryForBook(bookId);
        final current = history.where((h) => h.finishedAt == null).lastOrNull;
        final start = current?.startedAt ?? now();
        final number = history.fold(0, (n, h) => max(n, h.readNumber)) + 1;
        if (current == null) {
          await db.readHistoryDao.insertRead(
              ReadHistoryCompanion.insert(bookId: bookId, readNumber: number, startedAt: Value(start)));
        }
        final update = db.update(db.books)..where((b) => b.id.equals(bookId));
        await update.write(BooksCompanion(
            status: const Value(ReadingStatus.reading),
            startedAt: Value(start),
            finishedAt: const Value(null),
            // Read before: this reading starts at the first page.
            currentPage: book.status == ReadingStatus.read && current == null ? const Value(0) : const Value.absent()));
        return () => db.transaction(() async {
              if (current == null) await db.readHistoryDao.deleteReadByNumber(bookId, number);
              await (db.update(db.books)..where((b) => b.id.equals(bookId))).write(BooksCompanion(
                  status: Value(book.status),
                  startedAt: Value(book.startedAt),
                  finishedAt: Value(book.finishedAt),
                  currentPage: Value(book.currentPage)));
            });
      });

  /// I will not finish it. The page and the dates stay.
  Future<void> giveUp(int bookId) => (db.update(db.books)..where((b) => b.id.equals(bookId)))
      .write(const BooksCompanion(status: Value(ReadingStatus.abandoned)));

  /// "Paused" is no longer offered. Those waiting in the pile stay there.
  Future<void> dropPaused() async {
    await createTables(db);
    await db.customUpdate(
        "UPDATE books SET status = CASE WHEN id IN (SELECT book_id FROM family_pile WHERE active = 1) "
        "THEN 'wantToRead' ELSE 'reading' END WHERE status = 'paused'",
        updates: {db.books},
        updateKind: UpdateKind.update);
  }

  // Games played

  Future<List<GamePlay>> plays([int? bookId]) async {
    await createTables(db);
    return [
      for (final row in await db
          .customSelect('SELECT * FROM family_plays WHERE active = 1${bookId == null ? '' : ' AND book_id = ?'} '
              'ORDER BY at DESC, id', variables: [if (bookId != null) Variable<int>(bookId)]).get())
        GamePlay.of(row.data),
    ];
  }

  Future<void> addPlay(int bookId,
      {required String id, required DateTime at, List<String> players = const [], List<String> winners = const [], String note = ''}) async {
    await createTables(db);
    await db.customStatement(
        'INSERT OR REPLACE INTO family_plays (id, book_id, at, players, winners, note, modified, active) '
        'VALUES (?, ?, ?, ?, ?, ?, ?, 1)',
        [id, bookId, at.millisecondsSinceEpoch, players.join('\n'), winners.join('\n'), note.trim(),
          now().millisecondsSinceEpoch]);
    _refresh();
  }

  Future<void> removePlay(String id) async {
    await db.customStatement('UPDATE family_plays SET active = 0, modified = MAX(?, modified + 1) WHERE id = ?',
        [now().millisecondsSinceEpoch, id]);
    _refresh();
  }

  Future<void> _link(int bookId, int tagId, {int? number}) => db.customStatement(
      'INSERT OR IGNORE INTO book_tags (book_id, tag_id, collection_number) VALUES (?, ?, ?)', [bookId, tagId, number]);

  Future<void> addCategory(int bookId, String name) async {
    await _link(bookId, await db.tagDao.getOrCreateCategory(name));
    _refresh();
  }

  Future<void> _removeCategories(int bookId, bool Function(String) test) async {
    for (final tag in await db.tagDao.watchTagsForBook(bookId).first) {
      if (tag.type == TagType.tag && test(tag.name)) {
        await db.customStatement('DELETE FROM book_tags WHERE book_id = ? AND tag_id = ?', [bookId, tag.id]);
      }
    }
  }

  static bool _isWish(String category) =>
      sameLabel(category, wishCategory) || sameLabel(category, newVolumeCategory) || category.startsWith(wantedPrefix);

  Future<void> _removeWish(int bookId) => _removeCategories(bookId, _isWish);

  Future<void> addWish(int bookId, {String? member}) async {
    await addCategory(bookId, wishCategory);
    if (member != null && member.trim().isNotEmpty) await addCategory(bookId, '$wantedPrefix${member.trim()}');
  }

  Future<void> setWantedBy(int bookId, String member, bool wanted) async {
    if (wanted) {
      await addCategory(bookId, '$wantedPrefix$member');
    } else {
      await _removeCategories(bookId, (c) => c == '$wantedPrefix$member');
      _refresh();
    }
  }

  Future<void> removeWish(int bookId) async {
    await _removeWish(bookId);
    _refresh();
  }

  /// Moves a book to another house.
  Future<void> setHome(int bookId, String home) async {
    await db.transaction(() async {
      await _removeCategories(bookId, isHome);
      if (!sameLabel(home, mainHome)) await _link(bookId, await db.tagDao.getOrCreateCategory(home));
    });
    _refresh();
  }

  /// Puts it on the list of what we want to sell, or takes it off.
  Future<void> setForSale(int bookId, bool forSale) async {
    if (forSale) {
      await addCategory(bookId, saleCategory);
    } else {
      await _removeCategories(bookId, (c) => sameLabel(c, saleCategory));
      _refresh();
    }
  }

  /// A private book is withdrawn from the shared folder at the next sync.
  Future<void> setPrivate(int bookId, bool private) async {
    await createTables(db);
    // Chosen by hand: there is no surprise any more.
    await db.customStatement('DELETE FROM family_surprises WHERE book_id = ?', [bookId]);
    if (private) {
      await addCategory(bookId, privateCategory);
    } else {
      await _removeCategories(bookId, (c) => sameLabel(c, privateCategory));
      _refresh();
    }
  }

  /// Whether the other phones may already have it.
  Future<bool> isShared(int bookId) async {
    await createTables(db);
    return (await db.customSelect('SELECT 1 FROM family_books WHERE book_id = ?', variables: [Variable<int>(bookId)]).get())
        .isNotEmpty;
  }

  /// Hides it from the other phones until [at], when they get a parcel to open.
  /// With [teaser], they see the parcel closed until then.
  Future<void> setSurprise(int bookId, DateTime at, {bool teaser = true}) async {
    await createTables(db);
    await db.transaction(() async {
      final time = now().millisecondsSinceEpoch;
      await db.customStatement('DELETE FROM family_surprises WHERE book_id = ? AND lifted = 1', [bookId]);
      await db.customStatement(
          'INSERT INTO family_surprises (book_id, uid, opens, teaser, modified) '
          'VALUES (?, lower(hex(randomblob(16))), ?, ?, ?) '
          'ON CONFLICT (book_id) DO UPDATE SET opens = excluded.opens, teaser = excluded.teaser',
          [bookId, at.millisecondsSinceEpoch, teaser ? 1 : 0, time]);
      await addCategory(bookId, privateCategory);
    });
    _refresh();
  }

  /// Shares the presents whose moment has come, or that were [opened] already.
  Future<void> liftSurprises({Set<String> opened = const {}}) async {
    await createTables(db);
    final rows = await db
        .customSelect('SELECT s.book_id, s.uid, s.opens, ${notPrivateSql('b')} AS shared '
            'FROM family_surprises s JOIN books b ON b.id = s.book_id WHERE s.lifted = 0')
        .get();
    final time = now().millisecondsSinceEpoch;
    var changed = false;
    for (final row in rows) {
      final id = row.data['book_id'] as int;
      // Made public some other way, such as with its categories.
      if (row.data['shared'] == 1) {
        await db.customStatement('DELETE FROM family_surprises WHERE book_id = ?', [id]);
        continue;
      }
      if ((row.data['opens'] as int) > time && !opened.contains(row.data['uid'])) continue;
      await db.transaction(() async {
        await _removeCategories(id, (c) => sameLabel(c, privateCategory));
        await db.customStatement('UPDATE family_surprises SET lifted = 1 WHERE book_id = ?', [id]);
      });
      changed = true;
    }
    if (changed) _refresh();
  }

  /// Replaces the type and the genres.
  Future<void> setClasses(int bookId, BookClass classes) async {
    await db.transaction(() async {
      await _removeCategories(bookId, BookClass.isClass);
      for (final name in [?classes.kind, ...classes.genres.map(BookClass.categoryOf)]) {
        await _link(bookId, await db.tagDao.getOrCreateCategory(name));
      }
    });
    _refresh();
  }

  /// Adds the type or the genres only where there is none. Returns whether
  /// something was added.
  Future<bool> fillClasses(int bookId, BookClass classes) async {
    if (classes.isEmpty) return false;
    final stored = BookClass.of([
      for (final tag in await db.tagDao.watchTagsForBook(bookId).first)
        if (tag.type == TagType.tag) tag.name,
    ]);
    final wanted = stored.completedBy(classes);
    final missing = [
      if (stored.kind == null) ?wanted.kind,
      if (stored.genres.isEmpty) ...wanted.genres.map(BookClass.categoryOf),
    ];
    for (final name in missing) {
      await _link(bookId, await db.tagDao.getOrCreateCategory(name));
    }
    if (missing.isNotEmpty) _refresh();
    return missing.isNotEmpty;
  }

  /// What the volumes of a series are, the most frequent type first.
  Future<BookClass> seriesClasses(String? series) async {
    final name = series?.trim() ?? '';
    if (name.isEmpty) return const BookClass();
    final rows = await db.customSelect(
        'SELECT t.name AS name FROM tags c JOIN book_tags s ON s.tag_id = c.id JOIN book_tags bt ON bt.book_id = s.book_id '
        "JOIN tags t ON t.id = bt.tag_id AND t.type = 'tag' WHERE c.type = 'collection' AND LOWER(c.name) = LOWER(?) "
        'GROUP BY t.name ORDER BY COUNT(*) DESC',
        variables: [Variable<String>(name)]).get();
    return BookClass.of([for (final row in rows) row.data['name'] as String]);
  }

  /// Gives every volume of the series, or of all of them, the type and genres
  /// known for the others. [classes] comes first. Returns the books changed.
  Future<int> spreadClasses({String? series, BookClass classes = const BookClass()}) async {
    var changed = 0;
    final all = (await load()).series;
    await db.transaction(() async {
      for (final s in all) {
        if (series != null && !sameLabel(s.name, series)) continue;
        final wanted = classes.completedBy(await seriesClasses(s.name));
        if (wanted.isEmpty) continue;
        for (final item in s.volumes.values.expand((v) => v)) {
          if (await fillClasses(item.book.id, wanted)) changed++;
        }
      }
    });
    return changed;
  }

  /// Moves something saved as a book to the games, or back.
  Future<void> setIsGame(int bookId, bool game) async {
    await db.transaction(() async {
      await _removeCategories(bookId, (c) => sameLabel(c, gameCategory) || isExtension(c) || (game && BookClass.isClass(c)));
      if (game) await _link(bookId, await db.tagDao.getOrCreateCategory(gameCategory));
    });
    _refresh();
  }

  Future<void> _setCollection(int bookId, String? name, int? number) async {
    await db.customStatement(
        "DELETE FROM book_tags WHERE book_id = ? AND tag_id IN (SELECT id FROM tags WHERE type = 'collection')", [bookId]);
    final id = name == null ? null : await db.tagDao.getOrCreateCollection(name);
    if (id != null) await _link(bookId, id, number: number);
    await (db.update(db.books)..where((b) => b.id.equals(bookId))).write(BooksCompanion(
        collectionId: Value(id), collectionName: Value(name), collectionNumber: Value(name == null ? null : number)));
  }

  /// The spelling already used for a series, or the typed one.
  Future<String> seriesName(String typed) async {
    final name = typed.trim().replaceAll(RegExp(r'\s+'), ' ');
    for (final tag in await db.tagDao.getTagsByType(TagType.collection)) {
      if (foldText(tag.name) == foldText(name)) return tag.name;
    }
    return name;
  }

  /// Puts books in one series, each with its number. A null [series] takes
  /// them out. Also used for the collections of games, without numbers.
  Future<void> setSeriesOf(String? series, Map<int, int?> numbers) async {
    final name = series == null || series.trim().isEmpty ? null : await seriesName(series);
    await db.transaction(() async {
      for (final MapEntry(key: id, value: number) in numbers.entries) {
        await _setCollection(id, name, number);
      }
      await db.tagDao.pruneEmptyGroups();
    });
    _refresh();
  }

  /// Puts books in a universe, or takes them out when [universe] is null. A
  /// volume takes its whole series along. Gives back what undoes it.
  Future<Future<void> Function()> setUniverse(String? universe, Iterable<int> bookIds) async {
    final data = await load();
    final ids = bookIds.toSet();
    final series = <String, String?>{};
    final books = <int, String?>{};
    for (final item in data.items) {
      if (!ids.contains(item.book.id) || item.isGame) continue;
      final info = data.seriesOf(item.book);
      info == null ? books[item.book.id] = item.ownUniverse : series[info.name] = info.universe;
    }
    var name = universe?.trim().replaceAll(RegExp(r'\s+'), ' ');
    if (name != null && name.isEmpty) name = null;
    if (name != null) {
      // One spelling per universe. Its own members do not count, so that all
      // of them together can be renamed.
      for (final item in data.items) {
        final other = data.universes[item.book.id];
        if (other == null || foldText(other) != foldText(name!)) continue;
        if (books.containsKey(item.book.id) || series.containsKey(data.seriesOf(item.book)?.name)) continue;
        name = other;
        break;
      }
    }
    await _writeUniverses({for (final s in series.keys) s: name}, {for (final b in books.keys) b: name});
    return () => _writeUniverses(series, books);
  }

  Future<void> _writeUniverses(Map<String, String?> series, Map<int, String?> books) async {
    await db.transaction(() async {
      for (final MapEntry(key: name, value: universe) in series.entries) {
        final previous = await db.customSelect('SELECT modified FROM family_universes WHERE name = ?',
            variables: [Variable<String>(name)]).getSingleOrNull();
        await db.customStatement('INSERT OR REPLACE INTO family_universes (name, universe, modified) VALUES (?, ?, ?)',
            [name, universe, max(now().millisecondsSinceEpoch, ((previous?.data['modified'] as int?) ?? -1) + 1)]);
      }
      for (final MapEntry(key: id, value: universe) in books.entries) {
        await db.customStatement(
            "DELETE FROM book_tags WHERE book_id = ? AND tag_id IN "
            "(SELECT id FROM tags WHERE type = 'tag' AND name LIKE '$universePrefix%')",
            [id]);
        if (universe != null) await _link(id, await db.tagDao.getOrCreateCategory('$universePrefix$universe'));
      }
    });
    _refresh();
  }

  /// Says which game an expansion completes, or that it is a game of its own.
  Future<void> setExtensionOf(int bookId, String? game) async {
    await db.transaction(() async {
      await _removeCategories(bookId, isExtension);
      if (game != null) await _link(bookId, await db.tagDao.getOrCreateCategory('$extensionPrefix${game.trim()}'));
    });
    _refresh();
  }

  /// Expansions are tied to the name of their game.
  Future<void> renameGame(String from, String to) async {
    if (foldText(from) == foldText(to)) return;
    for (final item in (await load()).items) {
      if (item.extensionOf case final base? when foldText(base) == foldText(from)) await setExtensionOf(item.book.id, to);
    }
  }

  // Publishers

  /// Gives one name to the books of several publishers.
  Future<void> renamePublisher(Set<String> from, String to) async {
    final keys = {for (final name in from) foldText(name)};
    await db.transaction(() async {
      for (final book in await db.select(db.books).get()) {
        final publisher = book.publisher;
        if (publisher == null || publisher == to.trim() || !keys.contains(foldText(publisher))) continue;
        await (db.update(db.books)..where((b) => b.id.equals(book.id)))
            .write(BooksCompanion(publisher: Value(to.trim())));
      }
    });
  }

  /// The app used to have two fields for the publisher. What was only written
  /// in the one that is gone moves to the other.
  Future<void> adoptImprints() => db.customUpdate(
        'UPDATE books SET publisher = (SELECT name FROM tags WHERE id = imprint_id) '
        "WHERE imprint_id IS NOT NULL AND TRIM(COALESCE(publisher, '')) = ''",
        updates: {db.books},
        updateKind: UpdateKind.update,
      );

  Future<void> setVolume(int bookId, String series, int number) async {
    final id = await db.tagDao.getOrCreateCollection(series);
    await _link(bookId, id, number: number);
    await (db.update(db.books)..where((b) => b.id.equals(bookId))).write(BooksCompanion(
        collectionId: Value(id), collectionName: Value(series), collectionNumber: Value(number)));
  }

  Future<void> setGame(int bookId, GameDetails game) async {
    await createTables(db);
    await db.customStatement(
        'INSERT OR REPLACE INTO family_games (book_id, min_players, max_players, minutes, age) VALUES (?, ?, ?, ?, ?)',
        [bookId, game.minPlayers, game.maxPlayers, game.minutes, game.age]);
    final row = (await db.customSelect('SELECT * FROM family_game_info WHERE book_id = ?',
        variables: [Variable<int>(bookId)]).getSingleOrNull())?.data;
    final info = GameDetails(
        modes: game.modes, weight: game.weight, best: game.best, kinds: game.kinds, bggId: game.bggId);
    // Dated only when it changes, so as not to hide what the others changed.
    if (info != (row == null ? const GameDetails() : _info(row))) {
      await db.customStatement(
          'INSERT OR REPLACE INTO family_game_info (book_id, modes, weight, best, kinds, bgg_id, modified) '
          'VALUES (?, ?, ?, ?, ?, ?, ?)',
          [
            bookId, info._modes, info.weight, info.best, info.kinds, info.bggId,
            max(now().millisecondsSinceEpoch, ((row?['modified'] as int?) ?? -1) + 1),
          ]);
    }
    _refresh();
  }

  static GameDetails _info(Map<String, Object?> row) => GameDetails(
        modes: switch (row['modes']) {
          final String names => {for (final n in names.split(',')) if (n.isNotEmpty) n},
          _ => null,
        },
        weight: (row['weight'] as num?)?.toDouble(),
        best: row['best'] as String?,
        kinds: row['kinds'] as String?,
        bggId: row['bgg_id'] as int?,
      );

  /// Marks a book as read by everyone. The other phones follow at their next
  /// sync; taking it back there or here only concerns that phone. A book
  /// already read here keeps its own date, which is then the shared one.
  Future<void> setReadTogether(int bookId, {DateTime? at, bool dated = true}) async {
    await createTables(db);
    await db.transaction(() async {
      final book = await db.bookDao.getBook(bookId);
      if (book == null) return;
      final day = book.status == ReadingStatus.read ? book.finishedAt : (dated ? at ?? now() : null);
      await setRead(bookId, true, at: day, dated: day != null);
      final previous = await db.customSelect('SELECT marked FROM family_together WHERE book_id = ?',
          variables: [Variable<int>(bookId)]).getSingleOrNull();
      final marked = max(now().millisecondsSinceEpoch, ((previous?.data['marked'] as int?) ?? -1) + 1);
      await db.customStatement(
          'INSERT OR REPLACE INTO family_together (book_id, read_at, marked, origin, active) VALUES (?, ?, ?, ?, 1)',
          [bookId, day?.millisecondsSinceEpoch, marked, '']);
    });
    _refresh();
  }

  /// Still read by me, but no longer together.
  Future<void> clearTogether(int bookId) async {
    await db.customStatement('UPDATE family_together SET active = 0 WHERE book_id = ?', [bookId]);
    _refresh();
  }

  /// Marks a book as read today, or takes it back. Only concerns the person
  /// using this phone. Without [dated], no date is invented.
  Future<void> setRead(int bookId, bool read, {DateTime? at, bool dated = true}) => db.transaction(() async {
        await createTables(db);
        final book = await db.bookDao.getBook(bookId);
        if (book == null || (book.status == ReadingStatus.read) == read) return;
        final history = await db.readHistoryDao.getHistoryForBook(bookId);
        final update = db.update(db.books)..where((b) => b.id.equals(bookId));
        if (read && !dated) {
          await update.write(const BooksCompanion(status: Value(ReadingStatus.read), finishedAt: Value(null)));
        } else if (read) {
          final day = at ?? now();
          final pages = book.totalPages ?? 0;
          final current = history.where((h) => h.finishedAt == null).lastOrNull;
          if (current != null) {
            await db.readHistoryDao.updateRead(
                current.copyWith(finishedAt: Value(day), progress: pages > 0 ? pages : current.progress));
          } else {
            await db.readHistoryDao.insertRead(ReadHistoryCompanion.insert(
              bookId: bookId,
              readNumber: history.fold(0, (n, h) => max(n, h.readNumber)) + 1,
              startedAt: Value(book.startedAt),
              finishedAt: Value(day),
              progress: Value(pages),
            ));
          }
          await update.write(BooksCompanion(
            status: const Value(ReadingStatus.read),
            finishedAt: Value(day),
            currentPage: pages > 0 ? Value(pages) : const Value.absent(),
          ));
        } else {
          final last = history.where((h) => h.finishedAt != null).lastOrNull;
          if (last != null) await db.readHistoryDao.deleteReadByNumber(bookId, last.readNumber);
          await update.write(const BooksCompanion(
              status: Value(ReadingStatus.wantToRead), finishedAt: Value(null), currentPage: Value(0)));
          await db.customStatement('UPDATE family_together SET active = 0 WHERE book_id = ?', [bookId]);
        }
      });

  /// [home] is the house it was brought to. Gives back what undoes it.
  Future<Future<void> Function()> markBought(int bookId, {String? home}) async {
    final before = await db.transaction(() async {
      final names = [
        for (final tag in await db.tagDao.watchTagsForBook(bookId).first)
          if (tag.type == TagType.tag && (_isWish(tag.name) || isHome(tag.name))) tag.name,
      ];
      await _removeWish(bookId);
      await _event(bookId, OwnershipStatus.bought);
      if (home != null) await setHome(bookId, home);
      return names;
    });
    _refresh();
    return () async {
      await db.transaction(() async {
        final latest = await _latest(bookId);
        if (latest == null || latest.eventType != OwnershipStatus.bought) return;
        await db.ownershipDao.removeEvent(latest);
        await _removeCategories(bookId, isHome);
        for (final name in before) {
          await _link(bookId, await db.tagDao.getOrCreateCategory(name));
        }
      });
      _refresh();
    };
  }

  Future<void> setSeries(String name, {required int? total, required bool finished}) async {
    await createTables(db);
    final previous = await db.customSelect('SELECT modified FROM family_series WHERE name = ?',
        variables: [Variable<String>(name)]).getSingleOrNull();
    final modified = max(now().millisecondsSinceEpoch, ((previous?.data['modified'] as int?) ?? -1) + 1);
    await db.customStatement('INSERT OR REPLACE INTO family_series (name, total, finished, modified) VALUES (?, ?, ?, ?)',
        [name, total, finished ? 1 : 0, modified]);
    _refresh();
  }

  Future<void> setFollow(String name, {int? seen, DateTime? checked, int? published, String? source, bool? stopped}) async {
    await createTables(db);
    final row = await db.customSelect('SELECT * FROM family_follow WHERE name = ?',
        variables: [Variable<String>(name)]).getSingleOrNull();
    final old = row?.data;
    await db.customStatement(
        'INSERT OR REPLACE INTO family_follow (name, seen, checked, published, source, stopped, modified) '
        'VALUES (?, ?, ?, ?, ?, ?, ?)',
        [
          name,
          max(seen ?? 0, old?['seen'] as int? ?? 0),
          checked?.millisecondsSinceEpoch ?? old?['checked'],
          published ?? old?['published'],
          source ?? old?['source'] ?? '',
          (stopped ?? old?['stopped'] == 1) ? 1 : 0,
          max(now().millisecondsSinceEpoch, ((old?['modified'] as int?) ?? -1) + 1),
        ]);
    _refresh();
  }

  /// Volumes of a series that the app must not offer again.
  Future<Set<int>> offered(String name) async {
    await createTables(db);
    return {
      for (final row in await db.customSelect('SELECT number FROM family_offered WHERE name = ?',
          variables: [Variable<String>(name)]).get())
        row.data['number'] as int,
    };
  }

  Future<void> setOffered(String name, Iterable<int> numbers) async {
    await createTables(db);
    for (final number in numbers) {
      await db.customStatement('INSERT OR IGNORE INTO family_offered (name, number) VALUES (?, ?)', [name, number]);
    }
  }

  /// No more volumes are offered, and those offered go to the trash.
  Future<void> stopFollowing(String name) async {
    await setFollow(name, stopped: true);
    for (final series in (await load()).series) {
      if (series.name != name) continue;
      for (final item in series.volumes.values.expand((v) => v)) {
        if (item.isNewVolume) await db.bookDao.deleteBook(item.book.id, pruneEnabled: false);
      }
    }
  }

  /// Adds volumes [from] to [to] of a series, skipping the numbers already
  /// there. Returns how many were created.
  ///
  /// [borrowedFrom] records them as borrowed and already given back.
  Future<int> addVolumes(
    String series, {
    required String author,
    required int from,
    required int to,
    required bool read,
    String? borrowedFrom,
    bool wish = false,
    String? member,
    String? home,
    bool together = false,
    Set<int>? only,
    String? category,
  }) async {
    if (from < 1 || to < from || to - from >= 200) throw ArgumentError('from $from to $to');
    final name = series.trim();
    final existing = (await load()).series.where((s) => s.name == name).expand((s) => s.volumes.keys).toSet();
    var created = 0;
    await db.transaction(() async {
      final collection = await db.tagDao.getOrCreateCollection(name);
      for (var number = from; number <= to; number++) {
        if (existing.contains(number) || !(only?.contains(number) ?? true)) continue;
        final id = await db.bookDao.insertBook(BooksCompanion.insert(
          title: '$name, tome $number',
          author: author.trim(),
          status: read ? ReadingStatus.read : ReadingStatus.wantToRead,
          collectionId: Value(collection),
          collectionName: Value(name),
          collectionNumber: Value(number),
        ));
        await _link(id, collection, number: number);
        if (borrowedFrom != null) {
          await _event(id, OwnershipStatus.borrowed, person: borrowedFrom);
          await _event(id, OwnershipStatus.returned, person: borrowedFrom);
        }
        if (wish) await addWish(id, member: member);
        if (category != null) await addCategory(id, category);
        if (read && together) await setReadTogether(id, dated: false);
        if (home != null && borrowedFrom == null && !wish) await setHome(id, home);
        created++;
      }
    });
    _refresh();
    return created;
  }

  /// Puts a book where [arrival] says, unless it is already here. [item] is
  /// what was known of it. Returns whether something changed.
  Future<bool> receive(int id, FamilyItem? item, Arrival arrival) async {
    if (item != null && (item.isHere || (arrival.place == ItemPlace.wish && item.place == ItemPlace.wish))) return false;
    switch (arrival.place) {
      case ItemPlace.borrowed:
        await borrow(id, person: arrival.person ?? '?', due: arrival.due);
      case ItemPlace.wish:
        await addWish(id, member: arrival.member);
      default:
        final home = arrival.home ?? mainHome;
        if (item != null) {
          await markBought(id, home: home);
        } else if (!sameLabel(home, mainHome)) {
          await setHome(id, home);
        }
    }
    if (arrival.together) {
      await setReadTogether(id, dated: false);
    } else if (arrival.read) {
      await setRead(id, true, dated: false);
    }
    return true;
  }

  /// Adds these volumes, using again the records of those that were on the wish
  /// list, returned or gone. [all] has every record, [changed] only those that
  /// were not here yet.
  Future<({List<int> all, int changed})> receiveVolumes(String series, Set<int> numbers,
          {required String author, required Arrival arrival}) =>
      db.transaction(() async {
        final name = await seriesName(series);
        final info = (await load()).series.where((s) => foldText(s.name) == foldText(name)).firstOrNull;
        final all = <int>[];
        var changed = 0;
        for (final number in numbers.toList()..sort()) {
          final item = info?.volume(number);
          final int id;
          if (item != null) {
            id = item.book.id;
          } else {
            id = await db.bookDao.insertBook(BooksCompanion.insert(
                title: '$name, tome $number', author: author.trim(), status: ReadingStatus.wantToRead));
            await _setCollection(id, name, number);
          }
          if (await receive(id, item, arrival)) changed++;
          all.add(id);
        }
        return (all: all, changed: changed);
      }).then((result) {
        _refresh();
        return result;
      });
}
