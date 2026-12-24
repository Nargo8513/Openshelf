import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../services/family_library.dart';
import '../../widgets/book_cover.dart';
import '../book_detail/book_detail_view.dart';
import '../settings/sections/family_section.dart' show familyText;
import 'family_view.dart' show openPile;
import 'pile_view.dart' show startBook;

/// My pile at the top of the library: the next book, ready to be started, then
/// the covers of the others.
class PileShelf extends ConsumerWidget {
  static const _coverHeight = 126.0;
  static const _titleHeight = 40.0;

  final List<FamilyItem> pile;
  const PileShelf(this.pile, {super.key});

  /// The button and three lines of text, or the large cover.
  static double _bodyOf(BuildContext context) {
    final scaler = MediaQuery.textScalerOf(context);
    final text = scaler.scale(16) * 2.6 + scaler.scale(12) * 1.5 + 8 + _buttonOf(context);
    return text > _coverHeight ? text : _coverHeight;
  }

  static double _buttonOf(BuildContext context) => 26 + MediaQuery.textScalerOf(context).scale(14);

  /// Known in advance: the letters of the library count on it.
  static double heightOf(BuildContext context) =>
      MediaQuery.textScalerOf(context).scale(_titleHeight) + _bodyOf(context) + 26;

  void _open(BuildContext context, FamilyItem item) =>
      Navigator.push(context, MaterialPageRoute<void>(builder: (_) => BookDetailView(book: item.book)));

  Widget _cover(FamilyItem item, double height) => BookCover(
      coverPath: item.book.coverPath,
      coverUrl: item.book.coverUrl,
      author: item.book.author,
      width: height * 2 / 3,
      height: height,
      borderRadius: BorderRadius.circular(8));

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    String t(String fr, String en) => familyText(context, fr, en);
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final body = _bodyOf(context);
    final next = pile.first;
    final small = _coverHeight * 0.78;

    Widget first(double width) => SizedBox(
          width: width,
          child: InkWell(
            borderRadius: BorderRadius.circular(6),
            onTap: () => _open(context, next),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                _cover(next, _coverHeight),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(next.book.title,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontSize: 16, height: 1.3, fontWeight: FontWeight.w600)),
                      Text(
                          next.advisedBy == null
                              ? next.book.author
                              : t('Conseillé par ${next.advisedBy}', 'Advised by ${next.advisedBy}'),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: 12, height: 1.5, color: colors.onSurfaceVariant)),
                      const SizedBox(height: 8),
                      SizedBox(
                        height: _buttonOf(context),
                        child: FilledButton(
                          style: FilledButton.styleFrom(
                              padding: const EdgeInsets.symmetric(horizontal: 14),
                              minimumSize: Size.zero,
                              tapTargetSize: MaterialTapTargetSize.shrinkWrap),
                          onPressed: () => startBook(context, ref, next.book.id),
                          child: Text(t('Commencer à lire', 'Start reading'),
                              maxLines: 1, overflow: TextOverflow.ellipsis),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        );

    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Material(
        color: colors.surfaceContainerHigh,
        borderRadius: BorderRadius.circular(14),
        clipBehavior: Clip.antiAlias,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            InkWell(
              onTap: () => openPile(context),
              child: SizedBox(
                height: MediaQuery.textScalerOf(context).scale(_titleHeight),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  child: Row(children: [
                    Expanded(
                      child: Text(t('Ma pile', 'My pile'),
                          style: theme.textTheme.titleMedium
                              ?.copyWith(color: colors.onPrimaryContainer, fontWeight: FontWeight.bold)),
                    ),
                    Text(t('Tout voir (${pile.length})', 'See all (${pile.length})'), style: theme.textTheme.bodySmall),
                    const Icon(Icons.chevron_right, size: 20),
                  ]),
                ),
              ),
            ),
            SizedBox(
              height: body + 14,
              child: LayoutBuilder(
                builder: (context, constraints) => ListView.separated(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.fromLTRB(12, 0, 12, 14),
                  itemCount: pile.length,
                  separatorBuilder: (_, _) => const SizedBox(width: 10),
                  itemBuilder: (context, index) {
                    if (index == 0) {
                      // Part of the following cover shows that there is more.
                      final room = constraints.maxWidth - 24;
                      return first((pile.length == 1 ? room : room - 58).clamp(200, 420).toDouble());
                    }
                    final item = pile[index];
                    return Align(
                      alignment: Alignment.bottomCenter,
                      child: Semantics(
                        button: true,
                        label: item.book.title,
                        child: InkWell(
                          borderRadius: BorderRadius.circular(6),
                          onTap: () => _open(context, item),
                          child: _cover(item, small),
                        ),
                      ),
                    );
                  },
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
