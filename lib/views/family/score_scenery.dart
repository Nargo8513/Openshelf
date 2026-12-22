import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../utils/score_sheets.dart';

/// The mood of a score sheet: its colours and a landscape behind the title.
/// Everything is drawn here: the pictures of the games belong to their
/// publishers, and this repository is public.
class ScoreScenery {
  final Color seed;
  final SceneryPainter Function(ColorScheme colors) painter;

  /// A title that looks old.
  final bool serif;
  const ScoreScenery(this.seed, this.painter, {this.serif = false});

  static ScoreScenery of(ScoreSheet sheet) => switch (sheet) {
        ScoreSheet.akropolis => const ScoreScenery(Color(0xFF2F6FB0), GreecePainter.new, serif: true),
        ScoreSheet.carcassonne => const ScoreScenery(Color(0xFF4E7A3A), CastlePainter.new, serif: true),
        ScoreSheet.rail => const ScoreScenery(Color(0xFF9A4A24), TrainPainter.new, serif: true),
        ScoreSheet.faraway => const ScoreScenery(Color(0xFF7A4C9A), FarLandPainter.new),
        ScoreSheet.naishi => const ScoreScenery(Color(0xFFB3392F), JapanPainter.new, serif: true),
        ScoreSheet.tarot => const ScoreScenery(Color(0xFF8A2338), CardTablePainter.new, serif: true),
        ScoreSheet.rummikub => const ScoreScenery(Color(0xFF1F6FA8), TilesPainter.new),
        ScoreSheet.skyjo => const ScoreScenery(Color(0xFF1C8C9C), ColumnsPainter.new),
        ScoreSheet.flip7 => const ScoreScenery(Color(0xFF12888A), RaysPainter.new),
        ScoreSheet.sixTakes => const ScoreScenery(Color(0xFFB03A2E), BullPainter.new),
        ScoreSheet.dekal => const ScoreScenery(Color(0xFF7D4A2B), SlidePainter.new),
        ScoreSheet.free => const ScoreScenery(Color(0xFF3E6A8A), DicePainter.new),
      };

  /// Keeps the light or dark mode of the app.
  ThemeData theme(ThemeData app) {
    final colors = ColorScheme.fromSeed(seedColor: seed, brightness: app.brightness);
    return ThemeData(
      colorScheme: colors,
      scaffoldBackgroundColor: Colors.transparent,
      appBarTheme: AppBarTheme(
        backgroundColor: Colors.transparent,
        foregroundColor: colors.onSurface,
        scrolledUnderElevation: 0,
        titleTextStyle: TextStyle(
            // Keeps the title readable whatever is drawn behind.
            shadows: [for (var i = 0; i < 3; i++) Shadow(color: colors.surface, blurRadius: 10)],
            fontFamily: serif ? 'serif' : null,
            fontSize: 24,
            fontWeight: FontWeight.w600,
            letterSpacing: serif ? 1.5 : 0,
            color: colors.onSurface),
      ),
    );
  }
}

/// Puts the landscape at the top of the page, melting into the background.
class SceneryBackground extends StatelessWidget {
  final ScoreScenery scenery;

  /// Lower while counting, to leave the fields easy to read.
  final double height;
  final Widget child;
  const SceneryBackground({super.key, required this.scenery, this.height = 230, required this.child});

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return ColoredBox(
      color: colors.surface,
      child: Stack(children: [
        Positioned(
          top: 0,
          left: 0,
          right: 0,
          height: MediaQuery.paddingOf(context).top + height,
          child: ExcludeSemantics(child: RepaintBoundary(child: CustomPaint(painter: scenery.painter(colors)))),
        ),
        Positioned.fill(child: child),
      ]),
    );
  }
}

/// What the landscapes share: a sky, hills, and the way into the page below.
abstract class SceneryPainter extends CustomPainter {
  final ColorScheme colors;
  const SceneryPainter(this.colors);

  bool get night => colors.brightness == Brightness.dark;

  /// Light and dark mode.
  Color pick(int day, int dark) => Color(night ? dark : day);

  (Color, Color) get sky;
  void draw(Canvas canvas, double w, double h);

  @override
  void paint(Canvas canvas, Size size) {
    final area = Offset.zero & size;
    canvas.clipRect(area);
    canvas.drawRect(
        area,
        Paint()
          ..shader = LinearGradient(
              begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [sky.$1, sky.$2]).createShader(area));
    draw(canvas, size.width, size.height);
    canvas.drawRect(
        area,
        Paint()
          ..shader = LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              stops: const [.72, 1],
              colors: [colors.surface.withValues(alpha: 0), colors.surface]).createShader(area));
  }

  /// One row of hills. [top] and [bump] are parts of the height.
  void hills(Canvas canvas, double w, double h, Color color,
      {required double top, double bump = .07, double waves = 1, double shift = 0}) {
    final path = Path()..moveTo(0, h);
    for (var x = 0.0; x <= w + 4; x += 4) {
      final t = x / w * math.pi * 2;
      path.lineTo(x, h * top - h * bump * math.sin(t * waves + shift) - h * bump * .35 * math.sin(t * 2.6 + shift));
    }
    canvas.drawPath(path..lineTo(w, h), Paint()..color = color);
  }

  /// A rounded card or tile, turned around its centre, with a few letters.
  void card(Canvas canvas, Offset center, Size size, double turn, Color color,
      {String text = '', Color ink = Colors.white, double? fontSize, double radius = 6, void Function(Canvas canvas)? symbol}) {
    canvas
      ..save()
      ..translate(center.dx, center.dy)
      ..rotate(turn);
    final shape = RRect.fromRectAndRadius(
        Rect.fromCenter(center: Offset.zero, width: size.width, height: size.height), Radius.circular(radius));
    canvas
      ..drawRRect(shape.shift(const Offset(2, 3)), Paint()..color = const Color(0x40000000))
      ..drawRRect(shape, Paint()..color = color)
      ..drawRRect(
          shape.deflate(2.5),
          Paint()
            ..color = ink.withValues(alpha: .35)
            ..style = PaintingStyle.stroke);
    symbol?.call(canvas);
    if (text.isNotEmpty) {
      final label = TextPainter(
          text: TextSpan(
              text: text,
              style: TextStyle(color: ink, fontSize: fontSize ?? size.height * .5, fontWeight: FontWeight.w800, height: 1)),
          textDirection: TextDirection.ltr)
        ..layout();
      label
        ..paint(canvas, Offset(-label.width / 2, -label.height / 2))
        ..dispose();
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant SceneryPainter old) => old.colors != colors;
}

/// A red sun, or the moon in dark mode, over hills in the mist, with a torii
/// and a branch of cherry blossom.
class JapanPainter extends SceneryPainter {
  const JapanPainter(super.colors);

  @override
  (Color, Color) get sky => (pick(0xFFFBE9DC, 0xFF141A33), pick(0xFFF7D3C4, 0xFF3A2A45));

  @override
  void draw(Canvas canvas, double w, double h) {
    canvas.drawCircle(Offset(w * .7, h * .46), h * .23, Paint()..color = pick(0xFFD9483B, 0xFFF3E7C9));
    // Three rows of hills, the nearest one the darkest.
    hills(canvas, w, h, pick(0xFFE3B3AB, 0xFF39335A), top: .6, waves: .8);
    hills(canvas, w, h, pick(0xFFC48A8B, 0xFF2B2747), top: .71, waves: 1.15, shift: 1.7);
    hills(canvas, w, h, pick(0xFF8C5660, 0xFF1D1A33), top: .82, waves: 1.5, shift: 3.4);
    _torii(canvas, Offset(w * .7, h * .9), h * .34, pick(0xFFA32A22, 0xFFB8453A));
    // Below the title, and only when there is room for it.
    if (h >= 230) {
      canvas
        ..save()
        ..translate(0, h * .5 - 80);
      _branch(canvas, w);
      canvas.restore();
    }
  }

  void _torii(Canvas canvas, Offset foot, double height, Color color) {
    final paint = Paint()..color = color;
    final half = height * .42;
    for (final side in [-1, 1]) {
      canvas.drawPath(
          Path()
            ..moveTo(foot.dx + side * half - height * .045, foot.dy)
            ..lineTo(foot.dx + side * half + height * .045, foot.dy)
            ..lineTo(foot.dx + side * half * .86 + height * .035, foot.dy - height * .92)
            ..lineTo(foot.dx + side * half * .86 - height * .035, foot.dy - height * .92)
            ..close(),
          paint);
    }
    canvas.drawRect(Rect.fromLTRB(foot.dx - half * 1.15, foot.dy - height * .72, foot.dx + half * 1.15, foot.dy - height * .64), paint);
    canvas.drawRect(Rect.fromLTRB(foot.dx - height * .035, foot.dy - height * .9, foot.dx + height * .035, foot.dy - height * .7), paint);
    // The top beam rises at both ends.
    canvas.drawPath(
        Path()
          ..moveTo(foot.dx - half * 1.5, foot.dy - height * 1.06)
          ..quadraticBezierTo(foot.dx, foot.dy - height * .95, foot.dx + half * 1.5, foot.dy - height * 1.06)
          ..lineTo(foot.dx + half * 1.38, foot.dy - height * .9)
          ..quadraticBezierTo(foot.dx, foot.dy - height * .82, foot.dx - half * 1.38, foot.dy - height * .9)
          ..close(),
        paint);
  }

  void _branch(Canvas canvas, double w) {
    final wood = Paint()
      ..color = night ? const Color(0xFF0E0B18) : const Color(0xFF5B3A35)
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round;
    canvas.drawPath(
        Path()
          ..moveTo(-4, 118)
          ..quadraticBezierTo(w * .14, 112, w * .22, 84)
          ..quadraticBezierTo(w * .3, 66, w * .42, 72),
        wood..strokeWidth = 4);
    canvas.drawPath(
        Path()
          ..moveTo(w * .16, 101)
          ..quadraticBezierTo(w * .28, 108, w * .36, 100),
        wood..strokeWidth = 2.5);

    const flowers = [(.05, 112.0, 8.0), (.13, 104.0, 10.0), (.2, 88.0, 9.0), (.27, 72.0, 11.0), (.36, 69.0, 8.0), (.42, 73.0, 9.0), (.29, 105.0, 8.0), (.36, 99.0, 10.0)];
    for (final (i, (x, y, r)) in flowers.indexed) {
      _flower(canvas, Offset(w * x, y), r, i * .7);
    }
    const petals = [(.5, 92.0), (.47, 128.0), (.58, 66.0), (.33, 138.0), (.88, 96.0), (.12, 146.0), (.8, 138.0)];
    for (final (i, (x, y)) in petals.indexed) {
      canvas
        ..save()
        ..translate(w * x, y)
        ..rotate(i * 1.1);
      canvas.drawOval(const Rect.fromLTWH(-4, -2.2, 8, 4.4), Paint()..color = const Color(0xFFF7A9BC));
      canvas.restore();
    }
  }

  void _flower(Canvas canvas, Offset center, double r, double turn) {
    final petal = Paint()..color = const Color(0xFFF9C3D0);
    for (var i = 0; i < 5; i++) {
      final angle = turn + i * math.pi * 2 / 5;
      canvas.drawCircle(center + Offset(math.cos(angle), math.sin(angle)) * r * .55, r * .5, petal);
    }
    canvas.drawCircle(center, r * .24, Paint()..color = const Color(0xFFD8587A));
  }
}

/// A temple above the sea, and hexagonal districts.
class GreecePainter extends SceneryPainter {
  const GreecePainter(super.colors);

  @override
  (Color, Color) get sky => (pick(0xFFBFE3F7, 0xFF0F1D3A), pick(0xFFFDF1DA, 0xFF2D3F63));

  @override
  void draw(Canvas canvas, double w, double h) {
    canvas.drawCircle(Offset(w * .22, h * .42), h * .1, Paint()..color = pick(0xFFFFD36B, 0xFFF1EBD3));
    canvas.drawRect(Rect.fromLTRB(0, h * .66, w, h), Paint()..color = pick(0xFF4FA3CF, 0xFF1C4468));
    final foam = Paint()
      ..color = Colors.white.withValues(alpha: night ? .15 : .5)
      ..strokeWidth = 2
      ..strokeCap = StrokeCap.round;
    for (final (x, y, l) in const [(.05, .72, 26.0), (.2, .77, 34.0), (.33, .71, 20.0), (.1, .82, 30.0)]) {
      canvas.drawLine(Offset(w * x, h * y), Offset(w * x + l, h * y), foam);
    }
    // The hill, then the temple.
    canvas.drawPath(
        Path()
          ..moveTo(w * .36, h)
          ..cubicTo(w * .44, h * .74, w * .5, h * .66, w * .58, h * .64)
          ..lineTo(w * .92, h * .64)
          ..quadraticBezierTo(w * .98, h * .66, w * 1.02, h * .74)
          ..lineTo(w * 1.02, h)
          ..close(),
        Paint()..color = pick(0xFFB9A46C, 0xFF4A4A44));
    final stone = Paint()..color = pick(0xFFFFFBF0, 0xFFC9CBD6);
    final shade = Paint()..color = pick(0xFFD9CDB0, 0xFF8488A0);
    final (left, right, floor, top) = (w * .58, w * .92, h * .64, h * .4);
    canvas
      ..drawRect(Rect.fromLTRB(left - 8, floor - 5, right + 8, floor + 2), shade)
      ..drawRect(Rect.fromLTRB(left - 3, floor - 11, right + 3, floor - 5), stone)
      ..drawRect(Rect.fromLTRB(left + 4, top, right - 4, floor - 11), Paint()..color = pick(0xFF8FA9B8, 0xFF39415C));
    for (var i = 0; i < 6; i++) {
      final x = left + 5 + (right - left - 10) * i / 5;
      canvas
        ..drawRect(Rect.fromLTRB(x - 4.5, top, x + 4.5, floor - 11), stone)
        ..drawRect(Rect.fromLTRB(x + 1.5, top, x + 4.5, floor - 11), shade)
        ..drawRect(Rect.fromLTRB(x - 6.5, top - 2, x + 6.5, top + 3), stone);
    }
    canvas
      ..drawRect(Rect.fromLTRB(left - 6, top - 10, right + 6, top - 2), shade)
      ..drawPath(
          Path()
            ..moveTo(left - 9, top - 10)
            ..lineTo((left + right) / 2, top - 36)
            ..lineTo(right + 9, top - 10)
            ..close(),
          stone);
    const roofs = [0xFF3F7FC4, 0xFFE3B22C, 0xFFC8402F, 0xFF8B57A8, 0xFF4C9A52];
    for (final (i, (x, y)) in const [(.07, .92), (.19, .92), (.13, .815), (.31, .92), (.25, .815)].indexed) {
      _hexagon(canvas, Offset(w * x, h * y), h * .066, Color(roofs[i]));
    }
  }

  void _hexagon(Canvas canvas, Offset center, double r, Color color) {
    final path = Path()
      ..addPolygon([
        for (var i = 0; i < 6; i++)
          center + Offset(math.cos(math.pi / 6 + i * math.pi / 3), math.sin(math.pi / 6 + i * math.pi / 3)) * r,
      ], true);
    canvas
      ..drawPath(path, Paint()..color = color)
      ..drawPath(
          path,
          Paint()
            ..color = Colors.white.withValues(alpha: .7)
            ..style = PaintingStyle.stroke
            ..strokeWidth = 2);
  }
}

/// A walled town on a hill, and the road to it.
class CastlePainter extends SceneryPainter {
  const CastlePainter(super.colors);

  @override
  (Color, Color) get sky => (pick(0xFFCBE6F2, 0xFF131E33), pick(0xFFFBF0D2, 0xFF35405A));

  @override
  void draw(Canvas canvas, double w, double h) {
    if (night) {
      canvas.drawCircle(Offset(w * .2, h * .4), h * .08, Paint()..color = const Color(0xFFF1EBD3));
    } else {
      final cloud = Paint()..color = Colors.white.withValues(alpha: .85);
      for (final (x, y, r) in const [(.12, .4, 12.0), (.17, .37, 16.0), (.23, .4, 13.0), (.36, .3, 9.0), (.4, .285, 12.0)]) {
        canvas.drawCircle(Offset(w * x, h * y), r, cloud);
      }
    }
    hills(canvas, w, h, pick(0xFFA9C98A, 0xFF2D4640), top: .66, bump: .05, shift: 2);
    final wall = Paint()..color = pick(0xFFE0C9A0, 0xFF6E6A6C);
    final dark = Paint()..color = pick(0xFFBE9F70, 0xFF504C52);
    final roof = Paint()..color = pick(0xFFB5523B, 0xFF7A3B34);
    final light = Paint()..color = pick(0xFF6B5136, 0xFFFFD887);
    final base = h * .72;
    void tower(double x, double half, double top) {
      canvas
        ..drawRect(Rect.fromLTRB(x - half, top, x + half, base), wall)
        ..drawRect(Rect.fromLTRB(x + half * .35, top, x + half, base), dark)
        ..drawPath(
            Path()
              ..moveTo(x - half - 4, top)
              ..lineTo(x, top - half * 2.5)
              ..lineTo(x + half + 4, top)
              ..close(),
            roof)
        ..drawRect(Rect.fromLTRB(x - 2, top + 9, x + 2, top + 17), light);
    }

    final (left, right) = (w * .52, w * .94);
    tower(w * .73, 13, h * .4);
    tower(w * .64, 9, h * .47);
    tower(w * .84, 10, h * .46);
    final rampart = h * .59;
    canvas.drawRect(Rect.fromLTRB(left, rampart, right, base), wall);
    for (var x = left; x < right - 4; x += 12) {
      canvas.drawRect(Rect.fromLTRB(x, rampart - 6, x + 7, rampart), wall);
    }
    tower(left, 11, h * .52);
    tower(right, 11, h * .52);
    canvas.drawRRect(
        RRect.fromRectAndCorners(Rect.fromLTRB(w * .73 - 9, base - 21, w * .73 + 9, base),
            topLeft: const Radius.circular(9), topRight: const Radius.circular(9)),
        light);
    hills(canvas, w, h, pick(0xFF7FAF5F, 0xFF22362F), top: .76, bump: .045, waves: .9, shift: 4.4);
    canvas.drawPath(
        Path()
          ..moveTo(w * .7, h * .715)
          ..cubicTo(w * .74, h * .82, w * .4, h * .8, w * .3, h)
          ..lineTo(w * .46, h)
          ..cubicTo(w * .52, h * .86, w * .84, h * .84, w * .76, h * .715)
          ..close(),
        Paint()..color = pick(0xFFF3E4BE, 0xFF7C745F));
    for (final (x, y, r) in const [(.06, .77, 9.0), (.12, .74, 12.0), (.19, .78, 9.0), (.93, .84, 9.0)]) {
      canvas
        ..drawRect(Rect.fromLTRB(w * x - 1.5, h * y, w * x + 1.5, h * y + r * 1.6), dark)
        ..drawCircle(Offset(w * x, h * y), r, Paint()..color = pick(0xFF4F8040, 0xFF182B24));
    }
  }
}

/// A steam train on a bridge between two mountains.
class TrainPainter extends SceneryPainter {
  const TrainPainter(super.colors);

  @override
  (Color, Color) get sky => (pick(0xFFFCE3B6, 0xFF1A1B33), pick(0xFFF5B98A, 0xFF4B3348));

  @override
  void draw(Canvas canvas, double w, double h) {
    canvas.drawCircle(Offset(w * .16, h * .46), h * .12, Paint()..color = pick(0xFFFFF3D0, 0xFFF1EBD3));
    void peak(double x, double top, double half, Color color) {
      canvas
        ..drawPath(
            Path()
              ..moveTo(x - half, h)
              ..lineTo(x, h * top)
              ..lineTo(x + half, h)
              ..close(),
            Paint()..color = color)
        ..drawPath(
            Path()
              ..moveTo(x - half * .2, h * (top + (1 - top) * .2))
              ..lineTo(x, h * top)
              ..lineTo(x + half * .2, h * (top + (1 - top) * .2))
              ..lineTo(x + half * .07, h * (top + (1 - top) * .16))
              ..lineTo(x - half * .04, h * (top + (1 - top) * .23))
              ..close(),
            Paint()..color = Colors.white.withValues(alpha: night ? .5 : .85));
    }

    peak(w * .4, .42, w * .4, pick(0xFFD08A6A, 0xFF3C3150));
    peak(w * .92, .3, w * .45, pick(0xFFB96F55, 0xFF332A48));
    peak(w * .08, .52, w * .32, pick(0xFFA95F49, 0xFF2B243E));

    final rail = h * .72;
    final wood = Paint()
      ..color = pick(0xFF6A3F2B, 0xFF171222)
      ..strokeWidth = 3;
    canvas.drawRect(Rect.fromLTRB(0, rail, w, rail + 5), wood);
    for (var x = -10.0; x < w; x += 34) {
      canvas
        ..drawLine(Offset(x, rail), Offset(x, h), wood)
        ..drawLine(Offset(x, rail + 5), Offset(x + 34, h * .92), wood..strokeWidth = 1.8)
        ..drawLine(Offset(x + 34, rail + 5), Offset(x, h * .92), wood);
      wood.strokeWidth = 3;
    }

    final black = Paint()..color = pick(0xFF2E2A2E, 0xFF0C0A12);
    final red = Paint()..color = const Color(0xFFB23A2C);
    final brass = Paint()..color = const Color(0xFFE7B34C);
    void wheel(double x, double r) {
      canvas
        ..drawCircle(Offset(x, rail - r), r, black)
        ..drawCircle(Offset(x, rail - r), r * .45, brass);
    }

    // Facing right: the engine, then its cars.
    final front = w * .84;
    canvas
      ..drawRRect(RRect.fromRectAndRadius(Rect.fromLTRB(front - 58, rail - 32, front, rail - 9), const Radius.circular(9)), black)
      ..drawRect(Rect.fromLTRB(front - 15, rail - 48, front - 6, rail - 30), black)
      ..drawRect(Rect.fromLTRB(front - 18, rail - 51, front - 3, rail - 46), brass)
      ..drawRect(Rect.fromLTRB(front - 40, rail - 32, front - 36, rail - 9), brass)
      ..drawRect(Rect.fromLTRB(front - 82, rail - 46, front - 54, rail - 7), red)
      ..drawRect(Rect.fromLTRB(front - 86, rail - 50, front - 50, rail - 45), black)
      ..drawRect(Rect.fromLTRB(front - 75, rail - 39, front - 61, rail - 27), brass)
      ..drawPath(
          Path()
            ..moveTo(front - 4, rail - 12)
            ..lineTo(front + 12, rail - 1)
            ..lineTo(front - 4, rail - 1)
            ..close(),
          red);
    for (final (x, r) in [(-70.0, 9.0), (-46.0, 7.0), (-29.0, 7.0), (-12.0, 7.0)]) {
      wheel(front + x, r);
    }
    for (final (i, color) in const [0xFF2F6FB0, 0xFF3F8F4F, 0xFFE3A52C].indexed) {
      final right = front - 92 - i * 54;
      canvas
        ..drawRRect(
            RRect.fromRectAndRadius(Rect.fromLTRB(right - 48, rail - 36, right, rail - 8), const Radius.circular(4)),
            Paint()..color = Color(color))
        ..drawRect(Rect.fromLTRB(right - 2, rail - 14, right + 10, rail - 11), black);
      for (var k = 0; k < 3; k++) {
        canvas.drawRect(Rect.fromLTWH(right - 43 + k * 14, rail - 30, 9, 9), Paint()..color = pick(0xFFFFF3D0, 0xFFFFD887));
      }
      wheel(right - 38, 6);
      wheel(right - 10, 6);
    }
    for (final (i, r) in const [6.0, 9.0, 12.0, 15.0].indexed) {
      canvas.drawCircle(Offset(front - 14 - i * 20, rail - 60 - i * 9), r,
          Paint()..color = Colors.white.withValues(alpha: (night ? .35 : .8) - i * .07));
    }
  }
}

/// A strange land: two moons, floating rocks and tall mesas.
class FarLandPainter extends SceneryPainter {
  const FarLandPainter(super.colors);

  @override
  (Color, Color) get sky => (pick(0xFFF9D9C0, 0xFF1B1238), pick(0xFFE9A6B8, 0xFF5A2C63));

  @override
  void draw(Canvas canvas, double w, double h) {
    canvas
      ..drawCircle(Offset(w * .74, h * .44), h * .2, Paint()..color = pick(0xFFF7F0DC, 0xFFEBD9F2))
      ..drawCircle(Offset(w * .68, h * .4), h * .035, Paint()..color = pick(0xFFE7D9BC, 0xFFCDB6DA))
      ..drawCircle(Offset(w * .79, h * .5), h * .05, Paint()..color = pick(0xFFE7D9BC, 0xFFCDB6DA))
      ..drawCircle(Offset(w * .3, h * .34), h * .055, Paint()..color = pick(0xFFF28C5A, 0xFFF2A65A));
    hills(canvas, w, h, pick(0xFFC98BB0, 0xFF452A63), top: .7, bump: .05, waves: 1.3);
    void mesa(double x, double half, double top, Color color) => canvas.drawPath(
        Path()
          ..moveTo(x - half * 1.25, h)
          ..lineTo(x - half, h * top + 10)
          ..quadraticBezierTo(x - half, h * top, x - half + 10, h * top)
          ..lineTo(x + half - 8, h * top)
          ..quadraticBezierTo(x + half, h * top, x + half, h * top + 12)
          ..lineTo(x + half * 1.3, h)
          ..close(),
        Paint()..color = color);
    mesa(w * .12, 34, .55, pick(0xFFA45C95, 0xFF39215A));
    mesa(w * .93, 38, .6, pick(0xFFA45C95, 0xFF39215A));
    mesa(w * .27, 24, .67, pick(0xFF7F4384, 0xFF2A1848));

    void rock(double x, double y, double half) {
      canvas
        ..drawPath(
            Path()
              ..moveTo(x - half, y)
              ..lineTo(x + half, y)
              ..lineTo(x + half * .45, y + half * .65)
              ..lineTo(x + half * .05, y + half * 1.25)
              ..lineTo(x - half * .5, y + half * .55)
              ..close(),
            Paint()..color = pick(0xFF7F4384, 0xFF2A1848))
        ..drawOval(Rect.fromCenter(center: Offset(x, y), width: half * 2, height: half * .5),
            Paint()..color = pick(0xFF7DB38A, 0xFF3F7F78));
    }

    rock(w * .5, h * .5, 24);
    rock(w * .42, h * .68, 11);
    rock(w * .9, h * .36, 13);
    // Somebody lives there.
    final (x, y) = (w * .5, h * .5);
    canvas
      ..drawRect(Rect.fromLTRB(x - 5, y - 24, x + 5, y), Paint()..color = pick(0xFFFFF6E5, 0xFFD9CDE6))
      ..drawPath(
          Path()
            ..moveTo(x - 9, y - 23)
            ..lineTo(x, y - 37)
            ..lineTo(x + 9, y - 23)
            ..close(),
          Paint()..color = const Color(0xFFD9603B))
      ..drawCircle(Offset(x, y - 15), 2.5, Paint()..color = pick(0xFF7F4384, 0xFFFFD887));
    hills(canvas, w, h, pick(0xFF5E3270, 0xFF1D1138), top: .85, bump: .04, waves: 1.8, shift: 1);
    final reed = Paint()
      ..color = pick(0xFF5E3270, 0xFF1D1138)
      ..strokeWidth = 2.5;
    for (final (i, x) in const [.6, .66, .71, .8].indexed) {
      final top = h * (.72 - (i.isEven ? .05 : 0));
      canvas
        ..drawLine(Offset(w * x, h * .9), Offset(w * x, top), reed)
        ..drawCircle(Offset(w * x, top), 6, Paint()..color = Color(const [0xFFF28C5A, 0xFF58B5A5][i % 2]));
    }
  }
}

/// A fan of cards on red velvet, under a few stars.
class CardTablePainter extends SceneryPainter {
  const CardTablePainter(super.colors);

  @override
  (Color, Color) get sky => (pick(0xFFF6DCCF, 0xFF2A0D17), pick(0xFFD98C8C, 0xFF5A1C2B));

  @override
  void draw(Canvas canvas, double w, double h) {
    final gold = pick(0xFFB98528, 0xFFE0B65A);
    for (final (x, y, r) in const [(.1, .4, 7.0), (.24, .55, 5.0), (.16, .7, 6.0), (.36, .38, 5.0), (.42, .62, 4.0), (.95, .36, 6.0)]) {
      _star(canvas, Offset(w * x, h * y), r, gold);
    }
    final ring = Paint()
      ..color = gold.withValues(alpha: .5)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5;
    canvas
      ..drawCircle(Offset(w * .7, h * .62), h * .34, ring)
      ..drawCircle(Offset(w * .7, h * .62), h * .37, ring);
    for (var i = 0; i < 5; i++) {
      final turn = (i - 2) * .27;
      final foot = Offset(w * .7, h * 1.02);
      card(canvas, foot + Offset(math.sin(turn), -math.cos(turn)) * h * .48, Size(h * .22, h * .37), turn,
          pick(0xFFFFFBF2, 0xFFEFE3D3),
          text: i == 2 ? '21' : '',
          ink: const Color(0xFF26222B),
          fontSize: h * .13,
          symbol: i == 2 ? null : (canvas) => _suit(canvas, i, h * .055));
    }
  }

  /// Drawn, because some phones show these characters as emojis.
  void _suit(Canvas canvas, int suit, double r) {
    final paint = Paint()..color = Color(suit == 1 || suit == 3 ? 0xFFB3202E : 0xFF26222B);
    Path heart() => Path()
      ..moveTo(0, r)
      ..cubicTo(-r * 1.7, -r * .1, -r * .9, -r * 1.35, 0, -r * .45)
      ..cubicTo(r * .9, -r * 1.35, r * 1.7, -r * .1, 0, r)
      ..close();
    final stem = Path()
      ..moveTo(0, r * .1)
      ..lineTo(r * .45, r * 1.2)
      ..lineTo(-r * .45, r * 1.2)
      ..close();
    switch (suit) {
      case 0:
        canvas
          ..save()
          ..rotate(math.pi)
          ..drawPath(heart(), paint)
          ..restore()
          ..drawPath(stem, paint);
      case 1:
        canvas.drawPath(heart(), paint);
      case 3:
        canvas.drawPath(Path()..addPolygon([Offset(0, -r * 1.2), Offset(r * .85, 0), Offset(0, r * 1.2), Offset(-r * .85, 0)], true), paint);
      default:
        for (final (x, y) in const [(0.0, -.6), (-.6, .25), (.6, .25)]) {
          canvas.drawCircle(Offset(x * r, y * r), r * .55, paint);
        }
        canvas.drawPath(stem, paint);
    }
  }

  void _star(Canvas canvas, Offset center, double r, Color color) => canvas.drawPath(
      Path()
        ..addPolygon([
          for (var i = 0; i < 8; i++)
            center + Offset(math.sin(i * math.pi / 4), -math.cos(i * math.pi / 4)) * (i.isEven ? r : r * .35),
        ], true),
      Paint()..color = color);
}

/// Runs of numbered tiles on a table.
class TilesPainter extends SceneryPainter {
  const TilesPainter(super.colors);

  @override
  (Color, Color) get sky => (pick(0xFFCFE8F5, 0xFF10253A), pick(0xFF8FC3E0, 0xFF1F4C6B));

  @override
  void draw(Canvas canvas, double w, double h) {
    const inks = [0xFFC8322B, 0xFF1D5FA8, 0xFFE08A1E, 0xFF2B2B30];
    final ivory = pick(0xFFFFF9EA, 0xFFE9DFC8);
    void tile(double x, double y, double turn, String text, int ink) =>
        card(canvas, Offset(x, y), Size(h * .15, h * .21), turn, ivory, text: text, ink: Color(inks[ink]), fontSize: h * .11);
    for (var i = 0; i < 4; i++) {
      tile(w * .56 + i * h * .165, h * .42 - i * 3, -.06, '${i + 5}', 1);
    }
    for (var i = 0; i < 4; i++) {
      tile(w * .44 + i * h * .165, h * .68 - i * 2, -.04, '11', i);
    }
    tile(w * .1, h * .5, -.35, '3', 0);
    // The joker.
    card(canvas, Offset(w * .25, h * .62), Size(h * .15, h * .21), .25, ivory, ink: Color(inks[0]), symbol: (canvas) {
      final r = h * .045;
      final ink = Paint()..color = Color(inks[0]);
      final line = Paint()
        ..color = Color(inks[0])
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2;
      canvas
        ..drawCircle(Offset.zero, r, line)
        ..drawCircle(Offset(-r * .35, -r * .25), r * .14, ink)
        ..drawCircle(Offset(r * .35, -r * .25), r * .14, ink)
        ..drawArc(Rect.fromCircle(center: Offset.zero, radius: r * .55), .4, math.pi - .8, false, line);
    });
    tile(w * .12, h * .8, .12, '9', 2);
  }
}

/// Columns of cards, from the cold numbers to the hot ones.
class ColumnsPainter extends SceneryPainter {
  const ColumnsPainter(super.colors);

  @override
  (Color, Color) get sky => (pick(0xFFD5F3F0, 0xFF0F2438), pick(0xFFA6DDE8, 0xFF24506B));

  @override
  void draw(Canvas canvas, double w, double h) {
    for (final (x, y, r) in const [(.08, .45, 26.0), (.3, .72, 40.0), (.42, .36, 14.0), (.97, .3, 34.0), (.2, .32, 9.0)]) {
      canvas.drawCircle(Offset(w * x, h * y), r, Paint()..color = Colors.white.withValues(alpha: night ? .06 : .35));
    }
    const values = [('-2', 0xFF3B4BA3), ('0', 0xFF4FB4E6), ('3', 0xFF4CAF50), ('5', 0xFFF2C52E), ('9', 0xFFE8862F), ('12', 0xFFD23B34)];
    final size = Size(h * .17, h * .24);
    for (final (i, (text, color)) in values.indexed) {
      card(canvas, Offset(w * .54 + (i % 3) * h * .2, h * .44 + (i ~/ 3) * h * .27), size, .08, Color(color),
          text: text, ink: i == 3 ? const Color(0xFF3A2E00) : Colors.white, fontSize: h * .1);
    }
    card(canvas, Offset(w * .12, h * .62), size, -.3, pick(0xFF1C8C9C, 0xFF2B6E86), text: '?', fontSize: h * .12);
    card(canvas, Offset(w * .29, h * .55), size, .18, const Color(0xFF4CAF50), text: '1', fontSize: h * .1);
  }
}

/// Rays like an old show, and a row of numbers.
class RaysPainter extends SceneryPainter {
  const RaysPainter(super.colors);

  @override
  (Color, Color) get sky => (pick(0xFFBFEDE6, 0xFF0C2C33), pick(0xFF8ADBD0, 0xFF14525A));

  @override
  void draw(Canvas canvas, double w, double h) {
    final center = Offset(w * .72, h * .58);
    final ray = Paint()..color = pick(0xFFFFE38A, 0xFF1F6E70).withValues(alpha: night ? .6 : .75);
    for (var i = 0; i < 12; i++) {
      final a = i * math.pi / 6;
      canvas.drawPath(
          Path()
            ..moveTo(center.dx, center.dy)
            ..lineTo(center.dx + math.cos(a) * w * 1.3, center.dy + math.sin(a) * w * 1.3)
            ..lineTo(center.dx + math.cos(a + .26) * w * 1.3, center.dy + math.sin(a + .26) * w * 1.3)
            ..close(),
          ray);
    }
    final cream = pick(0xFFFFF7DF, 0xFFEFE3C4);
    for (final (x, y, turn, text, ink) in [
      (.1, .5, -.25, '2', 0xFFD5572F),
      (.25, .66, .12, '11', 0xFF2B7DA6),
      (.42, .5, -.08, '5', 0xFF3C8E55),
      (.94, .42, .3, '+4', 0xFFE08A1E),
    ]) {
      card(canvas, Offset(w * x, h * y), Size(h * .17, h * .24), turn, cream, text: text, ink: Color(ink), fontSize: h * .11);
    }
    card(canvas, center, Size(h * .3, h * .42), .07, const Color(0xFFE4572E), text: '7', ink: cream, fontSize: h * .32, radius: 10);
  }
}

/// A bull in its meadow.
class BullPainter extends SceneryPainter {
  const BullPainter(super.colors);

  @override
  (Color, Color) get sky => (pick(0xFFFFE9C2, 0xFF251722), pick(0xFFF9C48E, 0xFF5B2E33));

  @override
  void draw(Canvas canvas, double w, double h) {
    canvas.drawCircle(Offset(w * .2, h * .46), h * .12, Paint()..color = pick(0xFFF08A3C, 0xFFF1E3C4));
    hills(canvas, w, h, pick(0xFFB9C777, 0xFF3A4034), top: .7, bump: .05, shift: 1);
    // The fence.
    final wood = Paint()..color = pick(0xFF94623C, 0xFF4A332A);
    for (var x = 8.0; x < w * .52; x += 32) {
      canvas.drawRect(Rect.fromLTRB(x, h * .64, x + 6, h * .84), wood);
    }
    canvas
      ..drawRect(Rect.fromLTRB(0, h * .68, w * .52, h * .705), wood)
      ..drawRect(Rect.fromLTRB(0, h * .755, w * .52, h * .78), wood);

    final u = h * .01;
    canvas
      ..save()
      ..translate(w * .73, h * .6);
    Path both(void Function(Path path, double side) draw) {
      final path = Path();
      draw(path, -1);
      draw(path, 1);
      return path;
    }

    final hide = Paint()..color = pick(0xFF8E2F28, 0xFF7B2B29);
    canvas
      ..drawPath(
          both((p, s) => p
            ..moveTo(s * 9 * u, -14 * u)
            ..cubicTo(s * 22 * u, -13 * u, s * 29 * u, -20 * u, s * 27 * u, -32 * u)
            ..cubicTo(s * 36 * u, -18 * u, s * 28 * u, -3 * u, s * 10 * u, -5 * u)
            ..close()),
          Paint()..color = pick(0xFFFFF4DC, 0xFFE8D9BC))
      ..drawPath(
          both((p, s) => p
            ..moveTo(s * 12 * u, -5 * u)
            ..quadraticBezierTo(s * 25 * u, -6 * u, s * 28 * u, 3 * u)
            ..quadraticBezierTo(s * 18 * u, 7 * u, s * 11 * u, 2 * u)
            ..close()),
          hide)
      ..drawPath(
          Path()
            ..moveTo(-14 * u, -13 * u)
            ..quadraticBezierTo(0, -21 * u, 14 * u, -13 * u)
            ..quadraticBezierTo(16 * u, 4 * u, 9 * u, 17 * u)
            ..lineTo(-9 * u, 17 * u)
            ..quadraticBezierTo(-16 * u, 4 * u, -14 * u, -13 * u)
            ..close(),
          hide)
      ..drawOval(Rect.fromCenter(center: Offset(0, 17 * u), width: 25 * u, height: 16 * u),
          Paint()..color = pick(0xFFE9B79B, 0xFFC99682));
    final black = Paint()..color = const Color(0xFF2A1614);
    for (final s in const [-1, 1]) {
      canvas
        ..drawCircle(Offset(s * 6.5 * u, -2 * u), 2.4 * u, Paint()..color = Colors.white)
        ..drawCircle(Offset(s * 6 * u, -1.4 * u), 1.3 * u, black)
        ..drawOval(Rect.fromCenter(center: Offset(s * 5 * u, 16 * u), width: 3 * u, height: 4.4 * u), black);
    }
    canvas
      ..drawArc(
          Rect.fromCenter(center: Offset(0, 21 * u), width: 9 * u, height: 10 * u),
          -.3,
          math.pi + .6,
          false,
          Paint()
            ..color = const Color(0xFFE7B34C)
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.6 * u)
      ..restore();
    hills(canvas, w, h, pick(0xFF8BA653, 0xFF262C22), top: .88, bump: .03, waves: 1.6, shift: 3);
  }
}

/// A square of cards with a row being pushed.
class SlidePainter extends SceneryPainter {
  const SlidePainter(super.colors);

  @override
  (Color, Color) get sky => (pick(0xFFF3E0CC, 0xFF24170F), pick(0xFFDDB594, 0xFF553723));

  @override
  void draw(Canvas canvas, double w, double h) {
    // Wood.
    final grain = Paint()
      ..color = pick(0xFF9A6A45, 0xFF8A6246).withValues(alpha: .22)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2;
    for (var i = 0; i < 9; i++) {
      final y = h * .1 * i + 12;
      canvas.drawPath(
          Path()
            ..moveTo(0, y)
            ..cubicTo(w * .3, y + 14 * math.sin(i * 1.7), w * .6, y - 14 * math.cos(i * 1.3), w, y + 5),
          grain);
    }
    const inks = [0xFF2E9E8F, 0xFFD9553B, 0xFF3F6FB5, 0xFFE3A52C, 0xFF7E57A0];
    const rows = [[3, 7, 7, 1], [5, 2, 9, 4], [8, 8, 6, 2]];
    final side = h * .175;
    for (final (r, row) in rows.indexed) {
      for (final (c, value) in row.indexed) {
        card(canvas, Offset(w * .5 + c * side * 1.1 + (r == 1 ? side * .45 : 0), h * .37 + r * side * 1.1),
            Size(side, side), 0, Color(inks[value % 5]),
            text: '$value', fontSize: side * .55);
      }
    }
    final (x, y) = (w * .5 - side * .75, h * .37 + side * 1.1);
    card(canvas, Offset(w * .13, y), Size(side, side), -.1, Color(inks[1]), text: '6', fontSize: side * .55);
    canvas.drawPath(
        Path()
          ..moveTo(w * .23, y - 5)
          ..lineTo(x - 6, y - 5)
          ..lineTo(x - 6, y - 14)
          ..lineTo(x + 10, y)
          ..lineTo(x - 6, y + 14)
          ..lineTo(x - 6, y + 5)
          ..lineTo(w * .23, y + 5)
          ..close(),
        Paint()..color = pick(0xFF7D4A2B, 0xFFE9C9A8));
  }
}

/// Dice and pawns, for all the other games.
class DicePainter extends SceneryPainter {
  const DicePainter(super.colors);

  @override
  (Color, Color) get sky => (pick(0xFFDCEBF5, 0xFF14202C), pick(0xFFB4D0E2, 0xFF2D4960));

  @override
  void draw(Canvas canvas, double w, double h) {
    hills(canvas, w, h, pick(0xFF92B8D0, 0xFF223B50), top: .74, bump: .03);
    void pawn(double x, double size, int color) {
      final foot = h * .84;
      final paint = Paint()..color = Color(color);
      canvas
        ..drawPath(
            Path()
              ..moveTo(x - size * .5, foot)
              ..quadraticBezierTo(x - size * .42, foot - size * .25, x - size * .16, foot - size * .95)
              ..lineTo(x + size * .16, foot - size * .95)
              ..quadraticBezierTo(x + size * .42, foot - size * .25, x + size * .5, foot)
              ..close(),
            paint)
        ..drawCircle(Offset(x, foot - size * 1.12), size * .34, paint)
        ..drawCircle(Offset(x - size * .1, foot - size * 1.2), size * .09, Paint()..color = Colors.white54);
    }

    pawn(w * .1, 34, 0xFF3F8F4F);
    pawn(w * .24, 42, 0xFFC8402F);
    pawn(w * .4, 34, 0xFFE3B22C);
    void die(double x, double y, double side, double turn, List<int> dots, Color color, Color ink) {
      card(canvas, Offset(x, y), Size(side, side), turn, color, ink: ink, radius: side * .2);
      canvas
        ..save()
        ..translate(x, y)
        ..rotate(turn);
      for (final d in dots) {
        canvas.drawCircle(Offset((d % 3 - 1) * side * .27, (d ~/ 3 - 1) * side * .27), side * .085, Paint()..color = ink);
      }
      canvas.restore();
    }

    die(w * .64, h * .6, h * .29, -.2, const [0, 2, 4, 6, 8], pick(0xFFFFFFFF, 0xFFE6EAF0), const Color(0xFF23364A));
    die(w * .86, h * .5, h * .23, .3, const [0, 4, 8], const Color(0xFFC8402F), Colors.white);
  }
}
