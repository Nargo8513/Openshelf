import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../utils/score_sheets.dart';

/// The mood of a score sheet: its colours and a landscape behind the title.
/// Everything is drawn here: the pictures of the games belong to their
/// publishers, and this repository is public.
class ScoreScenery {
  final Color seed;
  final CustomPainter Function(ColorScheme colors) painter;
  const ScoreScenery(this.seed, this.painter);

  static final _all = {ScoreSheet.naishi: ScoreScenery(const Color(0xFFB3392F), JapanPainter.new)};

  static ScoreScenery? of(ScoreSheet sheet) => _all[sheet];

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
            fontFamily: 'serif', fontSize: 24, fontWeight: FontWeight.w600, letterSpacing: 2, color: colors.onSurface),
      ),
    );
  }
}

/// Puts the landscape at the top of the page, melting into the background.
class SceneryBackground extends StatelessWidget {
  final ScoreScenery scenery;
  final Widget child;
  const SceneryBackground({super.key, required this.scenery, required this.child});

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
          height: MediaQuery.paddingOf(context).top + 230,
          child: ExcludeSemantics(child: RepaintBoundary(child: CustomPaint(painter: scenery.painter(colors)))),
        ),
        Positioned.fill(child: child),
      ]),
    );
  }
}

/// A red sun, or the moon in dark mode, over hills in the mist, with a torii
/// and a branch of cherry blossom.
class JapanPainter extends CustomPainter {
  final ColorScheme colors;
  const JapanPainter(this.colors);

  @override
  void paint(Canvas canvas, Size size) {
    final night = colors.brightness == Brightness.dark;
    final (w, h) = (size.width, size.height);
    final sky = Offset.zero & size;
    canvas.clipRect(sky);
    canvas.drawRect(
        sky,
        Paint()
          ..shader = LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: night
                      ? const [Color(0xFF141A33), Color(0xFF3A2A45)]
                      : const [Color(0xFFFBE9DC), Color(0xFFF7D3C4)])
              .createShader(sky));

    canvas.drawCircle(Offset(w * .7, h * .46), h * .23,
        Paint()..color = night ? const Color(0xFFF3E7C9) : const Color(0xFFD9483B));

    // Three rows of hills, the nearest one the darkest.
    final hills = night
        ? const [Color(0xFF39335A), Color(0xFF2B2747), Color(0xFF1D1A33)]
        : const [Color(0xFFE3B3AB), Color(0xFFC48A8B), Color(0xFF8C5660)];
    for (final (i, color) in hills.indexed) {
      final path = Path()..moveTo(0, h);
      for (var x = 0.0; x <= w + 4; x += 4) {
        final t = x / w * math.pi * 2;
        path.lineTo(x, h * (.6 + .11 * i) - h * .07 * math.sin(t * (.8 + .35 * i) + 1.7 * i) - h * .025 * math.sin(t * 2.6 + i));
      }
      canvas.drawPath(path..lineTo(w, h), Paint()..color = color);
    }

    _torii(canvas, Offset(w * .7, h * .9), h * .34, night ? const Color(0xFFB8453A) : const Color(0xFFA32A22));
    _branch(canvas, w, night);

    // Into the page below.
    canvas.drawRect(
        sky,
        Paint()
          ..shader = LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              stops: const [.72, 1],
              colors: [colors.surface.withValues(alpha: 0), colors.surface]).createShader(sky));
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

  void _branch(Canvas canvas, double w, bool night) {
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

  @override
  bool shouldRepaint(JapanPainter old) => old.colors != colors;
}
