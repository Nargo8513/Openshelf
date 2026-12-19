import '../models/book_search_result.dart';
import 'text_fold.dart';

/// Type and genres of a book. They are stored as ordinary categories with the
/// names below, so backups and the sync already carry them.
class BookClass {
  static const kinds = ['Roman', 'Nouvelles', 'BD', 'Manga', 'Documentaire', 'Jeunesse'];
  static const allGenres = [
    'SF', 'Fantasy', 'Fantastique', 'Policier', 'Aventure', 'Historique', 'Humour', 'Horreur', 'Romance', 'Biographie',
    'Cuisine',
  ];

  /// Genres added by the family are categories too, with this prefix to tell
  /// them from the other ones.
  static const _prefix = 'Genre : ';
  static final _ownGenre = RegExp(r'^\s*genre\s*:\s*(\S.*?)\s*$', caseSensitive: false);

  final String? kind;
  final Set<String> genres;
  const BookClass([this.kind, this.genres = const {}]);

  bool get isEmpty => kind == null && genres.isEmpty;

  /// "Manga · Aventure, SF"
  String get label => [?kind, if (genres.isNotEmpty) genres.join(', ')].join(' · ');

  static String? _known(List<String> names, String category) {
    final key = foldText(category);
    for (final name in names) {
      if (foldText(name) == key) return name;
    }
    return null;
  }

  static String? _genreOf(String category) {
    if (_known(allGenres, category) case final genre?) return genre;
    final own = _ownGenre.firstMatch(category)?.group(1);
    return own == null ? null : _known(allGenres, own) ?? own;
  }

  static bool isClass(String category) => _known(kinds, category) != null || _genreOf(category) != null;

  /// The category that stores a genre.
  static String categoryOf(String genre) => allGenres.contains(genre) ? genre : '$_prefix$genre';

  /// Those offered by the app, then those the family added, from A to Z.
  static List<String> genresOf(Iterable<BookClass> books) {
    final own = <String, String>{};
    for (final genre in books.expand((b) => b.genres)) {
      if (!allGenres.contains(genre)) own.putIfAbsent(foldText(genre), () => genre);
    }
    return [...allGenres, for (final key in own.keys.toList()..sort()) own[key]!];
  }

  /// A typed name as it is kept: the spelling of [existing] when it is there.
  static String? newGenre(String typed, List<String> existing) {
    final name = typed.trim().replaceAll(RegExp(r'\s+'), ' ');
    if (foldText(name).isEmpty) return null;
    return _known(existing, name) ?? name[0].toUpperCase() + name.substring(1);
  }

  factory BookClass.of(Iterable<String> categories) {
    String? kind;
    final found = <String>{};
    for (final category in categories) {
      kind ??= _known(kinds, category);
      if (_genreOf(category) case final genre? when _known(found.toList(), genre) == null) found.add(genre);
    }
    // Always in the same order, whatever was chosen first.
    return BookClass(kind, {for (final g in genresOf([BookClass(null, found)])) if (found.contains(g)) g});
  }

  /// Keeps what is chosen here and takes the rest from [other].
  BookClass completedBy(BookClass other) =>
      BookClass(kind ?? other.kind, genres.isEmpty ? other.genres : genres);

  /// Publishers that only print manga, whatever the catalogues say.
  static final _mangaPublisher = RegExp(
      r'\b(kana|pika|ki ?oon|kurokawa|kaze|crunchyroll|tonkam|doki ?doki|akata|ototo|taifu|mangetsu|meian|noeve|nobi nobi|manga)\b');
  static final _manga = RegExp(r'\b(mangas?|shou?nen|shou?jo|seinen|josei|manhwa|manhua|webtoon)\b');
  static final _comic = RegExp(r'\b(bandes? dessinees?|bd|comics?|comic books|graphic novels?|romans? graphiques?)\b');
  static const _asian = {'ja', 'jpn', 'ko', 'kor', 'zh', 'chi'};

  static final _genreWords = {
    'SF': RegExp(r'\b(science fiction|sci fi|sf|anticipation|dystopi\w*)\b'),
    'Fantasy': RegExp(r'\bfantasy\b'),
    'Fantastique': RegExp(r'\b(fantastique|paranormal|supernatural|surnaturel)\b'),
    'Policier': RegExp(r'\b(polici\w+|polars?|thrillers?|detectives?|mystery|suspense|roman noir)\b'),
    'Aventure': RegExp(r'\b(aventures?|adventures?)\b'),
    'Historique': RegExp(r'\b(historiques?|historical)\b'),
    'Humour': RegExp(r'\b(humou?r|humoristiques?|humorous)\b'),
    'Horreur': RegExp(r'\b(horreur|horror|epouvante)\b'),
    'Romance': RegExp(r'\b(romance|sentimental\w*|love stories)\b'),
    'Biographie': RegExp(r'\b(biograph\w+|autobiograph\w+)\b'),
    'Cuisine': RegExp(r'\b(cuisine|cooking|cookbooks?|recettes?|gastronomie|patisserie)\b'),
  };

  /// What the catalogues say about a book. Left empty when they say nothing
  /// clear: a wrong type is worse than none.
  factory BookClass.guess(BookSearchResult book) {
    final hints = [for (final c in book.categories) foldText(c)];
    bool any(RegExp pattern) => hints.any(pattern.hasMatch);
    final publisher = foldText(book.publisher ?? '');

    final String? kind;
    if (any(_manga) ||
        _mangaPublisher.hasMatch(publisher) ||
        (any(_comic) && _asian.contains(book.originalLanguage?.toLowerCase()))) {
      kind = 'Manga';
    } else if (any(_comic)) {
      kind = 'BD';
    } else if (any(RegExp(r'^nouvelles$|\brecueil de nouvelles\b|\bshort stories\b'))) {
      kind = 'Nouvelles';
    } else if (any(RegExp(r'\b(juvenile|jeunesse|children s)\b'))) {
      kind = 'Jeunesse';
    } else if (any(RegExp(r'\b(non ?fiction|documentaires?|essais?|biography|cooking)\b'))) {
      kind = 'Documentaire';
    } else if (any(RegExp(r'\b(romans?|fiction|novels?)\b'))) {
      kind = 'Roman';
    } else if (any(_genreWords['Cuisine']!)) {
      kind = 'Documentaire';
    } else {
      kind = null;
    }
    return BookClass(kind, {
      for (final MapEntry(key: genre, value: pattern) in _genreWords.entries)
        if (any(pattern)) genre,
    }.take(3).toSet());
  }
}
