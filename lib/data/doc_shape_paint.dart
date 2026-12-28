import 'dart:math' as math;

import 'package:flutter/painting.dart';
import 'package:saber/data/doc_export.dart' show DocDefaults;
import 'package:saber/data/doc_shape.dart';
import 'package:saber/data/documents.dart';

/// Innenabstand des Textes in Punkt.
const shapeInsetX = 7.2, shapeInsetY = 3.6;

/// Zeichnet [s] in das Rechteck [r] (Seitenkoordinaten in Punkt).
void paintDocShape(Canvas canvas, Rect r, DocShape s) {
  final stroke = s.line == null
      ? null
      : (Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = s.lineWidth
          ..color = Color(s.line!));
  if (s.isLine) {
    if (stroke == null) return;
    final flat = r.height <= 4;
    final a = flat ? r.centerLeft : (s.flip ? r.bottomLeft : r.topLeft);
    final b = flat ? r.centerRight : (s.flip ? r.topRight : r.bottomRight);
    canvas.drawLine(a, b, stroke);
    if (s.kind == 'lineArrow') {
      final dir = (b - a).direction;
      final len = 6 + s.lineWidth * 2;
      final path = Path()
        ..moveTo(b.dx, b.dy)
        ..lineTo(b.dx - len * math.cos(dir - 0.45), b.dy - len * math.sin(dir - 0.45))
        ..lineTo(b.dx - len * math.cos(dir + 0.45), b.dy - len * math.sin(dir + 0.45))
        ..close();
      canvas.drawPath(path, Paint()..color = Color(s.line!));
    }
    return;
  }
  final path = Path();
  final points = DocShape.outline(s.kind);
  if (points != null) {
    path.addPolygon([for (final (x, y) in points) Offset(r.left + x * r.width, r.top + y * r.height)], true);
  } else if (s.kind == 'ellipse') {
    path.addOval(r);
  } else if (s.kind == 'round') {
    path.addRRect(RRect.fromRectAndRadius(r, Radius.circular(r.shortestSide / 6)));
  } else {
    path.addRect(r);
  }
  if (s.fill != null) canvas.drawPath(path, Paint()..color = Color(s.fill!));
  if (stroke != null) canvas.drawPath(path, stroke);
  if (s.text.isEmpty || r.width <= 2 * shapeInsetX) return;
  final painter = TextPainter(
    text: TextSpan(
      text: s.text,
      style: TextStyle(
        color: Color(s.color),
        fontSize: s.size,
        height: 1.2,
        fontFamily: DocDefaults.defaultFont,
        fontWeight: s.bold ? FontWeight.bold : FontWeight.normal,
        fontStyle: s.italic ? FontStyle.italic : FontStyle.normal,
      ),
    ),
    textAlign: switch (s.align) {
      'center' => TextAlign.center,
      'right' => TextAlign.right,
      _ => TextAlign.left,
    },
    textDirection: TextDirection.ltr,
  )..layout(minWidth: r.width - 2 * shapeInsetX, maxWidth: r.width - 2 * shapeInsetX);
  final dy = s.kind == 'textbox' ? shapeInsetY : math.max(shapeInsetY, (r.height - painter.height) / 2);
  canvas.save();
  canvas.clipRect(r);
  painter.paint(canvas, Offset(r.left + shapeInsetX, r.top + dy));
  canvas.restore();
  painter.dispose();
}
