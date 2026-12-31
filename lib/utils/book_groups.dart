import '../services/database.dart';
import 'text_fold.dart';

/// Several books behind one card: the volumes of a series, or the books of an
/// author. [isSeries] is false for an author and for a single book. A universe
/// has [parts]: its series, then its other books.
class BookGroup {
  final String key;
  final String name;
  final List<Book> books;
  final bool isSeries;
  final List<BookGroup> parts;
  const BookGroup(this.key, this.name, this.books, {this.isSeries = false, this.parts = const []});

  bool get isUniverse => parts.isNotEmpty;

  Book get front => books.firstWhere((b) => b.coverPath != null || b.coverUrl != null, orElse: () => books.first);

  /// First letter, or # for anything else than a letter.
  String get letter => RegExp('^[a-z]').stringMatch(key)?.toUpperCase() ?? '#';
}

/// "Le casse du siècle" is sorted at C.
String titleKey(String title) {
  final key = naturalKey(title);
  final short = key.replaceFirst(RegExp(r'^(le|la|les|l) '), '');
  return short.isEmpty ? key : short;
}

const _particles = {'van', 'von', 'de', 'du', 'des', 'd', 'del', 'della', 'di', 'da', 'la', 'le', 'den', 'der', 'ten'};

/// "Jean Van Hamme" is sorted at V.
String authorKey(String name) {
  final words = foldText(name).split(' ');
  var i = words.length - 1;
  while (i > 1 && _particles.contains(words[i - 1])) {
    i--;
  }
  return [...words.sublist(i), ...words.sublist(0, i)].join(' ');
}

/// The people who wrote a book, without its translator.
List<String> authorsOf(Book book) => [
      for (final a in authorsOnly(book.author.split(RegExp(r'\s*[,;]\s*')), book.translator))
        if (a.trim().isNotEmpty && foldText(a) != 'unknown author') a.trim(),
    ];

/// Collections by folded name. Only numbered books make a series: a publisher
/// collection such as "Folio" does not.
Map<String, BookGroup> _series(List<Book> books) {
  final names = <String, String>{};
  final volumes = <String, List<Book>>{};
  for (final book in books) {
    final name = book.collectionName?.trim() ?? '';
    final key = foldText(name);
    if (key.isEmpty || book.collectionNumber == null) continue;
    names.putIfAbsent(key, () => name);
    volumes.putIfAbsent(key, () => []).add(book);
  }
  return {
    for (final MapEntry(:key, :value) in volumes.entries)
      key: BookGroup(titleKey(names[key]!), names[key]!,
          value..sort((a, b) => a.collectionNumber!.compareTo(b.collectionNumber!)),
          isSeries: true),
  };
}

/// One card per series of two volumes or more, one per other book, in the
/// order of [visible]. [all] gives each series its full size, even when a
/// filter only shows a part of it.
List<BookGroup> mixedEntries(List<Book> visible, {List<Book>? all}) {
  final series = _series(all ?? visible)..removeWhere((_, group) => group.books.length < 2);
  final seen = <String>{};
  final entries = <BookGroup>[];
  for (final book in visible) {
    final name = foldText(book.collectionName ?? '');
    final group = book.collectionNumber == null ? null : series[name];
    if (group == null) {
      entries.add(BookGroup(titleKey(book.title), book.title, [book]));
    } else if (seen.add(name)) {
      entries.add(group);
    }
  }
  return entries;
}

/// Every collection, with or without numbers.
List<BookGroup> seriesEntries(List<Book> visible, {List<Book>? all}) {
  final wanted = {for (final b in visible) foldText(b.collectionName ?? '')}..remove('');
  final numbered = _series(all ?? visible);
  final groups = <BookGroup>[];
  for (final key in wanted) {
    final volumes = numbered[key];
    if (volumes != null) {
      groups.add(volumes);
      continue;
    }
    final books = [for (final b in all ?? visible) if (foldText(b.collectionName ?? '') == key) b];
    if (books.isEmpty) continue;
    final name = books.first.collectionName!.trim();
    // Without numbers, their titles often have one.
    books.sort((a, b) => naturalKey(a.title).compareTo(naturalKey(b.title)));
    groups.add(BookGroup(titleKey(name), name, books));
  }
  return groups..sort((a, b) => a.key.compareTo(b.key));
}

/// The series of a universe, then its other books. The series that gave its
/// name to the universe comes first.
List<BookGroup> universeParts(String name, List<Book> all, Map<int, String> universes) {
  final wanted = foldText(name);
  int rank(BookGroup g) => !g.isSeries ? 2 : foldText(g.name) == wanted ? 0 : 1;
  return mixedEntries([for (final b in all) if (foldText(universes[b.id] ?? '') == wanted) b])
    ..sort((a, b) => rank(a) != rank(b) ? rank(a).compareTo(rank(b)) : a.key.compareTo(b.key));
}

/// Replaces the cards of a same universe by a single one, at the place of the
/// first. A universe with only one thing in it would just be one more tap.
List<BookGroup> withUniverses(List<BookGroup> entries, List<Book> all, Map<int, String> universes) {
  if (universes.isEmpty) return entries;
  final cards = <String, BookGroup?>{};
  final seen = <String>{};
  final result = <BookGroup>[];
  for (final entry in entries) {
    final names = {for (final b in entry.books) foldText(universes[b.id] ?? '')};
    final key = names.length == 1 ? names.single : '';
    final card = key.isEmpty
        ? null
        : cards.putIfAbsent(key, () {
            final name = universes[entry.books.first.id]!;
            final parts = universeParts(name, all, universes);
            if (parts.length < 2) return null;
            return BookGroup(titleKey(name), name, [for (final p in parts) ...p.books], parts: parts);
          });
    if (card == null) {
      result.add(entry);
    } else if (seen.add(key)) {
      result.add(card);
    }
  }
  return result;
}

/// The volumes of one series share a single card, with the authors named on
/// most of them. Any other book with two authors is listed under both. Names
/// that only differ by accents or capitals are the same person.
List<BookGroup> authorEntries(List<Book> books) {
  final spelling = <String, String>{};
  int accents(String s) => s.runes.where((r) => r > 127).length;
  List<String> keys(Book book) {
    final result = <String>[];
    for (final author in authorsOf(book)) {
      final key = foldText(author);
      final known = spelling[key];
      if (known == null || accents(author) > accents(known)) spelling[key] = author;
      if (!result.contains(key)) result.add(key);
    }
    return result;
  }

  final teams = <int, List<String>>{};
  for (final group in _series(books).values) {
    if (group.books.length < 2) continue;
    final counts = <String, (int, List<String>)>{};
    for (final book in group.books) {
      final team = keys(book);
      if (team.isEmpty) continue;
      final id = ([...team]..sort()).join('|');
      final known = counts[id];
      counts[id] = ((known?.$1 ?? 0) + 1, known?.$2 ?? team);
    }
    if (counts.isEmpty) continue;
    final team = counts.values.reduce((a, b) {
      if (a.$1 != b.$1) return a.$1 > b.$1 ? a : b;
      return a.$2.length >= b.$2.length ? a : b;
    }).$2;
    for (final book in group.books) {
      teams[book.id] = team;
    }
  }

  final members = <String, (List<String>, List<Book>)>{};
  for (final book in books) {
    final team = teams[book.id];
    final lists = team != null ? [team] : [for (final key in keys(book)) [key]];
    for (final list in lists.isEmpty ? const [<String>[]] : lists) {
      final id = ([...list]..sort()).join('|');
      members.putIfAbsent(id, () => (list, [])).$2.add(book);
    }
  }
  return [
    for (final (names, list) in members.values)
      if (names.isEmpty)
        BookGroup('~', '', list)
      else
        BookGroup(authorKey(spelling[names.first]!), names.map((n) => spelling[n]!).join(', '), list),
  ]..sort((a, b) => a.key.compareTo(b.key));
}

/// The books somebody wrote, alone or not.
List<Book> booksBy(String author, List<Book> books) {
  final key = foldText(author);
  return [for (final b in books) if (authorsOf(b).any((a) => foldText(a) == key)) b];
}

/// Volume numbers in short: "1 à 3, 5".
String numberRanges(Iterable<int> numbers, {String to = ' à '}) {
  final sorted = numbers.toSet().toList()..sort();
  final parts = <String>[];
  for (var i = 0; i < sorted.length; i++) {
    final start = sorted[i];
    while (i + 1 < sorted.length && sorted[i + 1] == sorted[i] + 1) {
      i++;
    }
    parts.add(switch (sorted[i] - start) {
      0 => '$start',
      1 => '$start, ${sorted[i]}',
      _ => '$start$to${sorted[i]}',
    });
  }
  return parts.join(', ');
}
