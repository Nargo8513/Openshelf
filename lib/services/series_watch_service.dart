import 'dart:math';

import 'package:flutter/foundation.dart' show debugPrint;

import 'family_library.dart';
import 'series_check_service.dart';

/// Looks once a week for new volumes of our series, and puts them on the wish
/// list. The date of the check is shared, so only one phone does it.
class SeriesWatchService {
  static const every = Duration(days: 7);

  final FamilyLibrary library;
  final SeriesCheckService checker;

  /// Stays gentle with free public services.
  final Duration pause;
  const SeriesWatchService(this.library, this.checker, {this.pause = const Duration(seconds: 3)});

  /// Ours, still running, and not checked for a week.
  static bool isDue(SeriesInfo s, DateTime now) =>
      !s.finished &&
      !s.follow.stopped &&
      s.owned.isNotEmpty &&
      // Its name stays on this phone.
      s.volumes.values.any((v) => v.any((i) => i.isOwned && !i.isPrivate)) &&
      (s.follow.checked == null || now.difference(s.follow.checked!) >= every);

  /// Returns the number of new volumes. Stops at the first failure: without a
  /// network, the others would fail too.
  Future<int> run({int limit = 60, bool Function()? active}) async {
    var added = 0;
    final due = [for (final s in (await library.load()).series) if (isDue(s, library.now())) s].take(limit).toList();
    for (final (i, series) in due.indexed) {
      if (i > 0) await Future<void>.delayed(pause);
      if (!(active?.call() ?? true)) break;
      try {
        added += await check(series);
      } catch (e) {
        debugPrint('Checking a series failed: $e');
        break;
      }
    }
    return added;
  }

  /// Completes what is known, and never lowers what was typed.
  Future<int> check(SeriesInfo series) async {
    final found = await checker.check(series.name, author: series.author, manga: series.isManga);
    final last = series.owned.fold(0, max);
    final published = found.published;
    final from = max(last, series.follow.seen);
    final fresh = {
      if (published != null)
        for (final n in found.numbers)
          if (n > from && n <= published && n - last < 200 && !series.volumes.containsKey(n)) n,
    };
    var added = 0;
    if (fresh.isNotEmpty) {
      added = await library.addVolumes(series.name,
          author: series.author,
          from: fresh.reduce(min),
          to: fresh.reduce(max),
          read: false,
          wish: true,
          only: fresh,
          category: FamilyLibrary.newVolumeCategory);
    }
    final total = published != null && published > (series.total ?? 0) ? max(published, last) : series.total;
    if (total != series.total || found.finished) {
      await library.setSeries(series.name, total: total, finished: series.finished || found.finished);
    }
    await library.setFollow(series.name,
        seen: max(from, published ?? 0),
        checked: library.now(),
        published: published,
        source: [if (published != null) 'BnF', if (found.over != null) 'AniList'].join(', '));
    return added;
  }
}
