import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import 'family_library.dart';
import 'http_utils.dart';

class GameMatch {
  final String name;
  final String? imageUrl;
  final int confidence;

  /// Its number on BoardGameGeek.
  final int? id;
  final String? thumbnailUrl;
  final int? year;
  final String designers;
  final GameDetails details;

  /// Every title it was sold under, in all languages.
  final List<String> names;

  /// The expansions of this game on BoardGameGeek, by number.
  final Map<int, String> expansions;
  const GameMatch(this.name, this.imageUrl, this.confidence,
      {this.id,
      this.thumbnailUrl,
      this.year,
      this.designers = '',
      this.details = const GameDetails(),
      this.names = const [],
      this.expansions = const {}});

  /// Keeps the name, often the one in the language that was searched.
  GameMatch completedBy(GameMatch? other) => other == null
      ? this
      : GameMatch(name, other.imageUrl ?? imageUrl, confidence,
          id: id, thumbnailUrl: other.thumbnailUrl, year: other.year, designers: other.designers, details: other.details,
          names: other.names, expansions: other.expansions);
}

/// Finds board games by barcode with GameUPC (https://gameupc.com), a
/// community database. This is its public test access, with the key published
/// in its own examples: it may change or be limited one day.
class GameLookupService {
  static const _headers = {'x-api-key': 'test_test_test_test_test', 'User-Agent': kUserAgent};

  final http.Client _client;
  GameLookupService({http.Client? client}) : _client = client ?? sharedHttpClient;

  /// Empty when the game is unknown. Throws when the service is unreachable.
  Future<List<GameMatch>> find(String barcode, {String? title}) async {
    var code = barcode.replaceAll(RegExp(r'\D'), '');
    // A 13-digit code starting with 0 is a 12-digit American one.
    if (code.length == 13 && code.startsWith('0')) code = code.substring(1);
    final search = title?.trim() ?? '';
    final uri = Uri.https('api.gameupc.com', '/test/upc/$code', search.isEmpty ? null : {'search': search});
    final response = await _client.get(uri, headers: _headers).timeout(const Duration(seconds: 20));
    if (response.statusCode == 404) return const [];
    if (response.statusCode != 200) throw http.ClientException('HTTP ${response.statusCode}', uri);
    return parse(utf8.decode(response.bodyBytes));
  }

  static List<GameMatch> parse(String body) {
    final root = jsonDecode(body);
    if (root is! Map) return const [];
    final matches = <GameMatch>[];
    for (final entry in root['bgg_info'] is List ? root['bgg_info'] as List : const []) {
      if (entry is! Map || entry['name'] is! String) continue;
      final image = entry['image_url'] ?? entry['thumbnail_url'];
      final confidence = entry['confidence'];
      matches.add(GameMatch(
        entry['name'] as String,
        image is String && image.startsWith('https://') ? image : null,
        confidence is num ? confidence.round() : 0,
        id: int.tryParse('${entry['id']}'),
      ));
    }
    matches.sort((a, b) => b.confidence.compareTo(a.confidence));
    return matches.take(20).toList();
  }
}
