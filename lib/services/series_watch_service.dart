import 'dart:math';

import 'package:flutter/foundation.dart' show debugPrint;

import '../utils/text_fold.dart';
import 'family_library.dart';
import 'family_trash.dart';
import 'series_check_service.dart';

/// Puts on the wish list what our series lack: the new volumes, looked for
/// once a week, and the older ones we never had. The date of the check is
/// shared, so only one phone does it.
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
      s.isShared &&
      (s.follow.checked == null || now.difference(s.follow.checked!) >= every);

  /// Returns the number of new volumes. Stops at the first failure: without a
  /// network, the others would fail too.
  Future<int> run({int limit = 60, bool Function()? active}) async {
    var added = await fillGaps();
    final due = [for (final s in (await library.load()).series) if (isDue(s, library.now())) s].take(limit).toList();
    var checked = false;
    for (final (i, series) in due.indexed) {
      if (i > 0) await Future<void>.delayed(pause);
      if (!(active?.call() ?? true)) break;
      try {
        added += await check(series);
        checked = true;
      } catch (e) {
        debugPrint('Checking a series failed: $e');
        break;
      }
    }
    // A catalogue may know volume 114 and not 113.
    if (checked) added += await fillGaps();
    return added;
  }

  /// Offers the volumes that "Missing" shows, without asking anybody. Each one
  /// only once: what was thrown away does not come back.
  Future<int> fillGaps() async {
    final trashed = await FamilyTrash.volumes(library.db);
    var added = 0;
    for (final series in (await library.load()).series) {
      if (!series.isShared) continue;
      // Noted for good, because the trash is emptied.
      await library.setOffered(series.name, trashed[foldText(series.name)] ?? const {});
      if (series.follow.stopped) continue;
      final known = await library.offered(series.name);
      final first = series.owned.reduce(min);
      final gaps = [
        for (final n in series.missing)
          // Of a magazine that starts here at number 500, nobody said that we
          // want the others.
          if ((series.total != null || n > first) && !series.volumes.containsKey(n) && !known.contains(n)) n,
      ];
      if (gaps.isEmpty) continue;
      added += await _offer(series, {for (final n in gaps) if (n - gaps.first < 200) n});
    }
    return added;
  }

  Future<int> _offer(SeriesInfo series, Set<int> numbers) async {
    final added = await library.addVolumes(series.name,
        author: series.author,
        from: numbers.reduce(min),
        to: numbers.reduce(max),
        read: false,
        wish: true,
        only: numbers,
        category: FamilyLibrary.newVolumeCategory);
    await library.setOffered(series.name, numbers);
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
    final added = fresh.isEmpty ? 0 : await _offer(series, fresh);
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
