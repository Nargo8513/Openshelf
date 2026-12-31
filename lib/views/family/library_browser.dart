import 'dart:math' show max;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../controllers/app_settings_controller.dart';
import '../../controllers/book_selection_controller.dart';
import '../../controllers/books_controller.dart';
import '../../controllers/display_preferences_controller.dart';
import '../../models/display_preferences.dart';
import '../../services/database.dart';
import '../../theme/app_theme.dart';
import '../../utils/book_groups.dart';
import '../../utils/text_fold.dart';
import '../../widgets/book_cover.dart';
import '../book_detail/book_detail_view.dart';
import '../settings/sections/family_section.dart' show familyText;
import 'group_books_view.dart';

/// Cards for series, authors and single books, with letters to jump to.
class LibraryBrowser extends ConsumerStatefulWidget {
  final List<BookGroup> groups;

  /// Shows a heading per letter and the letters on the side. Only makes sense
  /// for groups sorted by name.
  final bool letters;

  /// Writes the volume number on each cover.
  final bool numbered;
  final bool byAuthor;
  final ScrollController? scrollController;

  /// Shown above the first card, and scrolls away with it. Its height has to
  /// be known, to jump to a letter.
  final (Widget, double)? header;
  const LibraryBrowser(
      {super.key,
      required this.groups,
      this.letters = false,
      this.numbered = false,
      this.byAuthor = false,
      this.scrollController,
      this.header});

  @override
  ConsumerState<LibraryBrowser> createState() => _LibraryBrowserState();
}

class _LibraryBrowserState extends ConsumerState<LibraryBrowser> {
  static const _headerHeight = 36.0;
  static const _spacing = 12.0;

  late final ScrollController _own = ScrollController();
  ScrollController get _scroll => widget.scrollController ?? _own;

  /// Letter under the finger.
  String? _touched;

  @override
  void dispose() {
    _own.dispose();
    super.dispose();
  }

  void _jump(String letter, Map<String, double> offsets) {
    if (letter == _touched) return;
    HapticFeedback.selectionClick();
    setState(() => _touched = letter);
    // A letter without any book leads to the next one that has some.
    final target = offsets.entries.where((e) => e.key.compareTo(letter) >= 0).firstOrNull ?? offsets.entries.lastOrNull;
    if (target == null || !_scroll.hasClients) return;
    _scroll.jumpTo(target.value.clamp(0, _scroll.position.maxScrollExtent).toDouble());
  }

  @override
  Widget build(BuildContext context) {
    final isList = ref.watch(displayPreferencesProvider.select((p) => p.viewMode)) == LibraryViewMode.list;
    final gridColumns = ref.watch(appSettingsProvider.select((s) => s.libraryGridColumns));
    final scaler = MediaQuery.textScalerOf(context);
    return LayoutBuilder(builder: (context, constraints) {
      final rail = widget.letters && widget.groups.length >= 12;
      // In line with the title of the page.
      const margin = 16.0;
      final columns = isList ? 1 : max(1, gridColumns);
      final left = margin, right = rail ? 28.0 : margin;
      final width = (constraints.maxWidth - left - right - _spacing * (columns - 1)) / columns;
      // Two lines of title, one of details.
      final text = isList
          ? scaler.scale(16) * 2.6 + scaler.scale(14) * 1.4 + 4
          : scaler.scale(13) * 2.6 + scaler.scale(12) * 1.4 + 12;
      final rowHeight = (isList ? max(84.0, text) : width * 1.5 + text) + _spacing;

      final rows = <(String?, List<BookGroup>)>[];
      final offsets = <String, double>{};
      final top = widget.header == null ? 0 : 1;
      var offset = 8.0 + (widget.header?.$2 ?? 0);
      void addRows(List<BookGroup> groups) {
        for (var i = 0; i < groups.length; i += columns) {
          rows.add((null, groups.sublist(i, i + columns > groups.length ? groups.length : i + columns)));
          offset += rowHeight;
        }
      }

      if (rail) {
        var start = 0;
        for (var i = 1; i <= widget.groups.length; i++) {
          if (i < widget.groups.length && widget.groups[i].letter == widget.groups[start].letter) continue;
          final letter = widget.groups[start].letter;
          offsets.putIfAbsent(letter, () => offset);
          rows.add((letter, const []));
          offset += _headerHeight;
          addRows(widget.groups.sublist(start, i));
          start = i;
        }
      } else {
        addRows(widget.groups);
      }

      return Stack(
        children: [
          ListView.builder(
            controller: _scroll,
            physics: const AlwaysScrollableScrollPhysics(),
            padding: EdgeInsets.fromLTRB(left, 8, right, 96),
            itemCount: rows.length + top,
            itemExtentBuilder: (index, _) {
              if (index < top) return widget.header!.$2;
              if (index >= rows.length + top) return null;
              return rows[index - top].$1 == null ? rowHeight : _headerHeight;
            },
            itemBuilder: (context, index) {
              if (index < top) return widget.header!.$1;
              final (letter, groups) = rows[index - top];
              if (letter != null) {
                return Align(
                  alignment: Alignment.bottomLeft,
                  child: Padding(
                    padding: const EdgeInsets.only(bottom: 6),
                    child: Text(letter,
                        style: Theme.of(context).textTheme.titleMedium?.copyWith(
                            color: Theme.of(context).colorScheme.primary, fontWeight: FontWeight.bold)),
                  ),
                );
              }
              return Padding(
                padding: const EdgeInsets.only(bottom: _spacing),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    for (final (i, group) in groups.indexed) ...[
                      if (i > 0) const SizedBox(width: _spacing),
                      SizedBox(
                        width: width,
                        child: _GroupCard(group, list: isList, numbered: widget.numbered, byAuthor: widget.byAuthor),
                      ),
                    ],
                  ],
                ),
              );
            },
          ),
          if (rail)
            Positioned(
              right: 0,
              top: 4,
              bottom: LetterRail.clearOfButton,
              width: 28,
              child: LetterRail(
                present: offsets.keys.toSet(),
                touched: _touched,
                onLetter: (letter) => _jump(letter, offsets),
                onEnd: () => setState(() => _touched = null),
              ),
            ),
          if (_touched case final letter?)
            IgnorePointer(
              child: Center(
                child: CircleAvatar(
                  radius: 36,
                  child: Text(letter, style: const TextStyle(fontSize: 34, fontWeight: FontWeight.bold)),
                ),
              ),
            ),
        ],
      );
    });
  }
}

/// Letters to jump to, along the side of a list sorted by name.
class LetterRail extends StatelessWidget {
  /// Leaves the floating button alone.
  static const clearOfButton = 80.0;

  static final _letters = ['#', ...List.generate(26, (i) => String.fromCharCode(65 + i))];

  final Set<String> present;
  final String? touched;
  final ValueChanged<String> onLetter;
  final VoidCallback onEnd;
  const LetterRail({super.key, required this.present, required this.touched, required this.onLetter, required this.onEnd});

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return LayoutBuilder(builder: (context, constraints) {
      // Too small to read or to touch, above a keyboard for example.
      if (constraints.maxHeight < _letters.length * 8) return const SizedBox.shrink();
      void at(Offset position) {
        final i = (position.dy / constraints.maxHeight * _letters.length).floor().clamp(0, _letters.length - 1);
        onLetter(_letters[i]);
      }

      return GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapDown: (d) => at(d.localPosition),
        onTapUp: (_) => onEnd(),
        onTapCancel: onEnd,
        onVerticalDragStart: (d) => at(d.localPosition),
        onVerticalDragUpdate: (d) => at(d.localPosition),
        onVerticalDragEnd: (_) => onEnd(),
        onVerticalDragCancel: onEnd,
        child: Column(
          children: [
            for (final letter in _letters)
              Expanded(
                child: Center(
                  child: FittedBox(
                    child: Text(
                      letter,
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: present.contains(letter) ? FontWeight.bold : FontWeight.normal,
                        color: letter == touched
                            ? colors.primary
                            : present.contains(letter)
                                ? colors.onSurface
                                : colors.onSurface.withValues(alpha: 0.35),
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      );
    });
  }
}

class _GroupCard extends ConsumerWidget {
  final BookGroup group;
  final bool list;
  final bool numbered;
  final bool byAuthor;
  const _GroupCard(this.group, {required this.list, required this.numbered, required this.byAuthor});

  bool get _single => !group.isSeries && !group.isUniverse && !byAuthor && group.books.length == 1;

  void _open(BuildContext context) => Navigator.push(
      context,
      MaterialPageRoute<void>(
          builder: (_) => _single
              ? BookDetailView(book: group.front)
              : group.isUniverse
                  ? UniverseBooksView(name: group.name)
                  : byAuthor
                      ? AuthorBooksView(authorKey: group.key, name: group.name)
                      : SeriesBooksView(name: group.name)));

  String _details(BuildContext context, BookMarks? marks) {
    String t(String fr, String en) => familyText(context, fr, en);
    final count = group.books.length;
    if (_single) {
      final book = group.front;
      final (series, number) = (book.collectionName, book.collectionNumber);
      final home = marks?.homes[book.id];
      if (numbered) return home ?? '';
      return [
        if (series != null && number != null) t('$series, tome $number', '$series, volume $number')
        else authorsOnly(book.author.split(RegExp(r'\s*[,;]\s*')), book.translator).join(', '),
        ?home,
      ].where((s) => s.isNotEmpty).join(' · ');
    }
    if (byAuthor) return t(count == 1 ? '1 livre' : '$count livres', count == 1 ? '1 book' : '$count books');
    if (group.isUniverse) {
      final series = group.parts.where((p) => p.isSeries).length;
      final others = group.parts.length - series;
      return [
        if (series > 0) t(series == 1 ? '1 série' : '$series séries', '$series series'),
        if (others > 0) t(others == 1 ? '1 livre' : '$others livres', others == 1 ? '1 book' : '$others books'),
      ].join(', ');
    }
    final read = group.books.where((b) => b.status == ReadingStatus.read).length;
    final volumes = t(count == 1 ? '1 tome' : '$count tomes', count == 1 ? '1 volume' : '$count volumes');
    if (read == 0) return volumes;
    return read == count ? t('$volumes, tous lus', '$volumes, all read') : t('$volumes, $read lus', '$volumes, $read read');
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = Theme.of(context).colorScheme;
    final ids = [for (final b in group.books) b.id];
    final selection = ref.watch(bookSelectionProvider);
    final selecting = selection.isNotEmpty;
    final selected = ids.every(selection.contains);
    final marks = ref.watch(bookMarksProvider).value;
    final front = group.front;
    final name = group.name.isEmpty ? familyText(context, 'Sans auteur', 'No author') : group.name;

    final cover = Stack(
      fit: StackFit.expand,
      children: [
        if (!_single && !byAuthor) ...[
          for (final shift in const [8.0, 4.0])
            Positioned(
              left: shift,
              right: 0,
              top: 8 - shift,
              bottom: shift,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: colors.surfaceContainerHighest,
                  borderRadius: BorderRadius.circular(AppTheme.coverRadius),
                  border: Border.all(color: colors.outlineVariant),
                ),
              ),
            ),
        ],
        Positioned.fill(
          top: _single || byAuthor ? 0 : 8,
          right: _single || byAuthor ? 0 : 8,
          child: BookCover(
              coverPath: front.coverPath,
              coverUrl: front.coverUrl,
              author: front.author,
              borderRadius: BorderRadius.circular(AppTheme.coverRadius)),
        ),
        if (numbered && front.collectionNumber != null)
          Positioned(left: 4, top: 4, child: _Badge(text: '${front.collectionNumber}')),
        if (!_single) Positioned(right: 4, bottom: 4, child: _Badge(text: '${group.books.length}')),
        // The same mark as on a single book, for a series read to the end.
        if (!_single && !byAuthor && group.books.every((b) => b.status == ReadingStatus.read))
          const Positioned(left: 4, bottom: 4, child: _Badge(icon: Icons.check)),
        if (_single)
          Positioned(
            left: 4,
            bottom: 4,
            child: Row(
              children: [
                if (marks?.private.contains(front.id) ?? false) const _Badge(icon: Icons.lock),
                if (front.bookFormat == BookFormat.digital) const _Badge(icon: Icons.tablet_android),
                if (marks?.homes.containsKey(front.id) ?? false) const _Badge(icon: Icons.home),
                if (front.status == ReadingStatus.read) const _Badge(icon: Icons.check),
              ],
            ),
          ),
        if (selecting)
          Positioned(
            right: 4,
            top: 4,
            child: Icon(selected ? Icons.check_circle : Icons.circle_outlined,
                color: selected ? colors.primary : Colors.white, shadows: const [Shadow(blurRadius: 6)]),
          ),
      ],
    );
    final title = Text(name,
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(fontSize: list ? 16 : 13, height: 1.3, fontWeight: FontWeight.w500));
    final details = Text(_details(context, marks),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(fontSize: list ? 14 : 12, height: 1.4, color: colors.onSurfaceVariant));
    return Semantics(
      selected: selecting && selected,
      child: Material(
        color: selecting && selected ? colors.primaryContainer.withValues(alpha: 0.4) : Colors.transparent,
        borderRadius: BorderRadius.circular(8),
        child: InkWell(
          borderRadius: BorderRadius.circular(8),
          onTap: () => selecting ? ref.read(bookSelectionProvider.notifier).toggleAll(ids) : _open(context),
          onLongPress: () => ref.read(bookSelectionProvider.notifier).toggleAll(ids),
          child: list
              ? Row(
                  children: [
                    SizedBox(width: 56, child: cover),
                    const SizedBox(width: 16),
                    Expanded(
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [title, details],
                      ),
                    ),
                  ],
                )
              : Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(child: cover),
                    const SizedBox(height: 6),
                    // Always two lines high, so that the covers of a row match.
                    SizedBox(height: MediaQuery.textScalerOf(context).scale(13) * 2.6, child: title),
                    details,
                  ],
                ),
        ),
      ),
    );
  }
}

class _Badge extends StatelessWidget {
  final String? text;
  final IconData? icon;
  const _Badge({this.text, this.icon});

  @override
  Widget build(BuildContext context) => Container(
        margin: const EdgeInsets.only(right: 3),
        padding: EdgeInsets.symmetric(horizontal: icon == null ? 7 : 3, vertical: icon == null ? 1 : 3),
        decoration: BoxDecoration(color: const Color(0xCC1E1A18), borderRadius: BorderRadius.circular(10)),
        child: icon != null
            ? Icon(icon, size: 12, color: Colors.white)
            : Text(text!, style: const TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.bold)),
      );
}
