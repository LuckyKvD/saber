import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:saber/data/sheet/sheet_chart.dart';
import 'package:saber/data/sheet/sheet_format.dart';

const chartPalette = <int>[
  0xFF4472C4,
  0xFFED7D31,
  0xFFA5A5A5,
  0xFFFFC000,
  0xFF5B9BD5,
  0xFF70AD47,
  0xFF264478,
  0xFF9E480E,
];

Color chartColor(int i) => Color(chartPalette[i % chartPalette.length]);

TextPainter _text(String t, double size, Color color, {bool bold = false, double? maxWidth, TextAlign align = TextAlign.left}) {
  final tp = TextPainter(
    text: TextSpan(
      text: t,
      style: TextStyle(fontSize: size, color: color, fontWeight: bold ? FontWeight.w700 : FontWeight.w400),
    ),
    textDirection: TextDirection.ltr,
    textAlign: align,
    maxLines: 1,
    ellipsis: '…',
  );
  tp.layout(maxWidth: maxWidth ?? double.infinity);
  return tp;
}

double _niceStep(double range, int target) {
  if (range <= 0) return 1;
  final raw = range / target;
  final mag = math.pow(10, (math.log(raw) / math.ln10).floor()).toDouble();
  final f = raw / mag;
  final n = f < 1.5 ? 1.0 : (f < 3 ? 2.0 : (f < 7 ? 5.0 : 10.0));
  return n * mag;
}

/// Zeichnet ein Diagramm in [size]. [s] skaliert alle Maße (Zoom bzw. Druck).
void paintChart(
  Canvas canvas,
  Size size,
  SheetChart ch,
  ChartData d, {
  required Color bg,
  required Color fg,
  required Color gridColor,
  double s = 1,
}) {
  canvas.drawRect(Offset.zero & size, Paint()..color = bg);
  final pad = 10 * s;
  var top = pad;
  if (ch.title.isNotEmpty) {
    final t = _text(ch.title, 14 * s, fg, bold: true, maxWidth: size.width - 2 * pad, align: TextAlign.center);
    t.paint(canvas, Offset((size.width - t.width) / 2, top));
    top += t.height + 6 * s;
  }
  if (d.isEmpty) {
    final t = _text('Keine Daten im Bereich', 12 * s, fg.withValues(alpha: 0.6), maxWidth: size.width - 2 * pad);
    t.paint(canvas, Offset((size.width - t.width) / 2, (size.height - t.height) / 2));
    return;
  }

  // Legende unten (Kreis: Rubriken, sonst Reihen)
  final pie = ch.type == 'pie';
  final legendNames = pie ? d.cats : d.names;
  var bottom = size.height - pad;
  if (ch.legend && (pie || d.series.length > 1)) {
    final fs = 11 * s;
    var x = pad;
    var y = 0.0;
    final rowH = fs + 6 * s;
    final items = <(double, double, int, TextPainter)>[];
    var rows = 1;
    for (var i = 0; i < legendNames.length && i < 40; i++) {
      final tp = _text(legendNames[i], fs, fg, maxWidth: size.width / 2);
      final w = 14 * s + tp.width + 12 * s;
      if (x + w > size.width - pad && x > pad) {
        x = pad;
        y += rowH;
        rows++;
      }
      items.add((x, y, i, tp));
      x += w;
    }
    final base = size.height - pad - rows * rowH;
    for (final (ix, iy, i, tp) in items) {
      canvas.drawRect(Rect.fromLTWH(ix, base + iy + 3 * s, 10 * s, 10 * s), Paint()..color = chartColor(i));
      tp.paint(canvas, Offset(ix + 14 * s, base + iy + 1 * s));
    }
    bottom = base - 4 * s;
  }
  final plot = Rect.fromLTRB(pad, top, size.width - pad, math.max(top + 20 * s, bottom));

  if (pie) {
    _pie(canvas, plot, d, fg, bg, s, hole: ch.hole);
    return;
  }

  // Wertebereich
  var lo = 0.0;
  var hi = 0.0;
  final waterfall = ch.type == 'waterfall';
  if (waterfall) {
    var sum = 0.0;
    for (final v in d.series.first) {
      sum += v ?? 0;
      if (sum < lo) lo = sum;
      if (sum > hi) hi = sum;
    }
  } else {
    for (final se in d.series) {
      for (final v in se) {
        if (v == null) continue;
        if (v < lo) lo = v;
        if (v > hi) hi = v;
      }
    }
  }
  if (hi == lo) hi = lo + 1;
  final step = _niceStep(hi - lo, 5);
  lo = (lo / step).floor() * step;
  hi = (hi / step).ceil() * step;
  final ticks = <double>[];
  for (var v = lo; v <= hi + step / 2; v += step) {
    ticks.add(double.parse(v.toStringAsFixed(10)));
  }
  final fsAxis = 10 * s;
  var axisW = 0.0;
  for (final t in ticks) {
    axisW = math.max(axisW, _text(formatGeneral(t), fsAxis, fg).width);
  }
  if (ch.type == 'radar') {
    _radar(canvas, plot, d, ticks, fg, gridColor, s);
    return;
  }
  final horizontal = ch.type == 'bar';
  final catH = horizontal ? 0.0 : 16 * s;
  final area = horizontal
      ? Rect.fromLTRB(plot.left + 70 * s, plot.top, plot.right, plot.bottom - 16 * s)
      : Rect.fromLTRB(plot.left + axisW + 8 * s, plot.top, plot.right, plot.bottom - catH);
  if (area.width < 20 || area.height < 20) return;

  double pos(double v) => horizontal
      ? area.left + (v - lo) / (hi - lo) * area.width
      : area.bottom - (v - lo) / (hi - lo) * area.height;

  final grid = Paint()
    ..color = gridColor
    ..strokeWidth = math.max(1, s);
  for (final t in ticks) {
    final p = pos(t);
    final label = _text(formatGeneral(t), fsAxis, fg);
    if (horizontal) {
      canvas.drawLine(Offset(p, area.top), Offset(p, area.bottom), grid);
      label.paint(canvas, Offset(p - label.width / 2, area.bottom + 3 * s));
    } else {
      canvas.drawLine(Offset(area.left, p), Offset(area.right, p), grid);
      label.paint(canvas, Offset(area.left - label.width - 4 * s, p - label.height / 2));
    }
  }

  if (ch.type == 'scatter') {
    _scatter(canvas, area, d, pos, fg, grid, s);
    return;
  }

  // Der Wasserfall bekommt hinten einen Balken für die Summe.
  final cats = waterfall ? [...d.cats, 'Summe'] : d.cats;
  final n = cats.length;
  final slot = (horizontal ? area.height : area.width) / n;
  // Rubrikenbeschriftung, bei Enge jede n-te
  var maxLab = 1.0;
  for (final c in cats.take(60)) {
    maxLab = math.max(maxLab, _text(c, fsAxis, fg).width);
  }
  final every = horizontal ? math.max(1, (fsAxis * 1.4 / slot).ceil()) : math.max(1, ((maxLab + 4 * s) / slot).ceil());
  for (var i = 0; i < n; i += every) {
    if (horizontal) {
      final t = _text(cats[i], fsAxis, fg, maxWidth: 66 * s, align: TextAlign.right);
      t.paint(canvas, Offset(area.left - t.width - 4 * s, area.top + slot * (n - 1 - i + 0.5) - t.height / 2));
    } else {
      final t = _text(cats[i], fsAxis, fg, maxWidth: slot * every - 2 * s, align: TextAlign.center);
      t.paint(canvas, Offset(area.left + slot * (i + 0.5) - t.width / 2, area.bottom + 3 * s));
    }
  }
  final axis = Paint()
    ..color = fg.withValues(alpha: 0.7)
    ..strokeWidth = math.max(1, s);
  final zero = pos(0);
  if (horizontal) {
    canvas.drawLine(Offset(zero, area.top), Offset(zero, area.bottom), axis);
  } else {
    canvas.drawLine(Offset(area.left, zero), Offset(area.right, zero), axis);
  }

  if (waterfall) {
    var sum = 0.0;
    for (var i = 0; i < n; i++) {
      final total = i == n - 1;
      final v = total ? sum : d.series.first[i] ?? 0;
      final from = total ? 0.0 : sum, to = from + v;
      if (!total) sum = to;
      final x = area.left + slot * i + slot * 0.15;
      canvas.drawRect(
        Rect.fromLTRB(x, math.min(pos(from), pos(to)), x + slot * 0.7, math.max(pos(from), pos(to))),
        Paint()..color = total ? chartColor(0) : (v >= 0 ? const Color(0xFF70AD47) : const Color(0xFFC00000)),
      );
    }
    return;
  }

  final ns = d.series.length;
  if (ch.type == 'line') {
    for (var k = 0; k < ns; k++) {
      final paint = Paint()
        ..color = chartColor(k)
        ..strokeWidth = 2.2 * s
        ..style = PaintingStyle.stroke
        ..strokeJoin = StrokeJoin.round;
      final path = Path();
      var open = false;
      final dots = <Offset>[];
      for (var i = 0; i < n; i++) {
        final v = d.series[k][i];
        if (v == null) {
          open = false;
          continue;
        }
        final o = Offset(area.left + slot * (i + 0.5), pos(v));
        dots.add(o);
        if (open) {
          path.lineTo(o.dx, o.dy);
        } else {
          path.moveTo(o.dx, o.dy);
          open = true;
        }
      }
      canvas.drawPath(path, paint);
      for (final o in dots) {
        canvas.drawCircle(o, 3.2 * s, Paint()..color = chartColor(k));
      }
    }
    return;
  }
  // Säulen / Balken
  final gap = slot * 0.2;
  final bw = (slot - gap) / ns;
  for (var k = 0; k < ns; k++) {
    final paint = Paint()..color = chartColor(k);
    for (var i = 0; i < n; i++) {
      final v = d.series[k][i];
      if (v == null) continue;
      final p = pos(v);
      if (horizontal) {
        final y = area.top + slot * (n - 1 - i) + gap / 2 + bw * (ns - 1 - k);
        canvas.drawRect(Rect.fromLTRB(math.min(p, zero), y, math.max(p, zero), y + bw), paint);
      } else {
        final x = area.left + slot * i + gap / 2 + bw * k;
        canvas.drawRect(Rect.fromLTRB(x, math.min(p, zero), x + bw, math.max(p, zero)), paint);
      }
    }
  }
}

/// Punkte mit eigener Zahlenachse unten; ohne Zahlen in der ersten Spalte zählt die Nummer der Zeile.
void _scatter(Canvas canvas, Rect area, ChartData d, double Function(double) pos, Color fg, Paint grid, double s) {
  final n = d.cats.length;
  final numbers = d.xs.length == n && d.xs.any((v) => v != null);
  double? xAt(int i) => numbers ? d.xs[i] : i + 1.0;
  final all = [for (var i = 0; i < n; i++) ?xAt(i)];
  var lo = all.reduce(math.min), hi = all.reduce(math.max);
  if (hi == lo) hi = lo + 1;
  final step = _niceStep(hi - lo, 6);
  lo = (lo / step).floor() * step;
  hi = (hi / step).ceil() * step;
  double px(double v) => area.left + (v - lo) / (hi - lo) * area.width;
  for (var v = lo; v <= hi + step / 2; v += step) {
    canvas.drawLine(Offset(px(v), area.top), Offset(px(v), area.bottom), grid);
    final t = _text(formatGeneral(double.parse(v.toStringAsFixed(10))), 10 * s, fg);
    t.paint(canvas, Offset(px(v) - t.width / 2, area.bottom + 3 * s));
  }
  for (var k = 0; k < d.series.length; k++) {
    final paint = Paint()..color = chartColor(k);
    for (var i = 0; i < n; i++) {
      final x = xAt(i), y = d.series[k][i];
      if (x != null && y != null) canvas.drawCircle(Offset(px(x), pos(y)), 4 * s, paint);
    }
  }
}

/// Netzdiagramm: je Rubrik eine Speiche, je Reihe ein Vieleck.
void _radar(Canvas canvas, Rect plot, ChartData d, List<double> ticks, Color fg, Color gridColor, double s) {
  final n = d.cats.length;
  if (n < 3) {
    final t = _text('Ein Netz braucht mindestens drei Rubriken', 12 * s, fg.withValues(alpha: 0.6), maxWidth: plot.width);
    t.paint(canvas, plot.center - Offset(t.width / 2, t.height / 2));
    return;
  }
  final c = plot.center;
  final r = math.max(10.0, math.min(plot.width / 2 - 50 * s, plot.height / 2 - 14 * s));
  final lo = ticks.first, hi = ticks.last;
  Offset at(int i, double share) {
    final a = -math.pi / 2 + 2 * math.pi * i / n;
    return c + Offset(math.cos(a), math.sin(a)) * (r * share);
  }

  final grid = Paint()
    ..color = gridColor
    ..style = PaintingStyle.stroke
    ..strokeWidth = math.max(1, s);
  for (final tick in ticks.skip(1)) {
    canvas.drawPath(Path()..addPolygon([for (var i = 0; i < n; i++) at(i, (tick - lo) / (hi - lo))], true), grid);
    final label = _text(formatGeneral(tick), 9 * s, fg.withValues(alpha: 0.7));
    label.paint(canvas, at(0, (tick - lo) / (hi - lo)) + Offset(3 * s, -label.height / 2));
  }
  final every = math.max(1, (n / 24).ceil());
  for (var i = 0; i < n; i++) {
    canvas.drawLine(c, at(i, 1), grid);
    if (i % every != 0) continue;
    final t = _text(d.cats[i], 10 * s, fg, maxWidth: 60 * s);
    final o = at(i, 1 + 9 * s / r);
    final dx = (o.dx - c.dx).abs() < 2 ? -t.width / 2 : (o.dx > c.dx ? 0.0 : -t.width);
    t.paint(canvas, o + Offset(dx, -t.height / 2));
  }
  for (var k = 0; k < d.series.length; k++) {
    final points = [for (var i = 0; i < n; i++) at(i, ((d.series[k][i] ?? lo) - lo) / (hi - lo))];
    final path = Path()..addPolygon(points, true);
    canvas.drawPath(path, Paint()..color = chartColor(k).withValues(alpha: 0.18));
    canvas.drawPath(
      path,
      Paint()
        ..color = chartColor(k)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2 * s,
    );
  }
}

void _pie(
  Canvas canvas,
  Rect plot,
  ChartData d,
  Color fg,
  Color bg,
  double s, {
  bool hole = false,
}) {
  final vals = <double>[for (final v in d.series.first) (v ?? 0) > 0 ? v! : 0];
  final sum = vals.fold<double>(0, (a, b) => a + b);
  if (sum <= 0) {
    final t = _text('Keine positiven Werte', 12 * s, fg.withValues(alpha: 0.6));
    t.paint(canvas, plot.center - Offset(t.width / 2, t.height / 2));
    return;
  }
  final r = math.min(plot.width, plot.height) / 2 * 0.92;
  final c = plot.center;
  final rect = Rect.fromCircle(center: c, radius: r);
  var start = -math.pi / 2;
  for (var i = 0; i < vals.length; i++) {
    if (vals[i] <= 0) continue;
    final sweep = vals[i] / sum * 2 * math.pi;
    canvas.drawArc(rect, start, sweep, true, Paint()..color = chartColor(i));
    canvas.drawArc(
      rect,
      start,
      sweep,
      true,
      Paint()
        ..color = bg
        ..style = PaintingStyle.stroke
        ..strokeWidth = math.max(1, s),
    );
    final pct = vals[i] / sum * 100;
    if (pct >= 4) {
      final mid = start + sweep / 2;
      final o =
          c + Offset(math.cos(mid), math.sin(mid)) * (r * (hole ? 0.76 : 0.62));
      final col = chartColor(i).computeLuminance() > 0.5 ? Colors.black : Colors.white;
      final t = _text('${formatGeneral(double.parse(pct.toStringAsFixed(pct >= 10 ? 0 : 1)))} %', 11 * s, col, bold: true);
      t.paint(canvas, o - Offset(t.width / 2, t.height / 2));
    }
    start += sweep;
  }
  if (hole) canvas.drawCircle(c, r * 0.52, Paint()..color = bg);
}
