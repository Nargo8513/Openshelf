import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../controllers/family_library_controller.dart';
import '../../controllers/library_grouping_controller.dart';
import '../../services/family_library.dart';
import '../../utils/game_draw.dart';
import '../../widgets/book_cover.dart';
import '../book_detail/book_detail_view.dart';
import '../settings/sections/family_section.dart' show familyText;
import 'games_view.dart';

/// "What do we play?": draws a game for this many players and this time.
class GameDrawView extends ConsumerStatefulWidget {
  final int? players;
  final int? minutes;
  const GameDrawView({super.key, this.players, this.minutes});

  @override
  ConsumerState<GameDrawView> createState() => _GameDrawViewState();
}

class _GameDrawViewState extends ConsumerState<GameDrawView> {
  final _draw = GameDraw();
  late int? _players = widget.players;
  late int? _minutes = widget.minutes;
  bool _hereOnly = true;
  int? _drawn;

  @override
  Widget build(BuildContext context) {
    String t(String fr, String en) => familyText(context, fr, en);
    final family = ref.watch(familyDataProvider).value;
    final items = family?.items;
    final here = ref.watch(hereProvider);
    if (family == null || items == null) {
      return Scaffold(appBar: AppBar(), body: const Center(child: CircularProgressIndicator()));
    }
    final everywhere = GameDraw.atHand(items);
    final near = GameDraw.atHand(items, home: here);
    final games = _hereOnly ? near : everywhere;
    // Expansions that are at home with their game.
    List<FamilyItem> extensions(FamilyItem g) => [
          for (final e in family.extensionsOf(g))
            if (e.place == ItemPlace.owned || e.place == ItemPlace.borrowed) e,
        ];
    final fitting = [
      for (final g in games)
        if (GameDraw.fits(g, players: _players, minutes: _minutes, extensions: extensions(g))) g,
    ];
    final unknown = games.where((g) => GameDraw.lacksDetails(g, players: _players, minutes: _minutes)).length;
    final drawn = fitting.where((g) => g.book.id == _drawn).firstOrNull;
    final players = _players;
    final needed = drawn == null || players == null || drawn.game.playableBy(players)
        ? null
        : GameDraw.extensionFor(players, extensions(drawn));
    final theme = Theme.of(context);

    return Scaffold(
      appBar: AppBar(title: Text(t('On joue à quoi ?', 'What do we play?'))),
      body: ListView(
        padding: const EdgeInsets.only(bottom: 32),
        children: [
          const SizedBox(height: 8),
          ChipRow<int>(
            label: t('Joueurs', 'Players'),
            values: const [1, 2, 3, 4, 5, 6, 7, 8],
            text: (v) => '$v',
            selected: _players,
            onSelected: (v) => setState(() => _players = v),
          ),
          ChipRow<int>(
            label: t('Durée', 'Time'),
            values: const [15, 30, 45, 60, 90, 120],
            text: (v) => '≤ $v min',
            selected: _minutes,
            onSelected: (v) => setState(() => _minutes = v),
          ),
          // Only worth asking when some games are in the other house.
          if (everywhere.length != near.length)
            SwitchListTile(
              title: Text(t('Seulement les jeux ${here.toLowerCase()}', 'Only the games here: $here')),
              value: _hereOnly,
              onChanged: (v) => setState(() => _hereOnly = v),
            ),
          Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              children: [
                if (drawn != null) ...[
                  InkWell(
                    borderRadius: BorderRadius.circular(12),
                    onTap: () => Navigator.push(
                        context, MaterialPageRoute<void>(builder: (_) => BookDetailView(book: drawn.book))),
                    child: Padding(
                      padding: const EdgeInsets.all(8),
                      child: Column(
                        children: [
                          BookCover(
                              coverPath: drawn.book.coverPath,
                              coverUrl: drawn.book.coverUrl,
                              width: 200,
                              height: 200,
                              borderRadius: BorderRadius.circular(12)),
                          const SizedBox(height: 16),
                          Text(drawn.book.title, style: theme.textTheme.headlineSmall, textAlign: TextAlign.center),
                          Text(
                              [
                                gameSummary(context, drawn.game),
                                if (!_hereOnly) ?drawn.home,
                                if (needed != null)
                                  t('À $players, avec l\'extension ${needed.book.title}',
                                      'With $players, use the expansion ${needed.book.title}'),
                              ].where((s) => s.isNotEmpty).join('\n'),
                              textAlign: TextAlign.center),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),
                ],
                FilledButton.icon(
                  onPressed: fitting.isEmpty || (fitting.length == 1 && drawn != null)
                      ? null
                      : () {
                          HapticFeedback.mediumImpact();
                          setState(() => _drawn = _draw.next(fitting, current: drawn)?.book.id);
                        },
                  icon: const Icon(Icons.casino_outlined),
                  label: Text(drawn == null ? t('Tirer un jeu', 'Draw a game') : t('Un autre', 'Another one')),
                ),
                const SizedBox(height: 12),
                Text(
                  [
                    switch (fitting.length) {
                      0 => t('Aucun jeu ne correspond.', 'No matching game.'),
                      1 => t('1 jeu correspond.', '1 matching game.'),
                      final n => t('$n jeux correspondent.', '$n matching games.'),
                    },
                    if (unknown > 0)
                      t('$unknown jeu(x) laissé(s) de côté : joueurs ou durée pas encore remplis.',
                          '$unknown game(s) left out: players or time not filled in yet.'),
                  ].join('\n'),
                  textAlign: TextAlign.center,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
