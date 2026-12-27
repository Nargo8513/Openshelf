import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../services/game_lookup_service.dart';
import '../settings/sections/family_section.dart' show familyText;
import 'bgg_widgets.dart';
import 'game_filter_bar.dart' show gameSummary;

/// Lists the games matching a barcode or a name, and returns the chosen one.
class GamePickerView extends ConsumerStatefulWidget {
  /// Null when looking for the details of a game already known.
  final String? code;
  final String title;

  /// Whether a game found nowhere can be added with its name alone.
  final bool byHand;
  final GameLookupService? service;
  const GamePickerView({super.key, this.code, this.title = '', this.byHand = false, this.service});

  @override
  ConsumerState<GamePickerView> createState() => _GamePickerViewState();
}

class _GamePickerViewState extends ConsumerState<GamePickerView> {
  late final _title = TextEditingController(text: widget.title);
  List<GameMatch>? _matches;
  String? _problem;

  /// Only the last search may answer.
  int _asked = 0;

  @override
  void initState() {
    super.initState();
    if (widget.code == null && widget.title.isEmpty) {
      _matches = const [];
    } else {
      _search();
    }
  }

  @override
  void dispose() {
    _title.dispose();
    super.dispose();
  }

  Future<void> _search() async {
    final asked = ++_asked;
    setState(() {
      _matches = null;
      _problem = null;
    });
    final bgg = ref.read(bggServiceProvider);
    final name = _title.text.trim();
    var found = const <GameMatch>[];
    String? problem;
    // A typed name goes to BoardGameGeek, a barcode to GameUPC.
    if (bgg != null && name.isNotEmpty) {
      try {
        found = await bgg.search(name);
      } catch (e) {
        debugPrint('Game search failed: $e');
        if (!mounted) return;
        problem = bggProblem(context, e);
      }
    }
    if (found.isEmpty && widget.code != null) {
      try {
        found = await (widget.service ?? GameLookupService()).find(widget.code!, title: name);
      } catch (e) {
        debugPrint('Game lookup failed: $e');
        if (!mounted) return;
        problem ??= familyText(context, 'La base de jeux ne répond pas. Tape le nom et ajoute-le à la main.',
            'The game database is not responding. Type the name and add it by hand.');
      }
      if (bgg != null && problem == null && found.isNotEmpty) {
        try {
          found = await bgg.withDetails(found);
        } catch (e) {
          debugPrint('Game details failed: $e');
          if (!mounted) return;
          problem = bggProblem(context, e);
        }
      }
    }
    if (!mounted || asked != _asked) return;
    setState(() {
      _matches = found;
      _problem = problem;
    });
  }

  @override
  Widget build(BuildContext context) {
    String t(String fr, String en) => familyText(context, fr, en);
    final matches = _matches;
    final code = widget.code;
    final name = _title.text.trim();
    final byName = ref.watch(bggServiceProvider) != null;
    return Scaffold(
      appBar: AppBar(title: Text(t('Rechercher un jeu', 'Search a game'))),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          TextField(
            controller: _title,
            autofocus: code == null && widget.title.isEmpty,
            textCapitalization: TextCapitalization.sentences,
            textInputAction: TextInputAction.search,
            onSubmitted: (text) => text.trim().isEmpty ? null : _search(),
            onChanged: (_) => setState(() {}),
            decoration: InputDecoration(
              labelText: t('Nom du jeu', 'Game name'),
              suffixIcon: IconButton(
                  tooltip: t('Chercher', 'Search'),
                  icon: const Icon(Icons.search),
                  onPressed: name.isEmpty ? null : _search),
            ),
          ),
          const SizedBox(height: 16),
          if (matches == null)
            const Padding(padding: EdgeInsets.all(32), child: Center(child: CircularProgressIndicator()))
          else ...[
            if (_problem ?? _hint(matches, byName: byName) case final text?)
              Padding(padding: const EdgeInsets.only(bottom: 8), child: Text(text)),
            for (final match in matches)
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: SizedBox(
                  width: 56,
                  height: 56,
                  child: switch (match.thumbnailUrl ?? match.imageUrl) {
                    final url? => Image.network(url,
                        fit: BoxFit.cover, cacheWidth: 168, errorBuilder: (_, _, _) => const Icon(Icons.casino_outlined)),
                    null => const Icon(Icons.casino_outlined),
                  },
                ),
                title: Text(match.year == null ? match.name : '${match.name} (${match.year})'),
                subtitle: switch (gameSummary(context, match.details)) { '' => null, final text => Text(text) },
                onTap: () => Navigator.pop(context, match),
              ),
          ],
          if (widget.byHand && name.isNotEmpty) ...[
            const SizedBox(height: 8),
            Align(
              alignment: Alignment.centerLeft,
              child: OutlinedButton(
                  onPressed: () => Navigator.pop(context, GameMatch(name, null, 0)),
                  child: Text(t('Ajouter à la main', 'Add by hand'))),
            ),
          ],
          const SizedBox(height: 24),
          if (code != null) Text('GameUPC', style: Theme.of(context).textTheme.bodySmall),
          const BggCredit(),
        ],
      ),
    );
  }

  /// What to do when there is nothing to choose from.
  String? _hint(List<GameMatch> matches, {required bool byName}) {
    String t(String fr, String en) => familyText(context, fr, en);
    if (matches.isNotEmpty) return null;
    if (!byName) {
      return [
        t('La recherche par nom demande un token BoardGameGeek sur ce téléphone : Réglages > Recherche.',
            'Searching by name needs a BoardGameGeek token on this phone: Settings > Search.'),
        if (widget.byHand) t('Sans lui, tape le nom et ajoute le jeu à la main.', 'Without it, type the name and add the game by hand.'),
      ].join(' ');
    }
    // Nothing was asked yet.
    if (_asked == 0) return null;
    return t('Aucun jeu trouvé. Essaie un autre nom, par exemple le nom anglais.', 'No game found. Try another name.');
  }
}
