import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../controllers/family_library_controller.dart';
import '../../services/bgg_service.dart';
import '../../services/family_library.dart';
import '../../services/game_lookup_service.dart';
import '../../services/permission_service.dart';
import '../../utils/text_fold.dart';
import '../settings/sections/family_section.dart' show familyText;
import 'bgg_widgets.dart';
import 'family_dialogs.dart' show placeLabel;

/// The expansions of a game that exist, with those we have.
class ExpansionsView extends ConsumerStatefulWidget {
  final int bookId;
  final BggService service;
  const ExpansionsView({super.key, required this.bookId, required this.service});

  @override
  ConsumerState<ExpansionsView> createState() => _ExpansionsViewState();
}

class _ExpansionsViewState extends ConsumerState<ExpansionsView> {
  /// Null while the list is being read.
  Map<int, String>? _all;

  /// Titles in every language, to find ours, read after the list.
  final _details = <int, GameMatch>{};
  bool _reading = true;
  String? _problem;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final library = ref.read(familyLibraryProvider);
    try {
      final item = (await library.load()).items.where((i) => i.book.id == widget.bookId).firstOrNull;
      if (item == null) return;
      final id = item.game.bggId ?? await widget.service.idOf(item.book.title);
      if (!mounted) return;
      if (id == null) {
        setState(() => _problem = familyText(
            context,
            'Ce jeu n\'est pas encore relié à BoardGameGeek. Sur sa fiche, touche le crayon, puis « Compléter avec BoardGameGeek ».',
            'This game is not linked to BoardGameGeek yet. On its record, tap the pencil, then "Complete with BoardGameGeek".'));
        return;
      }
      final game = (await widget.service.details([id]))[id];
      if (game == null) throw StateError('no game $id');
      if (item.game.bggId == null) await BggService.fill(library, item, game);
      if (!mounted) return;
      setState(() => _all = game.expansions);
      final ids = game.expansions.keys.toList();
      for (var i = 0; i < ids.length; i += BggService.maxIds) {
        await Future<void>.delayed(widget.service.pause);
        if (!mounted) return;
        final found = await widget.service.details(ids.skip(i));
        if (!mounted) return;
        setState(() => _details.addAll(found));
      }
    } catch (e) {
      debugPrint('Expansions failed: $e');
      if (mounted) setState(() => _problem = bggProblem(context, e));
    } finally {
      if (mounted) setState(() => _reading = false);
    }
  }

  /// Which of ours is which on the site: by number, else by title.
  Map<int, FamilyItem> _match(List<FamilyItem> ours) {
    final result = <int, FamilyItem>{};
    for (final item in ours) {
      if (item.game.bggId case final id? when _all!.containsKey(id)) result.putIfAbsent(id, () => item);
    }
    for (final item in ours) {
      if (result.values.contains(item)) continue;
      final title = foldText(item.book.title);
      for (final MapEntry(key: id, value: name) in _all!.entries) {
        if (!result.containsKey(id) && [name, ...?_details[id]?.names].any((n) => foldText(n) == title)) {
          result[id] = item;
          break;
        }
      }
    }
    return result;
  }

  Future<void> _open(int id, List<FamilyItem> unknown) async {
    final library = ref.read(familyLibraryProvider);
    final chosen = await showModalBottomSheet<FamilyItem>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (context) => SafeArea(
        child: ListView(shrinkWrap: true, children: [
          for (final item in unknown)
            ListTile(
                leading: const Icon(Icons.link),
                title: Text(familyText(context, 'C\'est « ${item.book.title} »', 'It is "${item.book.title}"')),
                onTap: () => Navigator.pop(context, item)),
          ListTile(
              leading: const Icon(Icons.open_in_new),
              title: Text(familyText(context, 'Voir sur BoardGameGeek', 'See on BoardGameGeek')),
              onTap: () {
                Navigator.pop(context);
                PermissionService.openWebPage('https://boardgamegeek.com/boardgame/$id');
              }),
        ]),
      ),
    );
    if (chosen == null) return;
    final found = _details[id]?.details ?? GameDetails(bggId: id);
    await library.setGame(chosen.book.id, chosen.game.completedBy(found).linkedTo(found));
  }

  @override
  Widget build(BuildContext context) {
    String t(String fr, String en) => familyText(context, fr, en);
    final family = ref.watch(familyDataProvider).value;
    final game = family?.items.where((i) => i.book.id == widget.bookId).firstOrNull;
    final all = _all;
    final children = <Widget>[];
    if (game != null && all != null) {
      final ours = family!.extensionsOf(game);
      final matched = _match(ours);
      final unknown = [for (final i in ours) if (!matched.values.contains(i)) i];
      final ids = all.keys.toList()..sort((a, b) => foldText(all[a]!).compareTo(foldText(all[b]!)));
      final missing = [for (final id in ids) if (!matched.containsKey(id)) id];
      Widget title(String text) => Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
          child: Text(text, style: Theme.of(context).textTheme.titleMedium));
      children.addAll([
        if (all.isEmpty)
          Padding(
            padding: const EdgeInsets.all(16),
            child: Text(t('BoardGameGeek ne connaît aucune extension de ce jeu.',
                'BoardGameGeek knows no expansion of this game.')),
          ),
        if (matched.isNotEmpty) title(t('Dans ta liste (${matched.length})', 'On your list (${matched.length})')),
        for (final id in ids)
          if (matched[id] case final item?)
            ListTile(
                leading: const Icon(Icons.check_circle_outline),
                title: Text(item.book.title),
                subtitle: switch (placeLabel(context, item)) { final place? => Text(place), _ => null }),
        if (all.isNotEmpty && unknown.isNotEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
            child: Text(t(
                'Pas reconnue(s) : ${unknown.map((i) => i.book.title).join(', ')}. Touche leur ligne ci-dessous pour les relier.',
                'Not recognised: ${unknown.map((i) => i.book.title).join(', ')}. Tap their line below to link them.')),
          ),
        if (missing.isNotEmpty) ...[
          title(t('Il vous manque (${missing.length})', 'You do not have (${missing.length})')),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Text(
                t('Titres de BoardGameGeek, promos et mini-extensions comprises.',
                    'Titles of BoardGameGeek, with promos and mini expansions.'),
                style: Theme.of(context).textTheme.bodySmall),
          ),
        ],
        for (final id in missing)
          ListTile(
              title: Text(all[id]!),
              subtitle: switch (_details[id]?.year) { final year? => Text('$year'), _ => null },
              trailing: const Icon(Icons.more_vert),
              onTap: () => _open(id, unknown)),
      ]);
    }
    return Scaffold(
      appBar: AppBar(title: Text(t('Extensions existantes', 'Existing expansions'))),
      body: ListView(
        padding: const EdgeInsets.only(bottom: 32),
        children: [
          if (_reading) const LinearProgressIndicator(),
          if (_problem case final problem?) Padding(padding: const EdgeInsets.all(16), child: Text(problem)),
          ...children,
          const Padding(padding: EdgeInsets.symmetric(horizontal: 16), child: BggCredit()),
        ],
      ),
    );
  }
}
