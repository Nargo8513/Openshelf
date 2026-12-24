import 'package:flutter/material.dart';

import '../../services/family_library.dart';
import '../../utils/game_facts.dart';
import '../settings/sections/family_section.dart' show familyText;

/// "2-4 joueurs · 45 min · 10+", from what is known.
String gameSummary(BuildContext context, GameDetails game) {
  final low = game.minPlayers ?? game.maxPlayers;
  final high = game.maxPlayers ?? game.minPlayers;
  return [
    if (low != null)
      low == high
          ? familyText(context, '$low joueur(s)', '$low player(s)')
          : familyText(context, '$low-$high joueurs', '$low-$high players'),
    if (game.minutes case final minutes?) '$minutes min',
    if (game.age case final age?) familyText(context, 'dès $age ans', 'ages $age+'),
  ].join(' · ');
}

/// "Collaboratif · Difficulté 2,3 sur 5 · Idéal à 3 ou 4", then what the game
/// is made of. Only what is known.
List<String> gameFacts(BuildContext context, GameDetails game) {
  String t(String fr, String en) => familyText(context, fr, en);
  return [
    [
      for (final mode in GameMode.values)
        if (game.modes?.contains(mode.name) ?? false) t(mode.fr, mode.en),
      if (game.weight case final weight?) t('Difficulté ${weightText(context, weight)} sur 5', 'Difficulty ${weightText(context, weight)} of 5'),
      if (game.best case final best? when best.isNotEmpty)
        t('Idéal à ${best.split(',').join(' ou ')}', 'Best with ${best.split(',').join(' or ')}'),
    ].join(' · '),
    [for (final kind in GameKind.of(game).take(4)) t(kind.fr, kind.en)].join(', '),
  ].where((s) => s.isNotEmpty).toList();
}

String weightText(BuildContext context, double weight) =>
    weight.toStringAsFixed(1).replaceFirst('.', familyText(context, ',', '.'));

/// What is asked of the games: the players and the time in sight, the rest
/// behind a button.
class GameFilterBar extends StatelessWidget {
  final GameFilter filter;
  final ValueChanged<GameFilter> onChanged;

  /// Shown on the left of the button.
  final Widget? count;

  /// Draws a game to play, among those that fit.
  final VoidCallback? onDraw;
  const GameFilterBar({super.key, required this.filter, required this.onChanged, this.count, this.onDraw});

  @override
  Widget build(BuildContext context) {
    String t(String fr, String en) => familyText(context, fr, en);
    final more = [
      if (filter.mode case final mode?) (t(mode.fr, mode.en), filter.withMode(null)),
      if (filter.level case final level?) (t(level.fr, level.en), filter.withLevel(null)),
      if (filter.forgotten) (t('Jeux oubliés', 'Forgotten games'), filter.withForgotten(false)),
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ChipRow<int>(
          label: t('Joueurs', 'Players'),
          values: const [1, 2, 3, 4, 5, 6, 7, 8],
          text: (v) => '$v',
          selected: filter.players,
          onSelected: (v) => onChanged(filter.withPlayers(v)),
        ),
        ChipRow<int>(
          label: t('Durée', 'Time'),
          values: const [15, 30, 45, 60, 90, 120],
          text: (v) => '≤ $v min',
          selected: filter.minutes,
          onSelected: (v) => onChanged(filter.withMinutes(v)),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 8, 0),
          child: Row(children: [
            Expanded(child: count ?? const SizedBox.shrink()),
            if (onDraw != null)
              IconButton(
                  icon: const Icon(Icons.casino_outlined),
                  tooltip: t('On joue à quoi ?', 'What do we play?'),
                  onPressed: onDraw),
            TextButton.icon(
              onPressed: () => showModalBottomSheet<void>(
                  context: context,
                  isScrollControlled: true,
                  showDragHandle: true,
                  builder: (_) => _FilterSheet(filter, onChanged)),
              icon: const Icon(Icons.filter_list),
              label: Text(more.isEmpty ? t('Filtres', 'Filters') : t('Filtres (${more.length})', 'Filters (${more.length})')),
            ),
          ]),
        ),
        if (more.isNotEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Wrap(spacing: 8, children: [
              for (final (label, without) in more)
                InputChip(
                  visualDensity: VisualDensity.compact,
                  label: Text(label),
                  deleteButtonTooltipMessage: t('Enlever', 'Remove'),
                  onDeleted: () => onChanged(without),
                ),
            ]),
          ),
      ],
    );
  }
}

class _FilterSheet extends StatefulWidget {
  final GameFilter filter;
  final ValueChanged<GameFilter> onChanged;
  const _FilterSheet(this.filter, this.onChanged);

  @override
  State<_FilterSheet> createState() => _FilterSheetState();
}

class _FilterSheetState extends State<_FilterSheet> {
  late GameFilter _filter = widget.filter;

  void _set(GameFilter filter) {
    setState(() => _filter = filter);
    widget.onChanged(filter);
  }

  @override
  Widget build(BuildContext context) {
    String t(String fr, String en) => familyText(context, fr, en);
    final title = Theme.of(context).textTheme.titleSmall;
    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(t('Façon de jouer', 'Way of playing'), style: title),
            Wrap(spacing: 6, children: [
              for (final mode in GameMode.values)
                FilterChip(
                    label: Text(t(mode.fr, mode.en)),
                    selected: _filter.mode == mode,
                    onSelected: (on) => _set(_filter.withMode(on ? mode : null))),
            ]),
            const SizedBox(height: 12),
            Text(t('Difficulté', 'Difficulty'), style: title),
            Wrap(spacing: 6, children: [
              for (final level in GameLevel.values)
                FilterChip(
                    label: Text(t(level.fr, level.en)),
                    selected: _filter.level == level,
                    onSelected: (on) => _set(_filter.withLevel(on ? level : null))),
            ]),
            const SizedBox(height: 12),
            Text(t('Dernière partie', 'Last play'), style: title),
            Wrap(children: [
              FilterChip(
                  label: Text(t('Jamais, ou il y a plus de 6 mois', 'Never, or over 6 months ago')),
                  selected: _filter.forgotten,
                  onSelected: (on) => _set(_filter.withForgotten(on))),
            ]),
            const SizedBox(height: 12),
            Align(
              alignment: Alignment.centerRight,
              child: FilledButton(onPressed: () => Navigator.pop(context), child: Text(t('Voir', 'Show'))),
            ),
          ],
        ),
      ),
    );
  }
}

/// One choice among a few values, or none.
class ChipRow<T> extends StatelessWidget {
  final String label;
  final List<T> values;
  final String Function(T) text;
  final T? selected;
  final ValueChanged<T?> onSelected;
  const ChipRow(
      {super.key,
      required this.label, required this.values, required this.text, required this.selected, required this.onSelected});

  @override
  Widget build(BuildContext context) => SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: Row(
          children: [
            SizedBox(width: 68, child: Text(label)),
            for (final value in values)
              Padding(
                padding: const EdgeInsets.only(right: 6),
                child: ChoiceChip(
                  label: Text(text(value)),
                  selected: selected == value,
                  onSelected: (on) => onSelected(on ? value : null),
                ),
              ),
          ],
        ),
      );
}
