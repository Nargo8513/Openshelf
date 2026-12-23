import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../controllers/family_library_controller.dart';
import '../../controllers/library_grouping_controller.dart';
import '../../services/family_library.dart';
import '../../utils/book_classes.dart';
import '../../utils/book_draw.dart';
import '../../utils/game_draw.dart';
import '../settings/sections/family_section.dart' show familyText;
import 'drawn_card.dart';
import 'game_filter_bar.dart' show ChipRow;
import 'pile_view.dart' show startBook;

/// "What do we read?": draws a book not read yet, of a type or a genre.
class BookDrawView extends ConsumerStatefulWidget {
  const BookDrawView({super.key});

  @override
  ConsumerState<BookDrawView> createState() => _BookDrawViewState();
}

class _BookDrawViewState extends ConsumerState<BookDrawView> {
  final _draw = GameDraw();
  String? _kind;
  String? _genre;
  bool _hereOnly = true;
  int? _drawn;

  @override
  Widget build(BuildContext context) {
    String t(String fr, String en) => familyText(context, fr, en);
    final family = ref.watch(familyDataProvider).value;
    final here = ref.watch(hereProvider);
    if (family == null) {
      return Scaffold(appBar: AppBar(), body: const Center(child: CircularProgressIndicator()));
    }
    final everywhere = BookDraw.atHand(family);
    final near = BookDraw.atHand(family, home: here);
    final books = _hereOnly ? near : everywhere;
    final fitting = [for (final b in books) if (BookDraw.fits(b, kind: _kind, genre: _genre)) b];
    // Only what can give something.
    final kinds = {for (final b in books) ?b.classes.kind, ?_kind};
    final genres = {
      for (final b in books)
        if (BookDraw.fits(b, kind: _kind)) ...b.classes.genres,
      ?_genre,
    };
    final drawn = fitting.where((b) => b.book.id == _drawn).firstOrNull;
    return Scaffold(
      appBar: AppBar(title: Text(t('On lit quoi ?', 'What do we read?'))),
      body: ListView(
        padding: const EdgeInsets.only(bottom: 32),
        children: [
          const SizedBox(height: 8),
          if (kinds.isNotEmpty)
            ChipRow<String>(
              label: 'Type',
              values: [for (final k in BookClass.kinds) if (kinds.contains(k)) k],
              text: (v) => v,
              selected: _kind,
              onSelected: (v) => setState(() => _kind = v),
            ),
          if (genres.isNotEmpty)
            ChipRow<String>(
              label: 'Genre',
              values: [for (final g in BookClass.genresOf([BookClass(null, genres)])) if (genres.contains(g)) g],
              text: (v) => v,
              selected: _genre,
              onSelected: (v) => setState(() => _genre = v),
            ),
          // Only worth asking when some books are in the other house.
          if (everywhere.length != near.length)
            SwitchListTile(
              title: Text(t('Seulement les livres ${here.toLowerCase()}', 'Only the books here: $here')),
              value: _hereOnly,
              onChanged: (v) => setState(() => _hereOnly = v),
            ),
          Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              children: [
                if (drawn != null) ...[
                  DrawnCard(drawn, height: 220, lines: [
                    drawn.book.author,
                    drawn.classes.label,
                    if (!_hereOnly) drawn.home ?? '',
                  ]),
                  const SizedBox(height: 16),
                  FilledButton.icon(
                      onPressed: () => startBook(context, ref, drawn.book.id),
                      icon: const Icon(Icons.play_arrow),
                      label: Text(t('Commencer à lire', 'Start reading'))),
                  const SizedBox(height: 8),
                ],
                _drawButton(fitting, drawn),
                const SizedBox(height: 12),
                Text(
                  switch (fitting.length) {
                    0 => t('Aucun livre à lire ne correspond.', 'No matching book to read.'),
                    1 => t('1 livre à lire.', '1 book to read.'),
                    final n => t('$n livres à lire. D\'une série, seul le prochain tome est proposé.',
                        '$n books to read. Of a series, only the next volume is offered.'),
                  },
                  textAlign: TextAlign.center,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _drawButton(List<FamilyItem> fitting, FamilyItem? drawn) {
    final draw = fitting.isEmpty || (fitting.length == 1 && drawn != null)
        ? null
        : () {
            HapticFeedback.mediumImpact();
            setState(() => _drawn = _draw.next(fitting, current: drawn)?.book.id);
          };
    const icon = Icon(Icons.casino_outlined);
    return drawn == null
        ? FilledButton.icon(onPressed: draw, icon: icon, label: Text(familyText(context, 'Tirer un livre', 'Draw a book')))
        : OutlinedButton.icon(onPressed: draw, icon: icon, label: Text(familyText(context, 'Un autre', 'Another one')));
  }
}
