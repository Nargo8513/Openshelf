import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../utils/score_sheets.dart';
import '../settings/sections/family_section.dart' show familyText;

/// The colour of each kind of district, by its field in [ScoreGame.quarters].
Color quarterColor(String id) => Color(switch (id) {
      'hab' => 0xFF2478BE,
      'mar' => 0xFFEEB422,
      'cas' => 0xFFD9482A,
      'tem' => 0xFF5B3F97,
      _ => 0xFF3A873D,
    });

/// The pad is paper: it stays light when the app is dark.
const padPaper = Color(0xFFDDD5CA);
const _ink = Color(0xFF3A332D);

ThemeData padTheme(ThemeData page) {
  final colors = ColorScheme.fromSeed(seedColor: page.colorScheme.primary).copyWith(
      surface: padPaper,
      onSurface: _ink,
      onSurfaceVariant: const Color(0xFF5D544C),
      outline: const Color(0xFF6B6259),
      outlineVariant: const Color(0xFFCFC6BA),
      surfaceContainerLowest: const Color(0xFFFFFDF8));
  return ThemeData(colorScheme: colors);
}

Path _polygon(int sides, Offset center, double radius, {double inner = 1}) {
  final path = Path();
  final points = inner == 1 ? sides : sides * 2;
  for (var i = 0; i < points; i++) {
    final angle = -math.pi / 2 + i * math.pi * 2 / points;
    final r = i.isOdd && inner != 1 ? radius * inner : radius;
    final p = center + Offset(math.cos(angle), math.sin(angle)) * r;
    i == 0 ? path.moveTo(p.dx, p.dy) : path.lineTo(p.dx, p.dy);
  }
  return path..close();
}

/// A star of the plazas, or a district, in one colour.
class PadMark extends StatelessWidget {
  final bool star;
  final double size;
  final Color color;
  const PadMark({super.key, required this.star, this.size = 16, this.color = const Color(0xFFC9C1B7)});

  @override
  Widget build(BuildContext context) => CustomPaint(size: Size.square(size), painter: _MarkPainter(star, color));
}

class _MarkPainter extends CustomPainter {
  final bool star;
  final Color color;
  const _MarkPainter(this.star, this.color);

  @override
  void paint(Canvas canvas, Size size) => canvas.drawPath(
      _polygon(star ? 5 : 6, size.center(Offset.zero), size.width / 2, inner: star ? .45 : 1), Paint()..color = color);

  @override
  bool shouldRepaint(_MarkPainter old) => old.star != star || old.color != color;
}

/// A district of our own drawing. 'pierres' is the cube of stone.
class QuarterIcon extends StatelessWidget {
  final String id;
  final double size;
  const QuarterIcon(this.id, {super.key, this.size = 36});

  @override
  Widget build(BuildContext context) => CustomPaint(size: Size.square(size), painter: _QuarterPainter(id));
}

class _QuarterPainter extends CustomPainter {
  final String id;
  const _QuarterPainter(this.id);

  @override
  void paint(Canvas canvas, Size size) {
    // Drawn on a square of 36.
    canvas.scale(size.width / 36);
    final white = Paint()..color = Colors.white;
    Path shape(List<double> xy) {
      final path = Path()..moveTo(xy[0], xy[1]);
      for (var i = 2; i < xy.length; i += 2) {
        path.lineTo(xy[i], xy[i + 1]);
      }
      return path..close();
    }

    if (id == 'pierres') {
      canvas
        ..drawPath(shape([18, 4, 30, 11, 18, 18, 6, 11]), Paint()..color = const Color(0xFFB9B2AA))
        ..drawPath(shape([6, 11, 18, 18, 18, 32, 6, 25]), Paint()..color = const Color(0xFF8D857D))
        ..drawPath(shape([30, 11, 18, 18, 18, 32, 30, 25]), Paint()..color = const Color(0xFF6D655E));
      return;
    }
    final color = Paint()..color = quarterColor(id);
    Paint stroke(Color c, double width) => Paint()
      ..color = c
      ..strokeWidth = width
      ..style = PaintingStyle.stroke;
    void line(double x1, double y1, double x2, double y2, Paint paint) =>
        canvas.drawLine(Offset(x1, y1), Offset(x2, y2), paint);
    canvas
      ..drawPath(_polygon(6, const Offset(18, 18), 17.5), white)
      ..drawPath(_polygon(6, const Offset(18, 18), 15.5), color);
    switch (id) {
      case 'hab':
        canvas
          ..drawPath(shape([8, 24, 8, 17, 13.5, 12.5, 19, 17, 19, 24]), white)
          ..drawPath(shape([20, 24, 20, 15, 24, 11.5, 28, 15, 28, 24]), white)
          ..drawRect(const Rect.fromLTWH(12, 19, 3, 5), color)
          ..drawRect(const Rect.fromLTWH(22.8, 16.5, 2.4, 2.6), color);
      case 'mar':
        final post = stroke(Colors.white, 2);
        canvas
          ..drawPath(shape([10, 11, 26, 11, 28.5, 17, 7.5, 17]), white)
          ..drawPath(shape([14, 11, 17, 11, 16.5, 17, 12.5, 17]), color)
          ..drawPath(shape([20, 11, 23, 11, 24.5, 17, 20.5, 17]), color);
        line(10, 17, 10, 26, post);
        line(26, 17, 26, 26, post);
        line(9, 22, 27, 22, post);
      case 'cas':
        canvas.drawPath(
            Path()
              ..moveTo(18, 9)
              ..lineTo(26, 12)
              ..lineTo(26, 18)
              ..quadraticBezierTo(26, 24, 18, 27)
              ..quadraticBezierTo(10, 24, 10, 18)
              ..lineTo(10, 12)
              ..close(),
            white);
        line(18, 12, 18, 24, stroke(color.color, 2.2));
        line(13, 17, 23, 17, stroke(color.color, 2.2));
      case 'tem':
        canvas
          ..drawPath(shape([18, 8.5, 28.5, 14, 7.5, 14]), white)
          ..drawRect(const Rect.fromLTWH(8, 24, 20, 2.5), white);
        for (final x in [10.5, 15.5, 20.5, 25.5]) {
          line(x, 15.5, x, 23, stroke(Colors.white, 2.4));
        }
      default:
        canvas
          ..drawCircle(const Offset(14, 14.5), 5, white)
          ..drawCircle(const Offset(23, 17), 4, white);
        line(14, 18, 14, 26, stroke(Colors.white, 2.2));
        line(23, 20, 23, 26, stroke(Colors.white, 2.2));
        line(8, 26, 28, 26, stroke(Colors.white, 1.8));
    }
  }

  @override
  bool shouldRepaint(_QuarterPainter old) => old.id != id;
}

/// The Greek key around the names and the districts.
class MeanderPainter extends CustomPainter {
  final Axis axis;
  const MeanderPainter(this.axis);

  @override
  void paint(Canvas canvas, Size size) {
    canvas.clipRect(Offset.zero & size);
    if (axis == Axis.vertical) {
      canvas
        ..translate(size.width, 0)
        ..rotate(math.pi / 2);
    }
    final length = size.longestSide;
    // Whole keys only, so that the lines of the table join.
    final keys = math.max(1, (length / 14).round());
    canvas.scale(length / (keys * 14), 1);
    final path = Path()..moveTo(0, 8.5);
    for (var x = 0.0; x < keys * 14; x += 14) {
      path
        ..moveTo(x, 8.5)
        ..lineTo(x + 12, 8.5)
        ..lineTo(x + 12, 1.5)
        ..lineTo(x + 3, 1.5)
        ..lineTo(x + 3, 5.5)
        ..lineTo(x + 8.5, 5.5);
    }
    canvas.drawPath(
        path,
        Paint()
          ..color = const Color(0xFF857B71)
          ..strokeWidth = 1.2
          ..style = PaintingStyle.stroke);
  }

  @override
  bool shouldRepaint(MeanderPainter old) => old.axis != axis;
}

/// Which districts count, and how many there are for 2, 3 and 4 players.
class AkropolisGuide extends StatelessWidget {
  const AkropolisGuide({super.key});

  static const _all = [
    ('hab', 1, 'Seulement le plus grand groupe.', 'Only the largest group.', '5 / 6 / 7', '18 / 27 / 36'),
    ('mar', 2, 'Isolés : aucun autre marché à côté.', 'Alone: no other market next to it.', '4 / 5 / 6', '12 / 16 / 20'),
    ('cas', 2, 'En périphérie de la cité.', 'On the edge of the city.', '4 / 5 / 6', '10 / 13 / 16'),
    ('tem', 2, 'Entourés de tous les côtés.', 'Surrounded on every side.', '4 / 5 / 6', '8 / 10 / 12'),
    ('jar', 3, 'Toujours, sans condition.', 'Always.', '3 / 4 / 5', '6 / 7 / 8'),
  ];

  @override
  Widget build(BuildContext context) {
    String t(String fr, String en) => familyText(context, fr, en);
    final text = Theme.of(context).textTheme;
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      const SizedBox(height: 16),
      Text(t('Quartiers qui comptent', 'Districts that count'),
          style: text.titleMedium?.copyWith(color: Theme.of(context).colorScheme.primary)),
      Text(t('Quantités pour 2 / 3 / 4 joueurs.', 'Quantities for 2 / 3 / 4 players.'), style: text.bodySmall),
      for (final (id, stars, fr, en, plazas, districts) in _all)
        Padding(
          padding: const EdgeInsets.only(top: 10),
          child: Row(children: [
            QuarterIcon(id, size: 44),
            const SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(children: [
                  Flexible(
                      child: Text(
                          t(ScoreGame.quarters.firstWhere((q) => q.$1 == id).$2,
                              ScoreGame.quarters.firstWhere((q) => q.$1 == id).$3),
                          style: text.titleSmall)),
                  const SizedBox(width: 8),
                  Semantics(
                    label: t('$stars étoile(s) par place', '$stars star(s) per plaza'),
                    child: Row(children: [
                      for (var i = 0; i < stars; i++) PadMark(star: true, size: 15, color: quarterColor(id)),
                    ]),
                  ),
                ]),
                Text(t(fr, en)),
                Text(t('Places : $plazas · Quartiers : $districts', 'Plazas: $plazas · Districts: $districts'),
                    style: text.bodySmall),
              ]),
            ),
          ]),
        ),
    ]);
  }
}
