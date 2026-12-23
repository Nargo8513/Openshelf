import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../controllers/app_settings_controller.dart';
import '../../controllers/family_library_controller.dart';
import '../../services/bgg_service.dart';
import '../../services/permission_service.dart';
import '../settings/sections/family_section.dart' show familyText;

/// Null while no token is saved on this phone.
final bggServiceProvider = Provider<BggService?>((ref) {
  final token = ref.watch(appSettingsProvider.select((s) => s.bggToken));
  return token == null || token.isEmpty ? null : BggService(token);
});

String bggProblem(BuildContext context, Object error) => error is BggTokenException
    ? familyText(context, 'BoardGameGeek refuse le token. Vérifie-le dans Réglages > Recherche.',
        'BoardGameGeek refused the token. Check it in Settings > Search.')
    : familyText(context, 'BoardGameGeek ne répond pas. Réessaie plus tard.',
        'BoardGameGeek is not responding. Try again later.');

/// The logo that BoardGameGeek asks for, with its link. Its dark letters need
/// a white background, whatever the theme.
class BggCredit extends StatelessWidget {
  const BggCredit({super.key});

  @override
  Widget build(BuildContext context) => Align(
        alignment: Alignment.centerLeft,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: Material(
            color: Colors.white,
            borderRadius: BorderRadius.circular(8),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: () => PermissionService.openWebPage('https://boardgamegeek.com/'),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                child: Image.asset('assets/images/powered_by_bgg.png',
                    height: 36, semanticLabel: 'Powered by BoardGameGeek'),
              ),
            ),
          ),
        ),
      );
}

/// Fills the missing details of every game.
class CompleteGamesButton extends ConsumerStatefulWidget {
  const CompleteGamesButton({super.key});

  @override
  ConsumerState<CompleteGamesButton> createState() => _CompleteGamesButtonState();
}

class _CompleteGamesButtonState extends ConsumerState<CompleteGamesButton> {
  String? _progress;
  bool _stop = false;

  Future<void> _run(BggService service) async {
    final messenger = ScaffoldMessenger.of(context);
    final library = ref.read(familyLibraryProvider);
    setState(() {
      _stop = false;
      _progress = '…';
    });
    String message;
    try {
      final games = (await library.load()).items.where(BggService.isIncomplete).toList();
      final changed = await service.complete(library, games,
          onProgress: (done) {
            if (mounted) setState(() => _progress = '$done / ${games.length}');
          },
          stopped: () => _stop || !mounted);
      if (!mounted) return;
      message = games.isEmpty
          ? familyText(context, 'Tous les jeux sont déjà complets.', 'Every game is already complete.')
          : familyText(
              context,
              '$changed jeu(x) complété(s) sur ${games.length}. Pour les autres : Modifier le jeu > BoardGameGeek.',
              '$changed of ${games.length} game(s) completed. For the others: Edit game > BoardGameGeek.');
    } catch (e) {
      debugPrint('Completing games failed: $e');
      if (!mounted) return;
      message = bggProblem(context, e);
    }
    setState(() => _progress = null);
    messenger.showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context) {
    final service = ref.watch(bggServiceProvider);
    if (service == null) return const SizedBox.shrink();
    final progress = _progress;
    if (progress != null) {
      return Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)),
          const SizedBox(width: 12),
          Text(progress),
          TextButton(onPressed: () => _stop = true, child: Text(familyText(context, 'Arrêter', 'Stop'))),
        ],
      );
    }
    return OutlinedButton.icon(
      onPressed: () => _run(service),
      icon: const Icon(Icons.auto_fix_high_outlined),
      label: Text(familyText(context, 'Compléter tous les jeux', 'Complete all games')),
    );
  }
}

/// Where the token is typed, on each phone.
class BggTokenCard extends ConsumerStatefulWidget {
  const BggTokenCard({super.key});

  @override
  ConsumerState<BggTokenCard> createState() => _BggTokenCardState();
}

class _BggTokenCardState extends ConsumerState<BggTokenCard> {
  late final _token = TextEditingController(text: ref.read(appSettingsProvider).bggToken ?? '');
  bool _hidden = true;

  @override
  void dispose() {
    _token.dispose();
    super.dispose();
  }

  void _save() {
    // Pasted with its header name, or cut by line breaks.
    final value =
        _token.text.replaceFirst(RegExp(r'^\s*Bearer\s+', caseSensitive: false), '').replaceAll(RegExp(r'\s'), '');
    _token.text = value;
    ref.read(appSettingsProvider.notifier).setBggToken(value.isEmpty ? null : value);
    FocusScope.of(context).unfocus();
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(value.isEmpty
            ? familyText(context, 'Token retiré', 'Token removed')
            : familyText(context, 'Token enregistré sur ce téléphone', 'Token saved on this phone'))));
  }

  @override
  Widget build(BuildContext context) {
    String t(String fr, String en) => familyText(context, fr, en);
    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(t('Jeux de société : BoardGameGeek', 'Board games: BoardGameGeek'),
                style: Theme.of(context).textTheme.titleSmall),
            const SizedBox(height: 4),
            Text(t(
                'Donne les joueurs, la durée, la difficulté, le type et l\'image des jeux. Le token se crée sur '
                    'boardgamegeek.com/applications et reste sur ce téléphone.',
                'Gives the players, time, difficulty, type and picture of games. The token is created on '
                    'boardgamegeek.com/applications and stays on this phone.')),
            const SizedBox(height: 12),
            TextField(
              controller: _token,
              obscureText: _hidden,
              autocorrect: false,
              enableSuggestions: false,
              decoration: InputDecoration(
                labelText: 'Token BoardGameGeek',
                suffixIcon: IconButton(
                    tooltip: t('Afficher ou masquer', 'Show or hide'),
                    icon: Icon(_hidden ? Icons.visibility_outlined : Icons.visibility_off_outlined),
                    onPressed: () => setState(() => _hidden = !_hidden)),
              ),
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                FilledButton(onPressed: _save, child: Text(t('Enregistrer', 'Save'))),
                const CompleteGamesButton(),
              ],
            ),
            const BggCredit(),
          ],
        ),
      ),
    );
  }
}
