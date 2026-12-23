import 'dart:math' show min;

import '../services/database.dart';
import '../services/family_library.dart';

/// The books that can be drawn when we do not know what to read.
class BookDraw {
  /// Not read yet and at hand. With [home], those of another house are left
  /// out. A series only offers its next volume, and none while one is being
  /// read.
  static List<FamilyItem> atHand(FamilyData data, {String? home}) {
    final books = [
      for (final i in data.items)
        if (!i.isGame &&
            i.book.status == ReadingStatus.wantToRead &&
            (i.place == ItemPlace.borrowed ||
                (i.place == ItemPlace.owned &&
                    (home == null || i.home == null || FamilyLibrary.sameLabel(i.home!, home)))))
          i,
    ];
    final ids = {for (final i in books) i.book.id};
    final out = <int>{};
    for (final series in data.series) {
      final reading = series.volumes.values.any((v) => v.any((i) => i.book.status == ReadingStatus.reading));
      final numbers = [
        for (final MapEntry(key: number, value: copies) in series.volumes.entries)
          if (!series.readByMe.contains(number) && copies.any((i) => ids.contains(i.book.id))) number,
      ];
      final next = reading || numbers.isEmpty ? null : numbers.reduce(min);
      for (final MapEntry(key: number, value: copies) in series.volumes.entries) {
        final kept = number == next ? copies.firstWhere((i) => ids.contains(i.book.id)).book.id : null;
        out.addAll([for (final i in copies) if (i.book.id != kept) i.book.id]);
      }
    }
    return [for (final i in books) if (!out.contains(i.book.id)) i];
  }

  static bool fits(FamilyItem item, {String? kind, String? genre}) =>
      (kind == null || item.classes.kind == kind) && (genre == null || item.classes.genres.contains(genre));
}
