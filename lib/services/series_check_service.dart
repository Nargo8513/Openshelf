import 'dart:convert';
import 'dart:math';

import 'package:http/http.dart' as http;

import '../utils/text_fold.dart';
import 'bnf_service.dart';
import 'http_utils.dart';

/// What the catalogues know about the length of a series.
class SeriesCheck {
  /// Highest volume of the French edition, at the BnF.
  final int? published;

  /// Volumes of the original edition, once it is over.
  final int? original;

  /// Whether the original edition is over. Null when nobody knows.
  final bool? over;

  /// Volumes the BnF really has.
  final Set<int> numbers;
  const SeriesCheck({this.published, this.original, this.over, this.numbers = const {}});

  bool get isEmpty => published == null && over == null;

  /// Finished here too: over where it comes from, and every volume is out.
  bool get finished => over == true && published != null && original != null && published! >= original!;
}

/// Looks for the number of volumes of a series: at the BnF, and on AniList
/// for manga. Only an offer: the reader confirms.
class SeriesCheckService {
  final http.Client _client;

  /// Replaceable in tests.
  final Future<Set<int>> Function(String series, String author)? volumes;
  SeriesCheckService({http.Client? client, this.volumes}) : _client = client ?? sharedHttpClient;

  Future<SeriesCheck> check(String series, {String author = '', bool manga = false}) async {
    Object? failure;
    var known = const <int>{};
    try {
      known = await (volumes?.call(series, author) ??
          BnfService.getSeries(series, author: author).then((found) => found.keys.toSet()));
    } catch (e) {
      failure = e;
    }
    SeriesCheck? origin;
    if (manga) {
      try {
        origin = await _aniList(series);
      } catch (e) {
        failure ??= e;
      }
    }
    final result = SeriesCheck(
        published: highest(known, original: origin?.original),
        original: origin?.original,
        over: origin?.over,
        numbers: known);
    if (result.isEmpty && failure != null) throw failure;
    return result;
  }

  /// A lone number far above the others is a year or a mistake.
  static int? highest(Set<int> numbers, {int? original}) {
    final sorted = [for (final n in numbers) if (n > 0) n]..sort();
    if (sorted.isEmpty) return null;
    var last = sorted.first;
    for (final n in sorted.skip(1)) {
      if (n > last + 10 && n > last * 2 && (original == null || n > original)) break;
      last = n;
    }
    return last;
  }

  Future<SeriesCheck?> _aniList(String series) async {
    const query = r'query ($name: String) { Page(perPage: 8) { media(search: $name, type: MANGA) '
        '{ status volumes format title { romaji english native } synonyms } } }';
    final uri = Uri.https('graphql.anilist.co', '/');
    final response = await _client
        .post(uri,
            headers: {'Content-Type': 'application/json', 'Accept': 'application/json', 'User-Agent': kUserAgent},
            body: jsonEncode({'query': query, 'variables': {'name': series}}))
        .timeout(const Duration(seconds: 20));
    if (response.statusCode == 404) return null;
    if (response.statusCode != 200) throw http.ClientException('HTTP ${response.statusCode}', uri);
    return parseAniList(utf8.decode(response.bodyBytes), series);
  }

  /// Only a series with exactly this name counts, never a similar one.
  static SeriesCheck? parseAniList(String body, String series) {
    final root = jsonDecode(body);
    final page = root is Map && root['data'] is Map ? (root['data'] as Map)['Page'] : null;
    final media = page is Map && page['media'] is List ? page['media'] as List : const [];
    final wanted = foldText(series);
    final found = <SeriesCheck>[];
    for (final m in media) {
      if (m is! Map || m['format'] == 'NOVEL' || m['format'] == 'ONE_SHOT') continue;
      final titles = [
        if (m['title'] case final Map title) ...title.values,
        if (m['synonyms'] case final List synonyms) ...synonyms,
      ];
      if (!titles.any((t) => t is String && foldText(t) == wanted)) continue;
      final over = switch (m['status']) {
        'FINISHED' => true,
        'RELEASING' || 'HIATUS' || 'NOT_YET_RELEASED' => false,
        _ => null,
      };
      if (over == null) continue;
      final volumes = m['volumes'];
      found.add(SeriesCheck(original: over && volumes is int && volumes > 0 ? volumes : null, over: over));
    }
    if (found.isEmpty) return null;
    // Two series of the same name: nothing is sure.
    if (found.length > 1 && found.any((f) => f.over != found.first.over || f.original != found.first.original)) return null;
    return found.first;
  }

  /// What to write in the form: never less than what we already have.
  static int? total(SeriesCheck check, {required int? stored, required int last}) {
    final numbers = [?check.published, ?stored, if (last > 0) last];
    return check.published == null ? stored : numbers.reduce(max);
  }
}
