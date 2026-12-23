import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../controllers/family_library_controller.dart';
import '../../controllers/library_grouping_controller.dart';
import '../../services/family_library.dart';
import '../../utils/game_draw.dart';
import '../../utils/game_facts.dart';
import '../settings/sections/family_section.dart' show familyText;
import 'drawn_card.dart';
import 'game_filter_bar.dart';

/// "What do we play?": draws a game for this many players and this time.
class GameDrawView extends ConsumerStatefulWidget {
  final GameFilter filter;
  const GameDrawView({super.key, this.filter = const GameFilter()});

  @override
  ConsumerState<GameDrawView> createState() => _GameDrawViewState();
}

class _GameDrawViewState extends ConsumerState<GameDrawView> {
  final _draw = GameDraw();
  late GameFilter _filter = widget.filter;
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
        if (_filter.fits(g, extensions: extensions(g), now: DateTime.now())) g,
    ];
    final unknown = games.where(_filter.lacksDetails).length;
    final drawn = fitting.where((g) => g.book.id == _drawn).firstOrNull;
    final players = _filter.players;
    final needed = drawn == null || players == null || drawn.game.playableBy(players)
        ? null
        : GameDraw.extensionFor(players, extensions(drawn));

    return Scaffold(
      appBar: AppBar(title: Text(t('On joue à quoi ?', 'What do we play?'))),
      body: ListView(
        padding: const EdgeInsets.only(bottom: 32),
        children: [
          const SizedBox(height: 8),
          GameFilterBar(filter: _filter, onChanged: (filter) => setState(() => _filter = filter)),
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
                  DrawnCard(drawn, lines: [
                    gameSummary(context, drawn.game),
                    ...gameFacts(context, drawn.game).take(1),
                    if (!_hereOnly) drawn.home ?? '',
                    if (needed != null)
                      t('À $players, avec l\'extension ${needed.book.title}',
                          'With $players, use the expansion ${needed.book.title}'),
                  ]),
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
                      t('$unknown jeu(x) laissé(s) de côté : cette information n\'est pas encore remplie.',
                          '$unknown game(s) left out: this information is not filled in yet.'),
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
