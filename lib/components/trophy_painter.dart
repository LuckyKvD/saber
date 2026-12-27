import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:saber/data/move/achievements.dart';

const _tones = {
  TrophyTier.bronze: (Color(0xFFF0B27A), Color(0xFFB0622A), Color(0xFF7A3F14)),
  TrophyTier.silver: (Color(0xFFF1F4F9), Color(0xFF98A4B8), Color(0xFF5C687D)),
  TrophyTier.gold: (Color(0xFFFFE27A), Color(0xFFE9A200), Color(0xFF9A6200)),
  TrophyTier.diamond: (Color(0xFFB8F3FF), Color(0xFF14B5D9), Color(0xFF05708C)),
};

/// Zeichnet in einem Raster von 100 × 100.
class TrophyPainter extends CustomPainter {
  TrophyPainter(this.tier, this.shape);
  final TrophyTier tier;
  final TrophyShape shape;

  @override
  void paint(Canvas canvas, Size size) {
    canvas
      ..save()
      ..scale(size.width / 100, size.height / 100);
    final (light, base, dark) = _tones[tier]!;
    Paint shade(Rect r) => Paint()..shader = LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [light, base, dark]).createShader(r);
    if (tier == TrophyTier.gold || tier == TrophyTier.diamond) _laurel(canvas, dark);
    if (shape == TrophyShape.cup) {
      _cup(canvas, shade(const Rect.fromLTWH(12, 6, 76, 88)), dark);
    } else {
      _medal(canvas, shade(const Rect.fromLTWH(17, 26, 66, 66)), dark);
      canvas
        ..save()
        ..translate(29, 38)
        ..scale(0.42);
      _symbol(canvas, dark);
      canvas.restore();
    }
    if (tier == TrophyTier.diamond) {
      for (final (x, y, r) in const [(12.0, 18.0, 9.0), (89.0, 30.0, 7.0), (82.0, 8.0, 5.0)]) {
        _sparkle(canvas, Offset(x, y), r);
      }
    }
    canvas.restore();
  }

  void _laurel(Canvas canvas, Color color) {
    final leaf = Paint()..color = color.withValues(alpha: 0.75);
    for (final side in const [-1.0, 1.0]) {
      for (var i = 0; i < 6; i++) {
        final a = math.pi / 2 + side * (0.55 + i * 0.34);
        final at = Offset(50 + 44 * math.cos(a), 55 + 41 * math.sin(a));
        canvas
          ..save()
          ..translate(at.dx, at.dy)
          ..rotate(a + side * 0.9)
          ..drawOval(const Rect.fromLTWH(-3, -7.5, 6, 15), leaf)
          ..restore();
      }
    }
  }

  void _cup(Canvas canvas, Paint fill, Color dark) {
    final handle = Paint()
      ..color = dark
      ..style = PaintingStyle.stroke
      ..strokeWidth = 6;
    canvas
      ..drawArc(const Rect.fromLTWH(14, 14, 30, 30), 1.2, 3.5, false, handle)
      ..drawArc(const Rect.fromLTWH(56, 14, 30, 30), -1.55, 3.5, false, handle)
      ..drawPath(
        Path()
          ..moveTo(26, 9)
          ..lineTo(74, 9)
          ..cubicTo(74, 46, 62, 60, 50, 60)
          ..cubicTo(38, 60, 26, 46, 26, 9),
        fill,
      )
      ..drawRect(const Rect.fromLTWH(45, 58, 10, 18), fill)
      ..drawRRect(RRect.fromLTRBR(30, 75, 70, 90, const Radius.circular(4)), fill)
      ..drawRRect(RRect.fromLTRBR(33, 14, 39, 38, const Radius.circular(3)), Paint()..color = const Color(0x80FFFFFF));
    canvas
      ..save()
      ..translate(40, 18)
      ..scale(0.2)
      ..drawPath(_star(), Paint()..color = const Color(0xE6FFFFFF))
      ..restore();
  }

  void _medal(Canvas canvas, Paint fill, Color dark) {
    Path band(double x, double lean) => Path()
      ..moveTo(x, 2)
      ..lineTo(x + 18, 2)
      ..lineTo(x + 18 + lean, 40)
      ..lineTo(x + lean, 40)
      ..close();
    canvas
      ..drawPath(band(24, 14), Paint()..color = const Color(0xFFD9364F))
      ..drawPath(band(58, -14), Paint()..color = const Color(0xFF2B63C6))
      ..drawCircle(const Offset(50, 59), 33, fill)
      ..drawCircle(
        const Offset(50, 59),
        33,
        Paint()
          ..color = dark
          ..style = PaintingStyle.stroke
          ..strokeWidth = 3,
      )
      ..drawCircle(const Offset(50, 59), 26, Paint()..color = const Color(0xF2FFFFFF))
      ..drawArc(
        const Rect.fromLTWH(20, 29, 60, 60),
        3.5,
        1.3,
        false,
        Paint()
          ..color = const Color(0xCCFFFFFF)
          ..style = PaintingStyle.stroke
          ..strokeCap = StrokeCap.round
          ..strokeWidth = 3,
      );
  }

  void _sparkle(Canvas canvas, Offset c, double r) {
    canvas.drawPath(
      Path()
        ..moveTo(c.dx, c.dy - r)
        ..quadraticBezierTo(c.dx, c.dy, c.dx + r, c.dy)
        ..quadraticBezierTo(c.dx, c.dy, c.dx, c.dy + r)
        ..quadraticBezierTo(c.dx, c.dy, c.dx - r, c.dy)
        ..quadraticBezierTo(c.dx, c.dy, c.dx, c.dy - r),
      Paint()..color = const Color(0xFF00C2F0),
    );
  }

  static Path _star() {
    final p = Path();
    for (var i = 0; i < 10; i++) {
      final a = -math.pi / 2 + i * math.pi / 5, r = i.isEven ? 50.0 : 22.0;
      final x = 50 + r * math.cos(a), y = 52 + r * math.sin(a);
      i == 0 ? p.moveTo(x, y) : p.lineTo(x, y);
    }
    return p..close();
  }

  static Path _poly(List<double> xy) {
    final p = Path()..moveTo(xy[0], xy[1]);
    for (var i = 2; i < xy.length; i += 2) {
      p.lineTo(xy[i], xy[i + 1]);
    }
    return p..close();
  }

  /// Das Sinnbild in einem Feld von 100 × 100.
  void _symbol(Canvas c, Color color) {
    final f = Paint()..color = color;
    final s = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..strokeWidth = 9;
    final white = Paint()..color = const Color(0xFFFFFFFF);
    Path heart() => Path()
      ..moveTo(50, 90)
      ..cubicTo(8, 62, 2, 38, 14, 22)
      ..cubicTo(26, 8, 44, 12, 50, 28)
      ..cubicTo(56, 12, 74, 8, 86, 22)
      ..cubicTo(98, 38, 92, 62, 50, 90);
    switch (shape) {
      case TrophyShape.cup:
        break;
      case TrophyShape.shoe:
        c
          ..drawPath(
            Path()
              ..moveTo(8, 30)
              ..lineTo(34, 24)
              ..quadraticBezierTo(48, 52, 70, 54)
              ..quadraticBezierTo(94, 58, 94, 72)
              ..lineTo(8, 72)
              ..close(),
            f,
          )
          ..drawRRect(RRect.fromLTRBR(6, 77, 96, 87, const Radius.circular(5)), f)
          ..drawLine(const Offset(40, 46), const Offset(52, 38), s..strokeWidth = 6)
          ..drawLine(const Offset(49, 55), const Offset(61, 47), s);
      case TrophyShape.star:
        c.drawPath(_star(), f);
      case TrophyShape.flame:
        c
          ..drawPath(
            Path()
              ..moveTo(52, 4)
              ..cubicTo(58, 28, 86, 36, 84, 64)
              ..cubicTo(82, 86, 66, 96, 50, 96)
              ..cubicTo(30, 96, 16, 82, 16, 62)
              ..cubicTo(16, 48, 24, 38, 32, 32)
              ..cubicTo(32, 46, 40, 50, 44, 46)
              ..cubicTo(36, 30, 46, 14, 52, 4),
            f,
          )
          ..drawOval(const Rect.fromLTWH(38, 62, 24, 30), Paint()..color = const Color(0xFFFFC233));
      case TrophyShape.crown:
        c
          ..drawPath(_poly(const [8, 26, 30, 50, 50, 14, 70, 50, 92, 26, 84, 74, 16, 74]), f)
          ..drawRRect(RRect.fromLTRBR(16, 80, 84, 90, const Radius.circular(4)), f)
          ..drawCircle(const Offset(8, 22), 7, f)
          ..drawCircle(const Offset(50, 10), 7, f)
          ..drawCircle(const Offset(92, 22), 7, f);
      case TrophyShape.mountain:
        c
          ..drawPath(_poly(const [2, 86, 36, 24, 52, 52, 66, 34, 98, 86]), f)
          ..drawPath(_poly(const [36, 24, 46, 42, 40, 38, 35, 44, 30, 36, 27, 41]), white)
          ..drawLine(const Offset(36, 24), const Offset(36, 6), s..strokeWidth = 5)
          ..drawPath(_poly(const [36, 6, 58, 12, 36, 19]), Paint()..color = const Color(0xFFD9364F));
      case TrophyShape.rocket:
        c
          ..drawPath(
            Path()
              ..moveTo(50, 2)
              ..cubicTo(72, 18, 74, 48, 64, 70)
              ..lineTo(36, 70)
              ..cubicTo(26, 48, 28, 18, 50, 2),
            f,
          )
          ..drawPath(_poly(const [34, 48, 16, 76, 37, 68]), f)
          ..drawPath(_poly(const [66, 48, 84, 76, 63, 68]), f)
          ..drawCircle(const Offset(50, 32), 10, white)
          ..drawPath(_poly(const [40, 75, 60, 75, 50, 100]), Paint()..color = const Color(0xFFF08C00));
      case TrophyShape.heart:
        c
          ..drawPath(heart(), f)
          ..drawPath(
            Path()
              ..moveTo(16, 50)
              ..lineTo(34, 50)
              ..lineTo(44, 32)
              ..lineTo(55, 66)
              ..lineTo(64, 50)
              ..lineTo(84, 50),
            s
              ..color = const Color(0xFFFFFFFF)
              ..strokeWidth = 7,
          );
      case TrophyShape.scale:
        c
          ..drawRRect(RRect.fromLTRBR(10, 14, 90, 92, const Radius.circular(18)), f)
          ..drawArc(const Rect.fromLTWH(26, 24, 48, 44), math.pi, math.pi, true, white)
          ..drawLine(const Offset(50, 46), const Offset(62, 32), s..strokeWidth = 5);
      case TrophyShape.feather:
        c
          ..drawPath(
            Path()
              ..moveTo(86, 8)
              ..cubicTo(52, 8, 22, 36, 24, 74)
              ..cubicTo(62, 76, 88, 46, 86, 8),
            f,
          )
          ..drawLine(const Offset(12, 92), const Offset(64, 34), s..strokeWidth = 6)
          ..drawLine(
            const Offset(30, 72),
            const Offset(66, 32),
            Paint()
              ..color = const Color(0xFFFFFFFF)
              ..strokeWidth = 4,
          );
      case TrophyShape.moon:
        c.drawPath(
          Path.combine(PathOperation.difference, Path()..addOval(const Rect.fromLTWH(8, 14, 76, 76)), Path()..addOval(const Rect.fromLTWH(34, 2, 70, 70))),
          f,
        );
        c
          ..save()
          ..translate(62, 14)
          ..scale(0.3)
          ..drawPath(_star(), f)
          ..restore();
      case TrophyShape.book:
        c
          ..drawPath(
            Path()
              ..moveTo(48, 24)
              ..quadraticBezierTo(30, 10, 6, 18)
              ..lineTo(6, 80)
              ..quadraticBezierTo(30, 72, 48, 86)
              ..close(),
            f,
          )
          ..drawPath(
            Path()
              ..moveTo(52, 24)
              ..quadraticBezierTo(70, 10, 94, 18)
              ..lineTo(94, 80)
              ..quadraticBezierTo(70, 72, 52, 86)
              ..close(),
            f,
          );
      case TrophyShape.film:
        c
          ..drawRRect(RRect.fromLTRBR(8, 42, 92, 90, const Radius.circular(6)), f)
          ..drawPath(_poly(const [8, 22, 88, 8, 92, 26, 12, 40]), f);
        for (final x in const [24.0, 46.0, 68.0]) {
          c.drawPath(_poly([x, 19, x + 10, 17, x + 2, 36, x - 8, 38]), white);
        }
        c.drawPath(_poly(const [40, 54, 66, 66, 40, 80]), white);
      case TrophyShape.sprout:
        c
          ..drawLine(const Offset(50, 92), const Offset(50, 48), s)
          ..drawPath(
            Path()
              ..moveTo(50, 56)
              ..quadraticBezierTo(14, 56, 8, 24)
              ..quadraticBezierTo(44, 18, 50, 56),
            f,
          )
          ..drawPath(
            Path()
              ..moveTo(50, 46)
              ..quadraticBezierTo(56, 10, 94, 12)
              ..quadraticBezierTo(90, 46, 50, 46),
            f,
          );
      case TrophyShape.bolt:
        c.drawPath(_poly(const [60, 2, 18, 58, 46, 58, 36, 98, 84, 38, 55, 38]), f);
      case TrophyShape.compass:
        c
          ..drawCircle(const Offset(50, 50), 43, s)
          ..drawPath(_poly(const [70, 26, 56, 56, 44, 44]), Paint()..color = const Color(0xFFD9364F))
          ..drawPath(_poly(const [30, 74, 44, 44, 56, 56]), f);
      case TrophyShape.flag:
        c
          ..drawLine(const Offset(20, 8), const Offset(20, 94), s)
          ..drawRect(const Rect.fromLTWH(24, 12, 66, 44), f);
        for (var x = 0; x < 3; x++) {
          for (var y = 0; y < 2; y++) {
            if ((x + y).isEven) c.drawRect(Rect.fromLTWH(24 + x * 22, 12 + y * 22, 22, 22), white);
          }
        }
        c.drawRect(const Rect.fromLTWH(24, 12, 66, 44), s..strokeWidth = 4);
      case TrophyShape.drop:
        c
          ..drawPath(
            Path()
              ..moveTo(50, 4)
              ..cubicTo(66, 32, 82, 48, 82, 66)
              ..cubicTo(82, 84, 68, 96, 50, 96)
              ..cubicTo(32, 96, 18, 84, 18, 66)
              ..cubicTo(18, 48, 34, 32, 50, 4),
            f,
          )
          ..drawOval(const Rect.fromLTWH(31, 56, 11, 22), white);
      case TrophyShape.spade:
        c
          ..drawPath(
            Path()
              ..moveTo(50, 4)
              ..cubicTo(62, 26, 94, 40, 94, 60)
              ..cubicTo(94, 80, 66, 84, 54, 66)
              ..lineTo(64, 94)
              ..lineTo(36, 94)
              ..lineTo(46, 66)
              ..cubicTo(34, 84, 6, 80, 6, 60)
              ..cubicTo(6, 40, 38, 26, 50, 4),
            f,
          );
      case TrophyShape.die:
        c.drawRRect(RRect.fromLTRBR(10, 10, 90, 90, const Radius.circular(18)), f);
        for (final (x, y) in const [(30.0, 30.0), (70.0, 30.0), (50.0, 50.0), (30.0, 70.0), (70.0, 70.0)]) {
          c.drawCircle(Offset(x, y), 8, white);
        }
      case TrophyShape.king:
        c
          ..drawRect(const Rect.fromLTWH(45, 2, 10, 26), f)
          ..drawRect(const Rect.fromLTWH(36, 8, 28, 9), f)
          ..drawPath(_poly(const [20, 36, 40, 26, 50, 36, 60, 26, 80, 36, 68, 76, 32, 76]), f)
          ..drawRRect(RRect.fromLTRBR(20, 80, 80, 94, const Radius.circular(6)), f);
      case TrophyShape.checker:
        for (final y in const [66.0, 40.0]) {
          c
            ..drawOval(Rect.fromCenter(center: Offset(50, y + 12), width: 84, height: 38), f)
            ..drawOval(Rect.fromCenter(center: Offset(50, y), width: 84, height: 38), white)
            ..drawOval(Rect.fromCenter(center: Offset(50, y), width: 74, height: 30), f);
        }
        c.drawOval(Rect.fromCenter(center: const Offset(50, 40), width: 44, height: 16), s..color = const Color(0xFFFFFFFF)..strokeWidth = 4);
      case TrophyShape.sun:
        c.drawCircle(const Offset(50, 50), 21, f);
        for (var i = 0; i < 8; i++) {
          final a = i * math.pi / 4, d = Offset(math.cos(a), math.sin(a));
          c.drawLine(const Offset(50, 50) + d * 33, const Offset(50, 50) + d * 45, s);
        }
      case TrophyShape.hat:
        c
          ..drawRRect(RRect.fromLTRBR(26, 10, 74, 74, const Radius.circular(6)), f)
          ..drawRRect(RRect.fromLTRBR(6, 72, 94, 86, const Radius.circular(7)), f)
          ..drawRect(const Rect.fromLTWH(26, 54, 48, 12), Paint()..color = const Color(0xFFD9364F));
      case TrophyShape.masks:
        for (final (x, y, happy) in const [(4.0, 8.0, true), (46.0, 34.0, false)]) {
          final face = RRect.fromLTRBAndCorners(x, y, x + 50, y + 56, topLeft: const Radius.circular(10), topRight: const Radius.circular(10), bottomLeft: const Radius.circular(26), bottomRight: const Radius.circular(26));
          c
            ..drawRRect(face.inflate(3), white)
            ..drawRRect(face, f)
            ..drawCircle(Offset(x + 15, y + 18), 5, white)
            ..drawCircle(Offset(x + 35, y + 18), 5, white)
            ..drawArc(Rect.fromLTWH(x + 12, y + (happy ? 20 : 36), 26, 20), happy ? 0.3 : math.pi + 0.3, math.pi - 0.6, false, Paint()
              ..color = const Color(0xFFFFFFFF)
              ..style = PaintingStyle.stroke
              ..strokeCap = StrokeCap.round
              ..strokeWidth = 5);
        }
    }
  }

  @override
  bool shouldRepaint(TrophyPainter old) => old.tier != tier || old.shape != shape;
}
