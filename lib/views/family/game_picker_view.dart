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
    if (!mounted) return;
    setState(() {
      _matches = found;
      _problem = problem;
    });
  }

  @override
  Widget build(BuildContext context) {
    final matches = _matches;
    final problem = _problem;
    final code = widget.code;
    return Scaffold(
      appBar: AppBar(title: Text(familyText(context, 'Jeu de société', 'Board game'))),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          if (matches == null)
            const Padding(padding: EdgeInsets.all(32), child: Center(child: CircularProgressIndicator()))
          else ...[
            if (problem != null || matches.isEmpty)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Text(problem ??
                    (code == null && _title.text.trim().isEmpty
                        ? familyText(context, 'Tape le nom du jeu.', 'Type the name of the game.')
                        : widget.byHand
                        ? familyText(context, 'Jeu inconnu. Tape son nom pour le chercher ou l\'ajouter.',
                            'Unknown game. Type its name to search or add it.')
                        : familyText(context, 'Aucun jeu trouvé. Essaie un autre nom, par exemple le nom anglais.',
                            'No game found. Try another name.'))),
              ),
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
            const SizedBox(height: 16),
            TextField(
              controller: _title,
              textInputAction: TextInputAction.search,
              onSubmitted: (_) => _search(),
              onChanged: (_) => setState(() {}),
              decoration: InputDecoration(labelText: familyText(context, 'Nom du jeu', 'Game name')),
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 8, runSpacing: 8,
              children: [
                FilledButton.tonal(
                    onPressed: _title.text.trim().isEmpty ? null : _search,
                    child: Text(familyText(context, 'Chercher ce nom', 'Search this name'))),
                if (widget.byHand)
                  OutlinedButton(
                      onPressed: _title.text.trim().isEmpty
                          ? null
                          : () => Navigator.pop(context, GameMatch(_title.text.trim(), null, 0)),
                      child: Text(familyText(context, 'Ajouter à la main', 'Add by hand'))),
              ],
            ),
            const SizedBox(height: 24),
            if (code != null) Text('GameUPC', style: Theme.of(context).textTheme.bodySmall),
            const BggCredit(),
          ],
        ],
      ),
    );
  }
}
