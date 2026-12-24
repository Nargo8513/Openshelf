import 'dart:math';

import 'package:flutter/material.dart';

/// A wrapped present, drawn by the code. [torn] goes from 0, closed, to 1,
/// when the two halves of the paper have left.
class ParcelPainter extends CustomPainter {
  /// Any number: picks the colors.
  final int style;
  final double torn;
  const ParcelPainter({this.style = 0, this.torn = 0});

  static const _papers = [
    (Color(0xFFB3423A), Color(0xFFC95A50), Color(0xFFF2C14E)),
    (Color(0xFF2F6B5E), Color(0xFF3F8272), Color(0xFFF3E3C3)),
    (Color(0xFF34568B), Color(0xFF466BA5), Color(0xFFF2A65A)),
    (Color(0xFF6B4A86), Color(0xFF805C9E), Color(0xFFF5D76E)),
  ];

  @override
  void paint(Canvas canvas, Size size) {
    final s = size.shortestSide;
    canvas.save();
    canvas.translate((size.width - s) / 2, (size.height - s) / 2);
    canvas.scale(s / 100);
    final (paper, stripe, ribbon) = _papers[style.abs() % _papers.length];
    const box = Rect.fromLTRB(12, 30, 88, 92);

    canvas.drawOval(const Rect.fromLTRB(10, 88, 90, 97), Paint()..color = Colors.black.withValues(alpha: 0.18));

    // The plain box under the paper keeps its secret.
    canvas.drawRRect(RRect.fromRectAndRadius(box, const Radius.circular(3)), Paint()..color = const Color(0xFFC79A63));
    canvas.drawRect(Rect.fromLTRB(box.left, 44, box.right, 45.2), Paint()..color = const Color(0xFFA87B48));
    final mark = TextPainter(
        text: const TextSpan(
            text: '?', style: TextStyle(fontSize: 34, height: 1, fontWeight: FontWeight.w900, color: Color(0xFF6E4A22))),
        textDirection: TextDirection.ltr)
      ..layout();
    mark.paint(canvas, Offset(50 - mark.width / 2, 50));

    // Wrapping, in two halves along a jagged line.
    final edge = [for (var i = 0; i <= 10; i++) Offset(50 + (i.isEven ? -3.0 : 3.0) + (i % 3 - 1), 28 + i * 6.6)];
    for (final side in const [-1.0, 1.0]) {
      final half = Path()..moveTo(side < 0 ? 0 : 100, 28);
      for (final point in edge) {
        half.lineTo(point.dx, point.dy);
      }
      half
        ..lineTo(side < 0 ? 0 : 100, 94)
        ..close();
      canvas.save();
      canvas.translate(side * torn * 46, torn * torn * 16);
      canvas.rotate(side * torn * 0.35);
      final fade = torn < 0.75 ? 1.0 : ((1 - torn) * 4).clamp(0.0, 1.0);
      canvas.saveLayer(const Rect.fromLTRB(-20, -20, 120, 120), Paint()..color = Colors.white.withValues(alpha: fade));
      // Whole, no line may show where it will tear.
      if (torn > 0) canvas.clipPath(half);
      canvas.clipRRect(RRect.fromRectAndRadius(box, const Radius.circular(3)));
      canvas.drawRect(box, Paint()..color = paper);
      for (var x = -40.0; x < 100; x += 14) {
        canvas.drawPath(
            Path()..addPolygon([Offset(x, 92), Offset(x + 6, 92), Offset(x + 46, 30), Offset(x + 40, 30)], true),
            Paint()..color = stripe);
      }
      canvas.drawRect(const Rect.fromLTRB(12, 56, 88, 65), Paint()..color = ribbon);
      if (torn == 0) canvas.drawRect(const Rect.fromLTRB(45.5, 30, 54.5, 92), Paint()..color = ribbon);
      canvas.restore();
      canvas.restore();
    }

    // The bow goes with the first tear.
    final bow = (1 - torn * 3).clamp(0.0, 1.0);
    if (bow > 0) {
      canvas.save();
      canvas.translate(50, 30 - (1 - bow) * 24);
      canvas.rotate((1 - bow) * 0.8);
      final fill = Paint()..color = ribbon.withValues(alpha: bow);
      final line = Paint()
        ..color = Colors.black.withValues(alpha: 0.22 * bow)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 0.8;
      for (final side in const [-1.0, 1.0]) {
        final loop = Path()
          ..moveTo(0, 0)
          ..cubicTo(side * 8, -20, side * 28, -22, side * 25, -8)
          ..cubicTo(side * 23, 2, side * 8, 3, 0, 0)
          ..close();
        canvas.drawPath(loop, fill);
        canvas.drawPath(loop, line);
      }
      canvas.drawCircle(Offset.zero, 4.6, fill);
      canvas.drawCircle(Offset.zero, 4.6, line);
      canvas.restore();
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(ParcelPainter old) => old.torn != torn || old.style != style;
}

/// Paper falling once, from the top to the bottom.
class ConfettiPainter extends CustomPainter {
  final double time;
  const ConfettiPainter(this.time);

  static const _colors = [Color(0xFFB3423A), Color(0xFFF2C14E), Color(0xFF2F6B5E), Color(0xFF466BA5), Color(0xFFF2A65A)];

  @override
  void paint(Canvas canvas, Size size) {
    if (time <= 0 || time >= 1) return;
    // The same pieces in every frame.
    final random = Random(7);
    for (var i = 0; i < 90; i++) {
      final x = random.nextDouble() * size.width;
      final delay = random.nextDouble() * 0.35;
      final speed = 1.0 + random.nextDouble() * 0.6;
      final turn = random.nextDouble() * 6;
      final wide = 5 + random.nextDouble() * 6;
      final progress = (time - delay) * speed / 0.65;
      if (progress <= 0) continue;
      canvas.save();
      canvas.translate(x + sin(progress * 6 + turn) * 14, progress * (size.height + 40) - 20);
      canvas.rotate(turn + progress * 7);
      canvas.drawRect(Rect.fromCenter(center: Offset.zero, width: wide, height: wide * 0.55),
          Paint()..color = _colors[i % _colors.length].withValues(alpha: time > 0.8 ? (1 - time) * 5 : 1));
      canvas.restore();
    }
  }

  @override
  bool shouldRepaint(ConfettiPainter old) => old.time != time;
}
