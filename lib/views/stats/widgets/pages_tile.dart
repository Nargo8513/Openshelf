import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../controllers/books_controller.dart';
import '../../../controllers/reading_log_controller.dart';
import '../../../controllers/undated_reads_controller.dart';
import '../../../services/database.dart';
import '../../../l10n/l10n_extension.dart';
import 'stats_period.dart';

/// Pages read, over all time (every read's progress, as before) or over a
/// period (the reading log, which dates each stretch of pages).
class PagesTile extends ConsumerWidget {
  final StatWidgetConfig config;
  const PagesTile({super.key, required this.config});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final live = liveStatConfig(ref, config);
    final period = StatsPeriod.fromConfig(live.config);

    final games = ref.watch(gameIdsProvider).value ?? const <int>{};
    final books = ref.watch(statsBooksProvider).value;
    final history = ref.watch(allReadHistoryProvider).value;
    final int? pages;
    if (books == null || history == null) {
      pages = null;
    } else if (period == StatsPeriod.allTime) {
      pages = allPagesRead(books, history, games: games);
    } else {
      final logs = ref.watch(allReadingLogsProvider).value;
      pages = logs == null ? null : periodPagesRead(books, history, logs, period.contains, games: games);
    }

    return PeriodNumberTile(
      title: context.l10n.statsPagesTitle,
      icon: Icons.menu_book,
      value: pages == null ? '…' : formatStatNumber(pages),
      caption: context.l10n.statsPagesSub,
      config: live,
      period: period,
    );
  }
}

/// 1234 → 1.2k, as the pages widget always showed large totals.
String formatStatNumber(int n) => n >= 1000 ? '${(n / 1000).toStringAsFixed(1)}k' : '$n';
