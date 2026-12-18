import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import '../models/book_search_result.dart';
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
      'query': 'bib.isbn adj "$clean"',
    });
    final response = await (client ?? sharedHttpClient).get(uri, headers: kDefaultHeaders).timeout(_timeout);
    if (response.statusCode != 200) throw http.ClientException('HTTP ${response.statusCode}', uri);
    return parse(utf8.decode(response.bodyBytes, allowMalformed: true), clean);
  }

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
    for (final record in RegExp(r'<(\w+:)?record\b[^>]*\bformat=.*?</(\w+:)?record>', dotAll: true).allMatches(xml)) {
      final result = _parseRecord(record.group(0)!, isbn);
      if (result != null) return result;
    }
    return null;
  }

  static BookSearchResult? _parseRecord(String xml, String isbn) {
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
    final pages = RegExp(r'(\d+)\s*p(?:\.|ages?\b)').firstMatch(first('215', 'a') ?? '')?.group(1);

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

    final partTitle = first('200', 'i');
    var title = mainTitle;
    if (ownVolume != null) title = '$title, tome ${number(ownVolume) ?? ownVolume}';
    if (partTitle != null) title = '$title : $partTitle';

    final binding = (first('010', 'b') ?? '').toLowerCase();
    return BookSearchResult(
      title: title,
      subtitle: _subtitle(first('200', 'e')),
      authors: authors.toList(),
      isbn: isbn,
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
