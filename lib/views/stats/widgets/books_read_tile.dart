import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../controllers/books_controller.dart';
import '../../../controllers/reading_log_controller.dart';
import '../../../controllers/undated_reads_controller.dart';
import '../../../services/database.dart';
import '../../../l10n/l10n_extension.dart';
import '../../settings/sections/family_section.dart' show familyText;
import 'stats_period.dart';

/// Reads finished in a period. Each finished read counts (a reread is
/// another book read); partial rereads of some sections do not.
class BooksReadTile extends ConsumerWidget {
  final StatWidgetConfig config;
  const BooksReadTile({super.key, required this.config});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final live = liveStatConfig(ref, config);
    final period = StatsPeriod.fromConfig(live.config, fallback: StatsPeriod.thisYear);
    final games = ref.watch(gameIdsProvider).value ?? const <int>{};
    final dated = ref.watch(allReadHistoryProvider).value
        ?.where((h) =>
            h.finishedAt != null && h.sections == null && !games.contains(h.bookId) && period.contains(h.finishedAt!))
        .length;
    final undated = ref.watch(undatedReadsProvider)?.length;
    final count = dated == null || undated == null ? null : dated + (period == StatsPeriod.allTime ? undated : 0);

    return PeriodNumberTile(
      title: context.l10n.statsBooksReadTitle,
      icon: Icons.task_alt,
      value: count == null ? '…' : '$count',
      // Says why volumes added in bulk are not in this number.
      caption: period != StatsPeriod.allTime && (undated ?? 0) > 0
          ? familyText(context, '+ $undated sans date', '+ $undated undated')
          : context.l10n.statsBooksReadSub,
      config: live,
      period: period,
    );
  }
}
