import 'dart:convert';

import 'package:drift/drift.dart' show Value;
import 'package:http/http.dart' as http;

import '../utils/text_fold.dart';
import 'cover_service.dart';
import 'database.dart';
import 'family_library.dart';
import 'game_lookup_service.dart';
import 'http_utils.dart';

/// BoardGameGeek did not accept the token.
class BggTokenException implements Exception {
  const BggTokenException();
  @override
  String toString() => 'BoardGameGeek token refused';
}

/// Board games from the BoardGameGeek XML API. The token belongs to a
/// registered application: it is typed in the settings, never in the code.
class BggService {
  static const maxIds = 20;

  final String token;
  final http.Client _client;
  final Duration pause;

  /// [pause] separates the requests, as the API asks for few of them.
  BggService(this.token, {http.Client? client, this.pause = const Duration(seconds: 2)})
      : _client = client ?? sharedHttpClient;

  Future<String> _get(String path, Map<String, String> query) async {
    final uri = Uri.https('boardgamegeek.com', '/xmlapi2/$path', query);
    for (var attempt = 0;; attempt++) {
      final response = await _client.get(uri, headers: {
        'User-Agent': kUserAgent,
        'Authorization': 'Bearer $token',
      }).timeout(const Duration(seconds: 20));
      final code = response.statusCode;
      if (code == 200) return utf8.decode(response.bodyBytes, allowMalformed: true);
      if (code == 401 || code == 403) throw const BggTokenException();
      // Too many requests, or an answer still being prepared.
      if ((code != 202 && code != 429) || attempt == 2) throw http.ClientException('HTTP $code', uri);
      await Future<void>.delayed(pause * (attempt + 2));
    }
  }

  /// Games whose name contains [name], in any language, closest first.
  Future<List<GameMatch>> search(String name) async {
    final found = parseSearch(await _get('search', {'query': name, 'type': 'boardgame'}));
    final wanted = foldText(name);
    int rank(GameMatch g) => foldText(g.name) == wanted ? 0 : (foldText(g.name).startsWith(wanted) ? 1 : 2);
    found.sort((a, b) {
      final byRank = rank(a).compareTo(rank(b));
      return byRank != 0 ? byRank : a.name.length.compareTo(b.name.length);
    });
    return withDetails(found.take(maxIds).toList());
  }

  /// The only game called exactly [name], or null when there is none or a doubt.
  Future<int?> idOf(String name) async {
    final wanted = foldText(name);
    final ids = {
      for (final g in parseSearch(await _get('search', {'query': name, 'type': 'boardgame', 'exact': '1'})))
        if (foldText(g.name) == wanted) g.id!,
    };
    return ids.length == 1 ? ids.single : null;
  }

  Future<Map<int, GameMatch>> details(Iterable<int> ids) async =>
      parseThings(await _get('thing', {'id': ids.take(maxIds).join(',')}));

  /// The same games with their players, time, age and picture.
  Future<List<GameMatch>> withDetails(List<GameMatch> games) async {
    final ids = [for (final g in games) ?g.id];
    if (ids.isEmpty) return games;
    final things = await details(ids);
    return [for (final g in games) g.completedBy(things[g.id])];
  }

  /// Fills what is missing in [items] and returns how many games changed.
  /// Nothing already typed is replaced.
  Future<int> complete(FamilyLibrary library, List<FamilyItem> items,
      {void Function(int done)? onProgress, bool Function()? stopped}) async {
    var changed = 0;
    final found = <int, List<FamilyItem>>{};
    Future<void> flush() async {
      if (found.isEmpty) return;
      final things = await details(found.keys);
      for (final MapEntry(key: id, value: games) in found.entries) {
        final thing = things[id];
        if (thing == null) continue;
        for (final item in games) {
          if (await fill(library, item, thing)) changed++;
        }
      }
      found.clear();
      await Future<void>.delayed(pause);
    }

    for (final (i, item) in items.indexed) {
      if (stopped?.call() ?? false) break;
      onProgress?.call(i + 1);
      final id = await idOf(item.book.title);
      if (id != null) (found[id] ??= []).add(item);
      await Future<void>.delayed(pause);
      if (found.length == maxIds) await flush();
    }
    await flush();
    return changed;
  }

  static bool isIncomplete(FamilyItem item) =>
      item.isGame && ((item.game.minPlayers ?? item.game.maxPlayers) == null || item.game.minutes == null || item.game.age == null);

  static Future<bool> fill(FamilyLibrary library, FamilyItem item, GameMatch found) async {
    final db = library.db;
    final (book, game) = (item.book, item.game);
    final merged = game.completedBy(found.details);
    final author = book.author.trim().isEmpty && found.designers.isNotEmpty;
    final cover = (book.coverPath ?? '').isEmpty && (book.coverUrl ?? '').isEmpty && found.imageUrl != null;
    final details = merged.minPlayers != game.minPlayers ||
        merged.maxPlayers != game.maxPlayers ||
        merged.minutes != game.minutes ||
        merged.age != game.age;
    if (!details && !author && !cover) return false;
    if (author || cover) {
      final path = cover ? await CoverService.saveCoverFromUrl(found.imageUrl!, shouldCrop: false) : null;
      await (db.update(db.books)..where((b) => b.id.equals(book.id))).write(BooksCompanion(
        author: author ? Value(found.designers) : const Value.absent(),
        coverUrl: cover ? Value(found.imageUrl) : const Value.absent(),
        coverPath: path == null ? const Value.absent() : Value(path),
      ));
    }
    if (details) await library.setGame(book.id, merged);
    return true;
  }

  static final _item = RegExp(r'<item\b([^>]*)>(.*?)</item>', dotAll: true);

  static String? _attribute(String tag, String name) {
    final value = RegExp('\\b$name="([^"]*)"').firstMatch(tag)?.group(1);
    return value == null ? null : _text(value);
  }

  static String _text(String xml) => xml
      .replaceAllMapped(RegExp(r'&#(x?)([0-9a-fA-F]+);'),
          (m) => String.fromCharCode(int.parse(m.group(2)!, radix: m.group(1)!.isEmpty ? 10 : 16)))
      .replaceAll('&lt;', '<')
      .replaceAll('&gt;', '>')
      .replaceAll('&quot;', '"')
      .replaceAll('&apos;', "'")
      .replaceAll('&amp;', '&')
      .trim();

  static List<GameMatch> parseSearch(String xml) {
    final games = <int, GameMatch>{};
    for (final m in _item.allMatches(xml)) {
      final id = int.tryParse(_attribute(m.group(1)!, 'id') ?? '');
      final tag = RegExp(r'<name\b[^>]*>').firstMatch(m.group(2)!)?.group(0);
      final name = tag == null ? null : _attribute(tag, 'value');
      if (id == null || name == null || name.isEmpty) continue;
      games.putIfAbsent(id, () => GameMatch(name, null, 0, id: id));
    }
    return games.values.toList();
  }

  static Map<int, GameMatch> parseThings(String xml) {
    final games = <int, GameMatch>{};
    for (final m in _item.allMatches(xml)) {
      final id = int.tryParse(_attribute(m.group(1)!, 'id') ?? '');
      if (id == null) continue;
      final body = m.group(2)!;
      // The site writes 0 when nobody filled the value in.
      int? number(String tag) {
        final found = RegExp('<$tag\\b[^>]*>').firstMatch(body)?.group(0);
        final value = int.tryParse(found == null ? '' : _attribute(found, 'value') ?? '');
        return value == null || value <= 0 || value > 999 ? null : value;
      }

      String? address(String tag) {
        final value = _text(RegExp('<$tag>(.*?)</$tag>', dotAll: true).firstMatch(body)?.group(1) ?? '');
        return value.startsWith('https://') ? value : null;
      }

      final names = [for (final n in RegExp(r'<name\b[^>]*>').allMatches(body)) n.group(0)!];
      final primary = names.where((n) => _attribute(n, 'type') == 'primary').firstOrNull ?? names.firstOrNull;
      games[id] = GameMatch(
        primary == null ? '' : _attribute(primary, 'value') ?? '',
        address('image'),
        0,
        id: id,
        thumbnailUrl: address('thumbnail'),
        year: _year(body),
        designers: [
          for (final link in RegExp(r'<link\b[^>]*>').allMatches(body))
            if (_attribute(link.group(0)!, 'type') == 'boardgamedesigner' &&
                _attribute(link.group(0)!, 'value') != '(Uncredited)')
              ?_attribute(link.group(0)!, 'value'),
        ].join(', '),
        details: GameDetails(
            minPlayers: number('minplayers'),
            maxPlayers: number('maxplayers'),
            minutes: number('playingtime'),
            age: number('minage')),
      );
    }
    return games;
  }

  static int? _year(String body) {
    final tag = RegExp(r'<yearpublished\b[^>]*>').firstMatch(body)?.group(0);
    final year = int.tryParse(tag == null ? '' : _attribute(tag, 'value') ?? '');
    return year == null || year <= 0 ? null : year;
  }
}
