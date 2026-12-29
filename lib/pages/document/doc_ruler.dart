import 'dart:math' as math;

import 'package:flutter/material.dart';

/// Lage der Seiten auf dem Bildschirm, gemessen in der Ansicht des Editors.
typedef RulerGeometry = ({
  double left, // linke Seitenkante
  double width, // Seitenbreite
  double height, // Seitenhöhe
  List<double> tops, // Oberkanten der sichtbaren Seiten
  double cm, // ein Zentimeter in Bildschirmpunkten
  double marginLeft,
  double marginRight,
  double marginTop,
  double marginBottom, // Ränder in Zentimetern
});

/// Lineal in Zentimetern. Null liegt wie in Textprogrammen am linken bzw. oberen
/// Rand; die Ränder selbst sind grau.
class DocRulerPainter extends CustomPainter {
  DocRulerPainter({required this.axis, required this.geometry, required this.colors, super.repaint});

  static const size = 18.0;

  final Axis axis;
  final RulerGeometry? Function() geometry;
  final ColorScheme colors;

  @override
  void paint(Canvas canvas, Size s) {
    final g = geometry();
    final horizontal = axis == Axis.horizontal;
    canvas
      ..drawRect(Offset.zero & s, Paint()..color = colors.surfaceContainerHigh)
      ..clipRect(Offset.zero & s);
    if (g == null || g.cm < 4) return;
    void page(double start, double length, double before, double after) {
      final a = before * g.cm, b = after * g.cm;
      Rect band(double from, double to) => horizontal ? Rect.fromLTRB(from, 2, to, size - 2) : Rect.fromLTRB(2, from, size - 2, to);
      canvas
        ..drawRect(band(start, start + length), Paint()..color = colors.outlineVariant)
        ..drawRect(band(start + a, math.max(start + a, start + length - b)), Paint()..color = colors.surface);
      final zero = start + a;
      final line = Paint()
        ..color = colors.onSurfaceVariant
        ..strokeWidth = 1;
      // Bei kleiner Darstellung nur jede zweite Zahl.
      final every = g.cm < 18 ? 2 : 1;
      for (var half = -(a / g.cm * 2).floor(); zero + half * g.cm / 2 <= start + length + 0.1; half++) {
        final at = zero + half * g.cm / 2;
        if (half.isEven && half != 0 && (half ~/ 2) % every == 0) {
          final t = TextPainter(
            text: TextSpan(text: '${(half ~/ 2).abs()}', style: TextStyle(fontSize: 9, color: colors.onSurfaceVariant)),
            textDirection: TextDirection.ltr,
          )..layout();
          canvas.save();
          if (horizontal) {
            t.paint(canvas, Offset(at - t.width / 2, (size - t.height) / 2));
          } else {
            canvas.translate((size - t.height) / 2, at + t.width / 2);
            canvas.rotate(-math.pi / 2);
            t.paint(canvas, Offset.zero);
          }
          canvas.restore();
        } else {
          final from = size / 2 - 2, to = size / 2 + 2;
          canvas.drawLine(horizontal ? Offset(at, from) : Offset(from, at), horizontal ? Offset(at, to) : Offset(to, at), line);
        }
      }
    }

    if (horizontal) {
      page(g.left, g.width, g.marginLeft, g.marginRight);
    } else {
      for (final top in g.tops) {
        page(top, g.height, g.marginTop, g.marginBottom);
      }
    }
  }

  @override
  bool shouldRepaint(DocRulerPainter old) => true;
}
