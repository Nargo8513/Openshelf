import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../controllers/family_library_controller.dart';
import '../../utils/game_records.dart';
import '../../widgets/book_cover.dart';
import '../book_detail/book_detail_view.dart';
import '../settings/sections/family_section.dart' show familyText;

/// Who wins, what is played the most, and the best scores.
class GameRecordsView extends ConsumerWidget {
  const GameRecordsView({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    String t(String fr, String en) => familyText(context, fr, en);
    final plays = ref.watch(allPlaysProvider).value;
    final family = ref.watch(familyDataProvider).value;
    final theme = Theme.of(context);
    final records = plays == null || family == null ? null : GameRecords.of(plays, family.items);
    Widget title(String text) =>
        Padding(padding: const EdgeInsets.fromLTRB(16, 16, 16, 4), child: Text(text, style: theme.textTheme.titleMedium));
    String played(int n) => n == 1 ? t('1 partie', '1 play') : t('$n parties', '$n plays');
    return Scaffold(
      appBar: AppBar(title: Text(t('Palmarès', 'Hall of fame'))),
      body: records == null
          ? const Center(child: CircularProgressIndicator())
          : records.games.isEmpty
              ? Padding(
                  padding: const EdgeInsets.all(32),
                  child: Text(
                      t('Aucune partie notée. Ouvre la fiche d\'un jeu, puis touche « Compter les points » ou « Noter une partie ».',
                          'No play recorded. Open the record of a game, then tap "Keep score" or "Record a play".'),
                      textAlign: TextAlign.center),
                )
              : ListView(
                  padding: const EdgeInsets.only(bottom: 32),
                  children: [
                    if (records.players.isNotEmpty) title(t('Victoires', 'Wins')),
                    for (final p in records.players)
                      ListTile(
                        visualDensity: VisualDensity.compact,
                        leading: Icon(Icons.emoji_events,
                            color: p.wins > 0 && p.wins == records.players.first.wins ? const Color(0xFFD9A520) : theme.colorScheme.outlineVariant),
                        title: Text(p.name),
                        subtitle: Text(played(p.plays)),
                        trailing: Text('${p.wins}', style: theme.textTheme.titleLarge),
                      ),
                    title(t('Les plus joués', 'Most played')),
                    for (final r in records.games)
                      ListTile(
                        leading: BookCover(
                            coverPath: r.game.book.coverPath,
                            coverUrl: r.game.book.coverUrl,
                            width: 48,
                            height: 48,
                            borderRadius: BorderRadius.circular(6)),
                        title: Text(r.game.book.title, maxLines: 2, overflow: TextOverflow.ellipsis),
                        subtitle: r.best == null
                            ? null
                            : Text(t('Meilleur score : ${r.best!.points}, ${r.best!.name}',
                                'Best score: ${r.best!.points}, ${r.best!.name}')),
                        trailing: Text(played(r.plays)),
                        onTap: () => Navigator.push(context,
                            MaterialPageRoute<void>(builder: (_) => BookDetailView(book: r.game.book))),
                      ),
                  ],
                ),
    );
  }
}
