import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// One line of a score sheet, with a cell for each player.
class ScoreRow {
  final Widget label;
  final double height;
  final Widget Function(int player) cell;
  const ScoreRow({required this.label, required this.cell, this.height = 52});
}

/// Everybody on one page, as on a score pad: one column for each player. The
/// names, the labels and the totals stay in sight.
class ScoreTable extends StatefulWidget {
  final List<String> names;
  final List<Color> marks;
  final List<ScoreRow> rows;
  final List<int> totals;
  final double labelWidth;

  /// Below this width, the columns slide sideways.
  final double minColumn;
  final Widget corner;
  final Widget totalLabel;

  /// What follows the lines, when scrolling down.
  final List<Widget> below;
  final ScrollController? controller;

  /// Drawn instead of plain lines around the names and the labels.
  final CustomPainter Function(Axis axis)? frieze;
  final Color? background;
  const ScoreTable({
    super.key,
    required this.names,
    required this.marks,
    required this.rows,
    required this.totals,
    required this.labelWidth,
    required this.corner,
    required this.totalLabel,
    this.minColumn = 64,
    this.below = const [],
    this.controller,
    this.frieze,
    this.background,
  });

  @override
  State<ScoreTable> createState() => _ScoreTableState();
}

class _ScoreTableState extends State<ScoreTable> {
  static const _friezeWidth = 10.0;

  final _cells = ScrollController();
  final _names = ScrollController();
  final _totals = ScrollController();

  @override
  void initState() {
    super.initState();
    // The names and the totals follow the cells.
    _cells.addListener(() {
      for (final other in [_names, _totals]) {
        if (other.hasClients) other.jumpTo(_cells.offset);
      }
    });
  }

  @override
  void dispose() {
    for (final c in [_cells, _names, _totals]) {
      c.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, constraints) {
        final colors = Theme.of(context).colorScheme;
        final scale = (MediaQuery.textScalerOf(context).scale(14) / 14).clamp(1.0, 2.0);
        final frieze = widget.frieze;
        final label = widget.labelWidth * scale.clamp(1.0, 1.3) + (frieze == null ? 0 : _friezeWidth);
        final count = widget.names.length;
        final column = ((constraints.maxWidth - label) / count).clamp(widget.minColumn * scale, double.infinity);
        final line = BorderSide(color: frieze == null ? colors.outlineVariant : colors.outline);

        Widget labelled(Widget child, double height, {bool bottom = true}) => Container(
              width: label,
              height: height,
              decoration: BoxDecoration(
                  border: Border(bottom: bottom ? line : BorderSide.none, right: frieze == null ? line : BorderSide.none)),
              child: Row(children: [
                Expanded(child: Center(child: child)),
                if (frieze != null)
                  CustomPaint(size: Size(_friezeWidth, height), painter: frieze(Axis.vertical)),
              ]),
            );
        Widget cell(int i, Widget child, double height, {bool bottom = true}) => Container(
              width: column,
              height: height,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                  border: Border(
                      bottom: bottom ? line : BorderSide.none, right: i < count - 1 ? line : BorderSide.none)),
              child: child,
            );
        Widget sliding(ScrollController controller, Widget child, {bool follows = true}) => Expanded(
              child: SingleChildScrollView(
                  controller: controller,
                  scrollDirection: Axis.horizontal,
                  physics: follows ? const NeverScrollableScrollPhysics() : const ClampingScrollPhysics(),
                  child: child),
            );

        final header = 40.0 * scale;
        final bottom = 48.0 * scale;
        final totals = Row(children: [
          labelled(widget.totalLabel, bottom),
          sliding(
              _totals,
              Row(children: [
                for (final (i, total) in widget.totals.indexed)
                  cell(
                      i,
                      FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text('$total',
                              semanticsLabel: '${widget.names[i]} : $total',
                              style: Theme.of(context).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w700))),
                      bottom),
              ])),
        ]);
        // On a low window, the totals give their place to the cells.
        final pinned = constraints.maxHeight > header + bottom + 120;
        return Material(
          color: widget.background ?? colors.surface,
          child: Column(children: [
            Row(children: [
              labelled(widget.corner, header, bottom: frieze == null),
              sliding(
                  _names,
                  Row(children: [
                    for (final (i, name) in widget.names.indexed)
                      cell(
                          i,
                          Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 4),
                            child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                              Text(name,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: Theme.of(context).textTheme.titleSmall),
                              Container(
                                  width: 24,
                                  height: 3,
                                  margin: const EdgeInsets.only(top: 2),
                                  decoration: BoxDecoration(
                                      color: widget.marks[i], borderRadius: BorderRadius.circular(2))),
                            ]),
                          ),
                          header,
                          bottom: frieze == null),
                  ])),
            ]),
            if (frieze != null)
              CustomPaint(size: Size(constraints.maxWidth, _friezeWidth), painter: frieze(Axis.horizontal)),
            Expanded(
              child: SingleChildScrollView(
                controller: widget.controller,
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Column(children: [for (final row in widget.rows) labelled(row.label, row.height * scale)]),
                    sliding(
                        _cells,
                        follows: false,
                        Column(children: [
                          for (final row in widget.rows)
                            Row(children: [
                              for (var i = 0; i < count; i++) cell(i, row.cell(i), row.height * scale),
                            ]),
                        ])),
                  ]),
                  if (!pinned) totals,
                  if (widget.below.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: widget.below),
                    ),
                ]),
              ),
            ),
            if (pinned) ...[Divider(height: 1, color: colors.outline), totals],
          ]),
        );
      });
}

/// A number typed on the sheet. Zero is left empty.
class ScoreNumber extends StatefulWidget {
  final int value;

  /// Read aloud, and not shown.
  final String label;
  final double width;
  final int? max;
  final ValueChanged<int> onChanged;
  final VoidCallback? onFocus;

  /// Shown while the box is empty.
  final Widget? hint;
  const ScoreNumber(
      {super.key,
      required this.value,
      required this.label,
      required this.onChanged,
      this.width = 52,
      this.max,
      this.onFocus,
      this.hint});

  @override
  State<ScoreNumber> createState() => _ScoreNumberState();
}

class _ScoreNumberState extends State<ScoreNumber> {
  late final _text = TextEditingController(text: _show(widget.value));
  late final FocusNode _focus = FocusNode()
    ..addListener(() {
      if (_focus.hasFocus) widget.onFocus?.call();
    });

  static String _show(int value) => value == 0 ? '' : '$value';

  @override
  void didUpdateWidget(ScoreNumber old) {
    super.didUpdateWidget(old);
    // Changed from outside, such as by the sign button.
    if (widget.value != (int.tryParse(_text.text) ?? 0)) _text.text = _show(widget.value);
  }

  @override
  void dispose() {
    _text.dispose();
    _focus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    OutlineInputBorder border(Color color, double width) => OutlineInputBorder(
        borderRadius: BorderRadius.circular(8), borderSide: BorderSide(color: color, width: width));
    return Semantics(
      label: widget.label,
      child: SizedBox(
        width: widget.width * MediaQuery.textScalerOf(context).scale(14).clamp(14, 28) / 14,
        child: TextField(
          controller: _text,
          focusNode: _focus,
          keyboardType: TextInputType.number,
          textInputAction: TextInputAction.next,
          textAlign: TextAlign.center,
          style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
          inputFormatters: [
            FilteringTextInputFormatter.allow(RegExp(r'^-?\d*')),
            LengthLimitingTextInputFormatter(4),
            if (widget.max case final max?)
              TextInputFormatter.withFunction((old, typed) => (int.tryParse(typed.text) ?? 0) > max ? old : typed),
          ],
          decoration: InputDecoration(
            isDense: true,
            filled: true,
            fillColor: colors.surfaceContainerLowest,
            contentPadding: const EdgeInsets.symmetric(horizontal: 2, vertical: 8),
            hint: widget.hint == null ? null : Center(child: widget.hint),
            enabledBorder: border(colors.outlineVariant, 1),
            focusedBorder: border(colors.primary, 2),
          ),
          onChanged: (text) => widget.onChanged(int.tryParse(text) ?? 0),
        ),
      ),
    );
  }
}
