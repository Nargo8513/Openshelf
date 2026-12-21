import '../services/family_library.dart';
import 'text_fold.dart';

/// Names and numbers offered when separate books are put in a series.
class SeriesGuess {
  static final _volume =
      RegExp(r'[\s,:(–-]*\b(?:tomes?|t|vol(?:ume)?s?|livre|n[°o])\s*\.?\s*(\d{1,3})\b', caseSensitive: false);
  static final _last = RegExp(r'[\s,:(#–-]+(\d{1,3})\s*\)?\s*$');

  /// "Naruto, tome 12" and "Naruto 12" both give 12.
  static int? numberIn(String title) {
    final text = (_volume.firstMatch(title) ?? _last.firstMatch(title))?.group(1);
    final number = int.tryParse(text ?? '');
    return number == null || number < 1 ? null : number;
  }

  /// The title without its number and what follows.
  static String _stem(String title) {
    final match = _volume.firstMatch(title) ?? _last.firstMatch(title);
    final text = match == null ? title : title.substring(0, match.start);
    return text.replaceAll(RegExp(r'[\s,:(–-]+$'), '').trim();
  }

  /// The series some of them are already in, or what their titles share.
  static String name(List<FamilyItem> items) {
    for (final i in items) {
      final name = i.book.collectionName?.trim() ?? '';
      if (name.isNotEmpty) return name;
    }
    if (items.isEmpty) return '';
    final stems = [for (final i in items) _stem(i.book.title).split(RegExp(r'\s+'))];
    final shared = <String>[];
    for (final (n, word) in stems.first.indexed) {
      if (!stems.every((s) => s.length > n && foldText(s[n]) == foldText(word))) break;
      shared.add(word);
    }
    return shared.join(' ').replaceAll(RegExp(r'[\s,:(–-]+$'), '').trim();
  }

  /// A number for each book: the one it has, then the one in its title, then
  /// the first free one, by year and title.
  static Map<int, int> numbers(List<FamilyItem> items) {
    final result = <int, int>{};
    final used = <int>{};
    for (final i in items) {
      final known = i.book.collectionNumber ?? numberIn(i.book.title);
      if (known != null && used.add(known)) result[i.book.id] = known;
    }
    final left = [for (final i in items) if (!result.containsKey(i.book.id)) i]
      ..sort((a, b) {
        final byYear = (a.book.publishYear ?? 9999).compareTo(b.book.publishYear ?? 9999);
        return byYear != 0 ? byYear : foldText(a.book.title).compareTo(foldText(b.book.title));
      });
    var next = 1;
    for (final i in left) {
      while (used.contains(next)) {
        next++;
      }
      used.add(next);
      result[i.book.id] = next;
    }
    return result;
  }
}
