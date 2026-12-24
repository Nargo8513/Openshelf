import 'package:flutter/material.dart';

import '../../services/permission_service.dart';
import '../../utils/game_rules.dart';
import '../../utils/score_sheets.dart';
import '../settings/sections/family_section.dart' show familyText;
import 'akropolis_pad.dart';

/// A short reminder of the rules over the score sheet, and links to read more.
Future<void> showGameRules(BuildContext context, ScoreSheet sheet, String title) => showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      useSafeArea: true,
      builder: (context) {
        final rules = GameRules.of(sheet);
        final french = familyText(context, 'fr', 'en') == 'fr';
        final theme = Theme.of(context);
        final links = [
          if (rules != null) for (final l in rules.links) (french ? l.fr : l.en, l.url),
          (
            familyText(context, 'Chercher les règles sur le Web', 'Search the Web for the rules'),
            GameRules.searchUrl(title, french: french)
          ),
        ];
        return DraggableScrollableSheet(
          expand: false,
          initialChildSize: rules == null ? .4 : .7,
          maxChildSize: .95,
          builder: (context, scroll) => ListView(
            controller: scroll,
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
            children: [
              Text(familyText(context, 'Rappel des règles', 'Reminder of the rules'), style: theme.textTheme.titleLarge),
              if (rules == null)
                Padding(
                  padding: const EdgeInsets.only(top: 12),
                  child: Text(familyText(context, 'Pas encore de rappel pour ce jeu.', 'No reminder for this game yet.')),
                )
              else ...[
                if (sheet == ScoreSheet.akropolis) const AkropolisGuide(),
                for (final part in french ? rules.fr : rules.en) ...[
                  const SizedBox(height: 16),
                  Text(part.title, style: theme.textTheme.titleMedium?.copyWith(color: theme.colorScheme.onPrimaryContainer)),
                  for (final line in part.text.split('\n'))
                    Padding(padding: const EdgeInsets.only(top: 4), child: Text(line)),
                ],
              ],
              const SizedBox(height: 16),
              for (final (name, url) in links)
                Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: TextButton.icon(
                      onPressed: () => PermissionService.openWebPage(url),
                      icon: const Icon(Icons.open_in_new, size: 18),
                      label: Text(name)),
                ),
            ],
          ),
        );
      },
    );
