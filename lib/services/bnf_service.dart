import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import '../models/book_search_result.dart';
import '../utils/text_fold.dart';
import 'database.dart';
import 'http_utils.dart';

/// Catalogue of the Bibliothèque nationale de France: free, without a key,
/// and by far the most complete source for books published in France.
/// Records are UNIMARC (https://www.bnf.fr/fr/unimarc).
class BnfService {
  static const _timeout = Duration(seconds: 12);

  /// Publisher collections that number their books: not a series of volumes.
  static final _publisherCollection = RegExp(
      r"folio|poche|pocket|j'ai lu|points|10[ -/]18|babel|librio|biblioth[eè]que|classiques?|garnier|champs|tel\b|que sais-je|collection",
      caseSensitive: false);

  static String? _isbn13(String isbn) {
    final clean = isbn.replaceAll(RegExp(r'[^0-9Xx]'), '').toUpperCase();
    return clean.length == 13 || clean.length == 10 ? clean : null;
  }

  /// Null when the book is unknown. Throws when the service is unreachable.
  static Future<BookSearchResult?> getByIsbn(String isbn, {http.Client? client}) async {
    final clean = _isbn13(isbn);
    if (clean == null) return null;
    final uri = Uri.https('catalogue.bnf.fr', '/api/SRU', {
      'version': '1.2',
      'operation': 'searchRetrieve',
      'maximumRecords': '5',
      'recordSchema': 'unimarcXchange',
      // A book from before 2007 is only known by its 10 digits, while its
      // barcode has 13.
      'query': ['bib.isbn adj "$clean"', if (_toIsbn10(clean) case final old?) 'bib.isbn adj "$old"'].join(' or '),
    });
    final response = await (client ?? sharedHttpClient).get(uri, headers: kDefaultHeaders).timeout(_timeout);
    if (response.statusCode != 200) throw http.ClientException('HTTP ${response.statusCode}', uri);
    return parse(utf8.decode(response.bodyBytes, allowMalformed: true), clean);
  }

  /// Finds books by title, author or publisher. An author typed as a title is
  /// found too. Throws when the service is unreachable.
  static Future<List<BookSearchResult>> search({String? title, String? author, String? publisher, http.Client? client}) async {
    String clean(String? text) => (text ?? '').replaceAll(RegExp(r'["\\]'), ' ').replaceAll(RegExp(r'\s+'), ' ').trim();
    // "Naruto tome 3": the number is compared afterwards.
    final volume = RegExp(r'[,:;-]?\s*\b(?:tome|t\.|volume|vol\.?|n°)\s*(\d+)\b', caseSensitive: false);
    final number = int.tryParse(volume.firstMatch(title ?? '')?.group(1) ?? '');
    final (name, writer, house) = (clean((title ?? '').replaceAll(volume, ' ')), clean(author), clean(publisher));
    final parts = [
      if (name.isNotEmpty) writer.isEmpty ? '(bib.title all "$name" or bib.author all "$name")' : 'bib.title all "$name"',
      if (writer.isNotEmpty) 'bib.author all "$writer"',
      if (house.isNotEmpty) 'bib.publisher all "$house"',
    ];
    if (name.isEmpty && writer.isEmpty) return const [];
    final uri = Uri.https('catalogue.bnf.fr', '/api/SRU', {
      'version': '1.2',
      'operation': 'searchRetrieve',
      'maximumRecords': '100',
      'recordSchema': 'unimarcXchange',
      'query': '${parts.join(' and ')} and bib.doctype any "a"',
    });
    final response = await (client ?? sharedHttpClient).get(uri, headers: kDefaultHeaders).timeout(_timeout);
    if (response.statusCode != 200) throw http.ClientException('HTTP ${response.statusCode}', uri);
    final found = [
      for (final record in _records(utf8.decode(response.bodyBytes, allowMalformed: true))) ?_parseRecord(record, null),
    ];
    final exact = [if (number != null) for (final r in found) if (r.seriesNumber == number) r];
    return exact.isEmpty ? found : exact;
  }

  /// Every known edition of the volumes of [series], by volume number.
  ///
  /// Of several cycles, only the one named so. Throws when the service is
  /// unreachable.
  static Future<Map<int, List<BookSearchResult>>> getSeries(String series,
      {String? publisher, String? author, http.Client? client}) async {
    final cycles = await getCycles(series, publisher: publisher, author: author, client: client);
    final wanted = foldText(series);
    for (final MapEntry(:key, :value) in cycles.entries) {
      if (foldText(key) == wanted) return value;
    }
    final all = <int, List<BookSearchResult>>{};
    for (final volumes in cycles.values) {
      volumes.forEach((number, editions) => all.putIfAbsent(number, () => []).addAll(editions));
    }
    return all;
  }

  /// The same, for each cycle that starts again at volume 1, by its name:
  /// "Paradis perdu", then "Paradis perdu, psaume 2".
  ///
  /// Searched by title and publisher rather than author, because long series
  /// change authors. Throws when the service is unreachable.
  static Future<Map<String, Map<int, List<BookSearchResult>>>> getCycles(String series,
      {String? publisher, String? author, http.Client? client}) async {
    final (base, part) = _splitCycle(series.trim());
    final wanted = foldText(base);
    final name = base.replaceAll(RegExp(r'["\\]'), ' ').trim();
    if (wanted.isEmpty) return {};
    final house = _mainWord(publisher);
    final writer = _mainWord((author ?? '').split(RegExp('[,;]')).first.trim().split(' ').last);
    final queries = [
      if (house != null) 'bib.title all "$name" and bib.publisher all "$house"',
      if (writer != null) 'bib.title all "$name" and bib.author all "$writer"',
      'bib.title all "$name"',
    ];
    for (final query in queries) {
      final found = <BookSearchResult>[];
      var total = 1;
      for (var start = 1; start <= total && start <= 600; start += 100) {
        final uri = Uri.https('catalogue.bnf.fr', '/api/SRU', {
          'version': '1.2',
          'operation': 'searchRetrieve',
          'startRecord': '$start',
          'maximumRecords': '100',
          'recordSchema': 'unimarcXchange',
          'query': '$query and bib.doctype any "a"',
        });
        final response =
            await (client ?? sharedHttpClient).get(uri, headers: kDefaultHeaders).timeout(const Duration(seconds: 40));
        if (response.statusCode != 200) throw http.ClientException('HTTP ${response.statusCode}', uri);
        final xml = utf8.decode(response.bodyBytes, allowMalformed: true);
        total = int.tryParse(RegExp(r'numberOfRecords>\s*(\d+)').firstMatch(xml)?.group(1) ?? '') ?? 0;
        for (final record in _records(xml)) {
          final result = _parseRecord(record, null);
          final number = result?.seriesNumber;
          if (result == null || number == null) continue;
          final name = foldText(result.series ?? '');
          if (name != wanted && name != foldText(series)) continue;
          // A box of several books is not a volume.
          final extent = RegExp(r'code="a"[^>]*>\s*(\d+)\s*vol', caseSensitive: false);
          final field = RegExp(r'tag="215".*?</(?:\w+:)?datafield>', dotAll: true).firstMatch(record)?.group(0) ?? '';
          if ((int.tryParse(extent.firstMatch(field)?.group(1) ?? '') ?? 1) > 1) continue;
          found.add(result);
        }
      }
      if ({for (final r in found) r.seriesNumber}.length > 1) return _byCycle(base, part, found);
    }
    return {};
  }

  /// Cycles that go on with the same numbers are one series: only those that
  /// share numbers are told apart.
  static Map<String, Map<int, List<BookSearchResult>>> _byCycle(String base, String? part, List<BookSearchResult> found) {
    final parts = <String, String>{'': base};
    final groups = <String, Map<int, List<BookSearchResult>>>{};
    for (final r in found) {
      final key = foldText(r.cycle ?? '');
      parts.putIfAbsent(key, () => '$base, ${r.cycle}');
      groups.putIfAbsent(key, () => {}).putIfAbsent(r.seriesNumber!, () => []).add(r);
    }
    final numbers = [for (final g in groups.values) ...g.keys];
    if (numbers.toSet().length == numbers.length) {
      final all = {for (final g in groups.values) ...g};
      return {part == null ? base : '$base, $part': all};
    }
    final keys = groups.keys.toList()..sort((a, b) => naturalKey(a).compareTo(naturalKey(b)));
    return {
      for (final key in keys)
        parts[key]!: {
          for (final MapEntry(key: number, :value) in groups[key]!.entries)
            number: [for (final r in value) r.copyWith(series: parts[key])],
        },
    };
  }

  /// The name of the series of [found], with its cycle when another one has
  /// the same numbers.
  static Future<BookSearchResult> withCycle(BookSearchResult found, {http.Client? client}) async {
    final (series, cycle) = (found.series, found.cycle);
    if (series == null || cycle == null) return found;
    final cycles =
        await getCycles(series, publisher: found.publisher, author: found.authors.join(', '), client: client);
    final name = '$series, $cycle';
    for (final key in cycles.length > 1 ? cycles.keys : const <String>[]) {
      if (foldText(key) == foldText(name)) return found.copyWith(series: key);
    }
    return found;
  }

  /// One edition per volume, as close as possible to the one of [like]:
  /// earlier volumes came out before it, later ones after.
  static Map<int, BookSearchResult> pickEditions(Map<int, List<BookSearchResult>> volumes, {BookSearchResult? like}) {
    final house = _mainWord(like?.publisher);
    final year = like?.publishYear;
    final number = like?.seriesNumber;
    return {
      for (final MapEntry(:key, :value) in volumes.entries)
        key: value.reduce((a, b) {
          // Higher is better, compared from left to right.
          List<int> score(BookSearchResult r) {
            final y = r.publishYear;
            final int time;
            if (y == null) {
              time = -10000;
            } else if (year == null || number == null) {
              time = y;
            } else if (key <= number) {
              time = y <= year + 1 ? y - year : -1000 - (y - year);
            } else {
              time = y >= year - 1 ? year - y : -1000 - (year - y);
            }
            return [
              r.isbn != null ? 1 : 0,
              house != null && _mainWord(r.publisher) == house ? 1 : 0,
              time,
            ];
          }

          final (x, y) = (score(a), score(b));
          for (var i = 0; i < x.length; i++) {
            if (x[i] != y[i]) return x[i] > y[i] ? a : b;
          }
          return a;
        }),
    };
  }

  /// "les Éditions du Lombard" and "le Lombard" are the same house.
  static String? _mainWord(String? name) {
    final words = foldText(name ?? '')
        .split(RegExp(r'[^\p{L}\p{N}]+', unicode: true))
        .where((w) => w.length > 1 && !const {'le', 'la', 'les', 'du', 'de', 'des', 'ed', 'editions', 'edition', 'editeur'}.contains(w))
        .toList();
    if (words.isEmpty) return null;
    return words.reduce((a, b) => b.length > a.length ? b : a);
  }

  /// Old ISBNs in their current 13-digit form, the one printed as a barcode.
  static String? _toIsbn13(String? isbn) {
    final clean = _isbn13(isbn ?? '');
    if (clean == null || clean.length == 13) return clean;
    final digits = '978${clean.substring(0, 9)}';
    var sum = 0;
    for (var i = 0; i < 12; i++) {
      sum += int.parse(digits[i]) * (i.isEven ? 1 : 3);
    }
    return '$digits${(10 - sum % 10) % 10}';
  }

  static String? _toIsbn10(String isbn) {
    if (isbn.length != 13 || !isbn.startsWith('978')) return null;
    final digits = isbn.substring(3, 12);
    var sum = 0;
    for (var i = 0; i < 9; i++) {
      sum += int.parse(digits[i]) * (10 - i);
    }
    final check = (11 - sum % 11) % 11;
    return '$digits${check == 10 ? 'X' : check}';
  }

  /// "psaume 2", "cycle II" or "deuxième cycle", but not "action-aventure".
  static final _cycle = RegExp(
      r'^(?:(?:cycle|psaume|saison|[ée]poque|partie|livre|arc|acte)\s+(?:\d+|[ivx]+)'
      r'|(?:premi[eè]re?|second[e]?|deuxi[eè]me|troisi[eè]me|quatri[eè]me|cinqui[eè]me|nouveau)\s+'
      r'(?:cycle|psaume|saison|[ée]poque|partie|livre|arc|acte))$',
      caseSensitive: false);

  /// "Paradis perdu, psaume 2" gives the name of the series and its part.
  static (String, String?) _splitCycle(String series) {
    final cut = series.lastIndexOf(RegExp(r'[,:]'));
    if (cut <= 0) return (series, null);
    final tail = series.substring(cut + 1).trim();
    return _cycle.hasMatch(tail) ? (series.substring(0, cut).trim(), tail) : (series, null);
  }

  static Iterable<String> _records(String xml) =>
      RegExp(r'<(\w+:)?record\b[^>]*\bformat=.*?</(\w+:)?record>', dotAll: true).allMatches(xml).map((m) => m.group(0)!);

  static String _text(String xml) => xml
      .replaceAllMapped(RegExp(r'&#(x?)([0-9a-fA-F]+);'),
          (m) => String.fromCharCode(int.parse(m.group(2)!, radix: m.group(1)!.isEmpty ? 10 : 16)))
      .replaceAll('&lt;', '<')
      .replaceAll('&gt;', '>')
      .replaceAll('&quot;', '"')
      .replaceAll('&apos;', "'")
      .replaceAll('&amp;', '&')
      // Control characters that mark the article to skip when sorting.
      .replaceAll(RegExp(r'[\u0080-\u009f]'), '')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();

  static BookSearchResult? parse(String xml, String isbn) {
    for (final record in _records(xml)) {
      final result = _parseRecord(record, isbn);
      if (result != null) return result;
    }
    return null;
  }

  /// [isbn] is the one that was asked for; without it, the record's own.
  static BookSearchResult? _parseRecord(String xml, String? isbn) {
    // Each field: tag, second indicator, then (code, text) pairs.
    final fields = <(String, String, List<(String, String)>)>[];
    for (final m in RegExp(r'<(?:\w+:)?datafield\b([^>]*)>(.*?)</(?:\w+:)?datafield>', dotAll: true).allMatches(xml)) {
      String attribute(String name) => RegExp('\\b$name="([^"]*)"').firstMatch(m.group(1)!)?.group(1) ?? '';
      fields.add((
        attribute('tag'),
        attribute('ind2'),
        [
          for (final s in RegExp(r'<(?:\w+:)?subfield\b[^>]*\bcode="(\w)"[^>]*>(.*?)</(?:\w+:)?subfield>', dotAll: true)
              .allMatches(m.group(2)!))
            (s.group(1)!, _text(s.group(2)!)),
        ],
      ));
    }
    String? sub(List<(String, String)> field, String code) {
      for (final (c, text) in field) {
        if (c == code && text.isNotEmpty) return text;
      }
      return null;
    }

    Iterable<List<(String, String)>> tagged(String tag) => [for (final f in fields) if (f.$1 == tag) f.$3];
    String? first(String tag, String code) {
      for (final field in tagged(tag)) {
        if (sub(field, code) case final text?) return text;
      }
      return null;
    }

    final mainTitle = first('200', 'a');
    if (mainTitle == null) return null;

    final authors = <String>{};
    String? translator;
    for (final (tag, _, field) in fields) {
      if (tag != '700' && tag != '701' && tag != '702') continue;
      final last = sub(field, 'a');
      if (last == null) continue;
      final given = sub(field, 'b');
      final name = given == null ? last : '$given $last';
      final role = sub(field, '4');
      if (role == '730') {
        translator ??= name;
      } else if (role == null || const {'070', '440', '330'}.contains(role)) {
        authors.add(name);
      }
    }
    if (authors.isEmpty) {
      if (first('200', 'f') case final statement?) authors.add(statement);
    }

    // Imprint: 210 in older records, 214 (second indicator 0) in recent ones.
    String? publisher, date;
    for (final (tag, indicator, field) in fields) {
      if (tag != '210' && !(tag == '214' && indicator == '0')) continue;
      publisher ??= sub(field, 'c');
      date ??= sub(field, 'd');
    }
    final year = RegExp(r'(1[5-9]|20)\d\d').firstMatch(date ?? '')?.group(0);
    final pages = RegExp(r'(\d+)\]?\s*p(?:\.|ages?\b)').firstMatch(first('215', 'a') ?? '')?.group(1);

    int? number(String? text) => int.tryParse(RegExp(r'\d+').firstMatch(text ?? '')?.group(0) ?? '');
    String? series;
    int? volume;
    for (final field in tagged('461')) {
      series ??= sub(field, 't');
      volume ??= number(sub(field, 'v'));
    }
    final ownVolume = first('200', 'h');
    if (volume == null && ownVolume != null) {
      series = mainTitle;
      volume = number(ownVolume);
    }
    if (volume == null) {
      for (final field in tagged('225')) {
        final name = sub(field, 'a');
        final n = number(sub(field, 'v'));
        if (name == null || n == null || n > 150 || _publisherCollection.hasMatch(name)) continue;
        series = name;
        volume = n;
        break;
      }
    }
    if (volume == null || volume < 1) series = volume = null;
    // Some records end the name with a full stop.
    if (series != null && series.indexOf('.') == series.length - 1) series = series.substring(0, series.length - 1).trim();
    String? cycle;
    for (final field in tagged('225')) {
      final part = sub(field, 'e');
      if (series != null && part != null && foldText(sub(field, 'a') ?? '') == foldText(series) && _cycle.hasMatch(part)) {
        cycle ??= part;
      }
    }

    final partTitle = first('200', 'i');
    var title = mainTitle;
    if (ownVolume != null) title = '$title, tome ${number(ownVolume) ?? ownVolume}';
    if (partTitle != null) title = '$title : $partTitle';

    final binding = (first('010', 'b') ?? '').toLowerCase();
    return BookSearchResult(
      title: title,
      subtitle: _subtitle(first('200', 'e')),
      authors: authors.toList(),
      isbn: isbn ?? _toIsbn13(first('010', 'a')),
      language: _language(first('101', 'a')),
      originalLanguage: _language(first('101', 'c')),
      translator: translator,
      publisher: publisher,
      pageCount: int.tryParse(pages ?? ''),
      publishYear: int.tryParse(year ?? ''),
      description: first('330', 'a'),
      source: 'BnF',
      format: binding.startsWith('br')
          ? BookFormat.paperback
          : binding.startsWith('rel') || binding.startsWith('cart')
              ? BookFormat.hardcover
              : null,
      series: series,
      seriesNumber: volume,
      cycle: cycle,
      // Form, subjects, class number and publisher's collection: together
      // they often tell the type and the genre.
      categories: {
        for (final tag in const ['606', '608', '610']) ...[for (final field in tagged(tag)) ?sub(field, 'a')],
        ?first('200', 'e'),
        for (final field in tagged('225')) ...[?sub(field, 'a'), ?sub(field, 'e')],
        if ((first('676', 'a') ?? '').startsWith('741.5')) 'bande dessinée',
      }.toList(),
    );
  }

  /// "roman" or "bande dessinée" is a genre, not a subtitle.
  static String? _subtitle(String? text) =>
      text == null || RegExp(r'^(romans?|nouvelles?|récits?|essais?|poèmes|théâtre|bandes? dessinées?|manga)$', caseSensitive: false).hasMatch(text)
          ? null
          : text;

  static String? _language(String? code) => switch (code) {
        'fre' => 'fr',
        'eng' => 'en',
        'ger' => 'de',
        'ita' => 'it',
        'spa' => 'es',
        'jpn' => 'ja',
        'dut' => 'nl',
        'por' => 'pt',
        _ => code,
      };

  /// Name of an existing collection that only differs by its capitals:
  /// the catalogue writes both "One Piece" and "One piece".
  static Future<String?> knownSeries(AppDatabase db, String name) async {
    for (final tag in await db.select(db.tags).get()) {
      if (tag.type == TagType.collection && tag.name.trim().toLowerCase() == name.trim().toLowerCase()) return tag.name;
    }
    return null;
  }
}
