import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:saber/data/sheet/sheet_chart.dart';
import 'package:saber/data/sheet/sheet_cond.dart';
import 'package:saber/data/sheet/sheet_format.dart';
import 'package:saber/data/sheet/sheet_formula.dart';
import 'package:saber/data/sheet/sheet_model.dart';
import 'package:saber/data/spell_check.dart';
import 'package:saber/pages/sheet/chart_painter.dart';

/// Maße des Gitters (Spalten- und Zeilenpositionen) für ein Blatt.
class GridGeom {
  GridGeom(Workbook wb, int si, this.cols, this.rows, this.zoom) {
    final sh = wb.sheets[si];
    colPos = List<double>.filled(cols + 1, 0);
    rowPos = List<double>.filled(rows + 1, 0);
    // Zeilen mit Umbruch- oder großen Zellen ohne feste Höhe: Höhe aus dem Inhalt.
    final auto = <int, double>{};
    sh.cells.forEach((k, cell) {
      final st = cell.style;
      if ((!st.wrap && st.px <= 14.01) || cell.raw.isEmpty) return;
      final r = Sheet.rowOf(k);
      final c = Sheet.colOf(k);
      if (r >= rows || c >= cols || sh.rowHeights.containsKey(r) || sh.mergeAt(c, r) != null) return;
      final v = wb.valueAt(si, c, r);
      final double h;
      if (st.wrap && v is String) {
        h = wrapPainter(v, textStyle(st, 1), (sh.colWidths[c] ?? defColW) - 8, 1).height + 10;
      } else {
        h = st.px * 1.35 + 8;
      }
      if (h > (auto[r] ?? defRowH)) auto[r] = h;
    });
    for (var i = 0; i < cols; i++) {
      colPos[i + 1] = colPos[i] + (sh.colWidths[i] ?? defColW) * zoom;
    }
    final hidden = wb.hiddenRowSet(si);
    for (var i = 0; i < rows; i++) {
      rowPos[i + 1] = rowPos[i] + (hidden.contains(i) ? 0.0 : (sh.rowHeights[i] ?? auto[i] ?? defRowH) * zoom);
    }
    fc = math.min(sh.freezeCols, cols);
    fr = math.min(sh.freezeRows, rows);
  }

  /// Fixierte Spalten/Zeilen (Fenster fixieren).
  late final int fc, fr;
  double get fw => colPos[fc];
  double get fh => rowPos[fr];

  static TextStyle textStyle(CellStyle st, double z, {Color? color}) => TextStyle(
    fontSize: st.px * z,
    color: color,
    fontFamily: st.font,
    fontWeight: st.bold ? FontWeight.w700 : FontWeight.w400,
    fontStyle: st.italic ? FontStyle.italic : FontStyle.normal,
    decoration: TextDecoration.combine([
      if (st.underline > 0) TextDecoration.underline,
      if (st.strike) TextDecoration.lineThrough,
    ]),
    decorationStyle: st.underline == 2 ? TextDecorationStyle.double : TextDecorationStyle.solid,
    decorationColor: color,
  );

  static TextPainter wrapPainter(String text, TextStyle style, double width, double z,
      [TextAlign align = TextAlign.left]) {
    return TextPainter(
      text: TextSpan(text: text, style: style),
      textDirection: TextDirection.ltr,
      textAlign: align,
    )..layout(minWidth: math.max(1, width * z), maxWidth: math.max(1, width * z));
  }

  static const defColW = 96.0;
  static const defRowH = 30.0;

  final int cols, rows;
  final double zoom;
  late final List<double> colPos;
  late final List<double> rowPos;

  double get headW => 32 * zoom;
  double get headH => 20 * zoom;
  double get totalW => colPos.last;
  double get totalH => rowPos.last;

  double colW(int c) => colPos[c + 1] - colPos[c];
  double rowH(int r) => rowPos[r + 1] - rowPos[r];

  static int _find(List<double> pos, int n, double v) {
    var lo = 0;
    var hi = n - 1;
    while (lo < hi) {
      final mid = (lo + hi + 1) >> 1;
      if (pos[mid] <= v) {
        lo = mid;
      } else {
        hi = mid - 1;
      }
    }
    return lo;
  }

  int colAt(double x) => _find(colPos, cols, x < 0 ? 0 : x);
  int rowAt(double y) => _find(rowPos, rows, y < 0 ? 0 : y);
}

typedef CellRange = ({int c1, int r1, int c2, int r2});

class GridPainter extends CustomPainter {
  GridPainter({
    required this.wb,
    required this.si,
    required this.g,
    required this.hc,
    required this.vc,
    required this.sel,
    required this.activeCol,
    required this.activeRow,
    required this.scheme,
    this.dragRange,
    this.selectedChart,
    this.spell = const {},
  }) : super(repaint: Listenable.merge([hc, vc]));

  final Workbook wb;
  final int si;
  final GridGeom g;
  final ScrollController hc, vc;
  final CellRange sel;
  final int activeCol, activeRow;
  final ColorScheme scheme;
  final CellRange? dragRange;
  final int? selectedChart;

  /// Rechtschreibfunde je Zellschlüssel (Rohtext, zu dem sie gehören, und Funde).
  final Map<int, ({String raw, List<SpellIssue> issues})> spell;

  @override
  bool shouldRepaint(covariant GridPainter old) => true;

  TextPainter _tp(String text, TextStyle style) => TextPainter(
    text: TextSpan(text: text, style: style),
    textDirection: TextDirection.ltr,
    maxLines: 1,
  )..layout();

  @override
  void paint(Canvas canvas, Size size) {
    final ox = hc.hasClients ? hc.offset : 0.0;
    final oy = vc.hasClients ? vc.offset : 0.0;
    final hw = g.headW, hh = g.headH;
    final fw = g.fw, fh = g.fh;
    final w = math.max(0.0, size.width - hw), h = math.max(0.0, size.height - hh);
    final fcw = math.min(fw, w), frh = math.min(fh, h);
    // Hauptbereich zuerst, die fixierten Streifen darüber.
    _layer(canvas, size, ox, oy, Rect.fromLTWH(hw + fcw, hh + frh, w - fcw, h - frh), main: true);
    if (g.fr > 0) _layer(canvas, size, ox, 0, Rect.fromLTWH(hw + fcw, hh, w - fcw, frh));
    if (g.fc > 0) _layer(canvas, size, 0, oy, Rect.fromLTWH(hw, hh + frh, fcw, h - frh));
    if (g.fc > 0 && g.fr > 0) _layer(canvas, size, 0, 0, Rect.fromLTWH(hw, hh, fcw, frh));
    if (g.fc > 0 || g.fr > 0) {
      final p = Paint()
        ..color = scheme.outline
        ..strokeWidth = 2;
      if (g.fr > 0) canvas.drawLine(Offset(hw, hh + frh), Offset(size.width, hh + frh), p);
      if (g.fc > 0) canvas.drawLine(Offset(hw + fcw, hh), Offset(hw + fcw, size.height), p);
    }
    _paintHeaders(canvas, size, ox, oy);
  }

  void _layer(Canvas canvas, Size size, double ox, double oy, Rect area, {bool main = false}) {
    if (area.width <= 0 || area.height <= 0) return;
    final z = g.zoom;
    final hw = g.headW;
    final hh = g.headH;
    final c0 = g.colAt(ox + (area.left - hw));
    final c1 = g.colAt(ox + (area.right - hw));
    final r0 = g.rowAt(oy + (area.top - hh));
    final r1 = g.rowAt(oy + (area.bottom - hh));
    final sh = wb.sheets[si];

    Rect cellRect(int c, int r) =>
        Rect.fromLTWH(hw + g.colPos[c] - ox, hh + g.rowPos[r] - oy, g.colW(c), g.rowH(r));

    canvas.save();
    canvas.clipRect(area);
    canvas.drawRect(area, Paint()..color = scheme.surface);

    Rect mergeRect(MergeRange m) => Rect.fromLTRB(
      hw + g.colPos[math.min(m.c1, g.cols)] - ox,
      hh + g.rowPos[math.min(m.r1, g.rows)] - oy,
      hw + g.colPos[math.min(m.c2 + 1, g.cols)] - ox,
      hh + g.rowPos[math.min(m.r2 + 1, g.rows)] - oy,
    );
    final hasCond = sh.condRules.isNotEmpty;
    final visMerges = [
      for (final m in sh.merges)
        if (m.overlaps(c0, r0, c1, r1)) m,
    ];

    // Hintergründe
    for (var r = r0; r <= r1; r++) {
      if (g.rowH(r) <= 0) continue;
      for (var c = c0; c <= c1; c++) {
        if (visMerges.isNotEmpty && sh.mergeAt(c, r) != null) continue;
        final cell = sh.at(c, r);
        final cf = hasCond ? wb.condAt(si, c, r) : null;
        final fill = cf?.fill ?? cell?.style.fill;
        if (fill != null) canvas.drawRect(cellRect(c, r), Paint()..color = Color(fill));
        final bar = cf?.bar;
        if (bar != null) {
          final rc = cellRect(c, r).deflate(2 * z);
          if (!rc.isEmpty) {
            canvas.drawRect(
              Rect.fromLTWH(rc.left, rc.top, rc.width * bar, rc.height),
              Paint()..color = Color(cf!.barColor!).withValues(alpha: 0.45),
            );
          }
        }
      }
    }

    // Gitternetz
    final line = Paint()
      ..color = scheme.outlineVariant
      ..strokeWidth = 1;
    for (var c = c0; c <= c1 + 1 && c <= g.cols; c++) {
      final x = hw + g.colPos[c] - ox;
      canvas.drawLine(Offset(x, hh), Offset(x, size.height), line);
    }
    for (var r = r0; r <= r1 + 1 && r <= g.rows; r++) {
      final y = hh + g.rowPos[r] - oy;
      canvas.drawLine(Offset(hw, y), Offset(size.width, y), line);
    }

    // Verbundene Zellen verdecken das Gitternetz in ihrem Inneren.
    for (final m in visMerges) {
      final rect = mergeRect(m);
      final f = (hasCond ? wb.condAt(si, m.c1, m.r1)?.fill : null) ?? sh.at(m.c1, m.r1)?.style.fill;
      canvas.drawRect(rect, Paint()..color = f != null ? Color(f) : scheme.surface);
    }

    // Inhalte
    for (var r = r0; r <= r1; r++) {
      if (g.rowH(r) <= 0) continue;
      for (var c = c0; c <= c1; c++) {
        if (visMerges.isNotEmpty && sh.mergeAt(c, r) != null) continue;
        var cell = sh.at(c, r);
        if (cell == null || cell.raw.isEmpty) {
          if (!wb.isSpill(si, c, r)) continue;
          cell ??= SheetCell('');
        }
        _paintCell(canvas, sh, cell, c, r, cellRect(c, r), z, size, cf: hasCond ? wb.condAt(si, c, r) : null);
      }
    }
    for (final m in visMerges) {
      final cell = sh.at(m.c1, m.r1);
      if (cell == null || cell.raw.isEmpty) continue;
      _paintCell(canvas, sh, cell, m.c1, m.r1, mergeRect(m), z, size, spill: false, cf: hasCond ? wb.condAt(si, m.c1, m.r1) : null);
    }
    // Geleerte Zellen stehen nicht mehr in der Tabelle, ihre Änderung schon.
    if (wb.tracking) {
      for (final k in sh.base.keys) {
        if (sh.cells.containsKey(k)) continue;
        final c = Sheet.colOf(k), r = Sheet.rowOf(k);
        if (c >= g.cols || r >= g.rows) continue;
        canvas.drawRect(
          cellRect(c, r).deflate(1),
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 2
            ..color = const Color(0xFF7B1FA2),
        );
      }
    }

    // Rahmen
    for (var r = r0; r <= r1; r++) {
      if (g.rowH(r) <= 0) continue;
      for (var c = c0; c <= c1; c++) {
        final cell = sh.at(c, r);
        if (cell == null || cell.style.border == 0) continue;
        if (visMerges.isNotEmpty && sh.mergeAt(c, r) != null) continue;
        _paintBorder(canvas, cellRect(c, r), cell.style, z);
      }
    }
    for (final m in visMerges) {
      final st = sh.at(m.c1, m.r1)?.style;
      if (st != null && st.border != 0) _paintBorder(canvas, mergeRect(m), st, z);
    }

    // Manuelle Seitenumbrüche (gestrichelt)
    final brk = Paint()
      ..color = scheme.tertiary
      ..strokeWidth = 1.5;
    for (final r in sh.rowBreaks) {
      if (r < r0 || r > r1 + 1 || r >= g.rows) continue;
      final y = hh + g.rowPos[r] - oy;
      for (var x = hw; x < size.width; x += 10) {
        canvas.drawLine(Offset(x, y), Offset(x + 5, y), brk);
      }
    }
    for (final c in sh.colBreaks) {
      if (c < c0 || c > c1 + 1 || c >= g.cols) continue;
      final x = hw + g.colPos[c] - ox;
      for (var y = hh; y < size.height; y += 10) {
        canvas.drawLine(Offset(x, y), Offset(x, y + 5), brk);
      }
    }

    // Diagramme
    for (var i = 0; main && i < sh.charts.length; i++) {
      final ch = sh.charts[i];
      final rect = Rect.fromLTWH(hw + ch.x * z - ox, hh + ch.y * z - oy, ch.w * z, ch.h * z);
      if (!rect.overlaps(area)) continue;
      final data = (wb.condCache[ch] ??= buildChartData(wb, si, ch)) as ChartData;
      canvas.save();
      canvas.clipRect(rect);
      canvas.translate(rect.left, rect.top);
      paintChart(
        canvas,
        rect.size,
        ch,
        data,
        bg: scheme.surface,
        fg: scheme.onSurface,
        gridColor: scheme.outlineVariant,
        s: z,
      );
      canvas.restore();
      final sel = selectedChart == i;
      canvas.drawRect(
        rect,
        Paint()
          ..color = sel ? scheme.primary : scheme.outline
          ..style = PaintingStyle.stroke
          ..strokeWidth = sel ? 2.5 : 1,
      );
      if (sel) {
        canvas.drawRect(
          Rect.fromCenter(center: rect.bottomRight, width: 18, height: 18),
          Paint()..color = scheme.primary,
        );
      }
    }

    // Filter-Pfeile in der Überschriftenzeile
    final flt = sh.filter;
    if (flt != null && flt.r1 >= r0 && flt.r1 <= r1 && g.rowH(flt.r1) > 0) {
      for (var c = math.max(c0, flt.c1); c <= math.min(c1, flt.c2); c++) {
        final rc = cellRect(c, flt.r1);
        final on = (flt.hide[c]?.isNotEmpty ?? false);
        final bw = math.min(22.0 * z, rc.width * 0.5);
        final box = Rect.fromLTWH(rc.right - bw - 2, rc.top + 2, bw, math.max(0.0, rc.height - 4));
        canvas.drawRRect(
          RRect.fromRectAndRadius(box, const Radius.circular(3)),
          Paint()..color = on ? scheme.primary : scheme.surfaceContainerHighest,
        );
        final cx = box.center.dx, cy = box.center.dy, t = 4.0 * z;
        canvas.drawPath(
          Path()
            ..moveTo(cx - t, cy - t * 0.5)
            ..lineTo(cx + t, cy - t * 0.5)
            ..lineTo(cx, cy + t * 0.6)
            ..close(),
          Paint()..color = on ? scheme.onPrimary : scheme.onSurfaceVariant,
        );
      }
    }

    // Dropdown-Pfeil der aktiven Zelle mit Auswahlliste
    if (activeCol < g.cols && activeRow < g.rows && sel.c1 == sel.c2 && sel.r1 == sel.r2) {
      final dv = wb.validationAt(si, activeCol, activeRow);
      if (dv != null && dv.isList && g.rowH(activeRow) > 0) {
        final rc = cellRect(activeCol, activeRow);
        final bw = math.min(22.0 * z, rc.width * 0.5);
        final box = Rect.fromLTWH(rc.right - bw - 2, rc.top + 2, bw, math.max(0.0, rc.height - 4));
        canvas.drawRRect(RRect.fromRectAndRadius(box, const Radius.circular(3)), Paint()..color = scheme.secondaryContainer);
        final cx = box.center.dx, cy = box.center.dy, t = 4.0 * z;
        canvas.drawPath(
          Path()
            ..moveTo(cx - t, cy - t * 0.5)
            ..lineTo(cx + t, cy - t * 0.5)
            ..lineTo(cx, cy + t * 0.6)
            ..close(),
          Paint()..color = scheme.onSecondaryContainer,
        );
      }
    }

    // Auswahl
    final selRect = Rect.fromLTRB(
      hw + g.colPos[sel.c1] - ox,
      hh + g.rowPos[sel.r1] - oy,
      hw + g.colPos[math.min(sel.c2 + 1, g.cols)] - ox,
      hh + g.rowPos[math.min(sel.r2 + 1, g.rows)] - oy,
    );
    canvas.drawRect(selRect, Paint()..color = scheme.primary.withValues(alpha: 0.12));
    canvas.drawRect(
      selRect,
      Paint()
        ..color = scheme.primary
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.5,
    );
    if (activeCol < g.cols && activeRow < g.rows) {
      canvas.drawRect(
        cellRect(activeCol, activeRow).deflate(0.5),
        Paint()
          ..color = scheme.primary
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.5,
      );
    }
    final d = dragRange;
    if (d != null) {
      final r = Rect.fromLTRB(
        hw + g.colPos[d.c1] - ox,
        hh + g.rowPos[d.r1] - oy,
        hw + g.colPos[math.min(d.c2 + 1, g.cols)] - ox,
        hh + g.rowPos[math.min(d.r2 + 1, g.rows)] - oy,
      );
      canvas.drawRect(r, Paint()..color = scheme.tertiary.withValues(alpha: 0.15));
      canvas.drawRect(
        r,
        Paint()
          ..color = scheme.tertiary
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2,
      );
    }
    canvas.restore();

  }

  void _paintCell(
    Canvas canvas,
    Sheet sh,
    SheetCell cell,
    int c,
    int r,
    Rect rect,
    double z,
    Size size, {
    bool spill = true,
    CondFmt? cf,
  }) {
    final st = cf == null ? cell.style : cf.applyTo(cell.style);
    final v = wb.valueAt(si, c, r);
    var text = formatValue(v, st.numFmt);
    final isNum = v is double;
    var align = st.align;
    if (align == 0) align = isNum ? 3 : (v is bool || v is SheetError ? 2 : 1);
    final fill = st.fill;
    final Color color;
    if (st.color != null) {
      color = Color(st.color!);
    } else if (fill != null) {
      color = Color(fill).computeLuminance() > 0.5 ? Colors.black : Colors.white;
    } else if (v is SheetError) {
      color = scheme.error;
    } else {
      color = scheme.onSurface;
    }
    var style = GridGeom.textStyle(st, z, color: color);
    // Zellen mit Hyperlink: blau und unterstrichen (außer die Zelle hat eigene Schrift- oder Füllfarbe).
    if (sh.links.containsKey(Sheet.key(c, r))) {
      final lc = st.color == null && fill == null ? scheme.primary : color;
      style = style.copyWith(color: lc, decoration: TextDecoration.underline, decorationColor: lc);
    }
    // Aufgezeichnete Änderung: farbiger Rahmen um die Zelle.
    if (wb.tracking && sh.changedAt(c, r)) {
      canvas.drawRect(
        rect.deflate(1),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2
          ..color = const Color(0xFF7B1FA2),
      );
    }
    // Kommentar: kleines Dreieck in der rechten oberen Ecke.
    if (sh.notes.containsKey(Sheet.key(c, r))) {
      final a = 7 * z;
      canvas.drawPath(
        Path()
          ..moveTo(rect.right - a, rect.top)
          ..lineTo(rect.right, rect.top)
          ..lineTo(rect.right, rect.top + a)
          ..close(),
        Paint()..color = const Color(0xFFD32F2F),
      );
    }
    final pad = 4 * z;
    if (st.wrap && v is String) {
      final wtp = GridGeom.wrapPainter(
        text,
        style,
        (rect.width - 2 * pad) / z,
        z,
        align == 2 ? TextAlign.center : (align == 3 ? TextAlign.right : TextAlign.left),
      );
      canvas.save();
      canvas.clipRect(rect);
      final top = wtp.height + 2 * pad <= rect.height
          ? rect.top + (rect.height - wtp.height) / 2
          : rect.top + pad;
      wtp.paint(canvas, Offset(rect.left + pad, top));
      _squiggles(canvas, wtp, Offset(rect.left + pad, top), cell, c, r, z);
      canvas.restore();
      return;
    }
    var tp = _tp(text, style);
    var clipW = rect.width;
    if (tp.width > rect.width - 2 * pad) {
      if (isNum) {
        text = '###';
        tp = _tp(text, style);
      } else if (align == 1 && v is String && spill) {
        var w = rect.width;
        var cc = c + 1;
        while (cc < g.cols && w < size.width && (sh.at(cc, r)?.raw.isEmpty ?? true)) {
          w += g.colW(cc);
          cc++;
        }
        clipW = w;
      }
    }
    canvas.save();
    canvas.clipRect(Rect.fromLTWH(rect.left, rect.top, clipW, rect.height));
    double dx;
    if (align == 1 || tp.width > clipW - 2 * pad) {
      dx = rect.left + pad;
    } else if (align == 2) {
      dx = rect.left + (rect.width - tp.width) / 2;
    } else {
      dx = rect.right - pad - tp.width;
    }
    final dy = rect.top + (rect.height - tp.height) / 2;
    tp.paint(canvas, Offset(dx, dy));
    if (text == cell.raw) _squiggles(canvas, tp, Offset(dx, dy), cell, c, r, z);
    canvas.restore();
  }

  /// Rote Wellenlinie unter falsch geschriebenen Wörtern (nur Textzellen ohne Formel).
  void _squiggles(Canvas canvas, TextPainter tp, Offset at, SheetCell cell, int c, int r, double z) {
    final hit = spell[Sheet.key(c, r)];
    if (hit == null || hit.raw != cell.raw) return;
    final paint = Paint()
      ..color = const Color(0xFFD32F2F)
      ..style = PaintingStyle.stroke
      ..strokeWidth = math.max(1.0, 1.2 * z);
    final amp = math.max(1.2, 1.6 * z);
    final step = math.max(2.4, 3.2 * z);
    for (final i in hit.issues) {
      final end = math.min(i.start + i.length, cell.raw.length);
      if (i.start >= end) continue;
      for (final b in tp.getBoxesForSelection(TextSelection(baseOffset: i.start, extentOffset: end))) {
        final y = at.dy + b.bottom - amp;
        final path = Path()..moveTo(at.dx + b.left, y);
        var x = at.dx + b.left;
        var up = true;
        while (x < at.dx + b.right) {
          x = math.min(x + step / 2, at.dx + b.right);
          path.lineTo(x, up ? y - amp / 2 : y + amp / 2);
          up = !up;
        }
        canvas.drawPath(path, paint);
      }
    }
  }

  void _paintBorder(Canvas canvas, Rect r, CellStyle st, double z) {
    final color = st.borderColor != null ? Color(st.borderColor!) : scheme.onSurface;
    void side(int shift, Offset a, Offset b) {
      final w = st.side(shift);
      if (w == 0) return;
      canvas.drawLine(
        a,
        b,
        Paint()
          ..color = color
          ..strokeWidth = math.max(1.0, const [0.0, 1.0, 2.0, 3.0][w] * z)
          ..strokeCap = StrokeCap.square,
      );
    }

    side(CellStyle.top, r.topLeft, r.topRight);
    side(CellStyle.right, r.topRight, r.bottomRight);
    side(CellStyle.bottom, r.bottomLeft, r.bottomRight);
    side(CellStyle.left, r.topLeft, r.bottomLeft);
  }

  void _paintHeaders(Canvas canvas, Size size, double ox, double oy) {
    final hw = g.headW;
    final hh = g.headH;
    final z = g.zoom;
    final bg = scheme.surfaceContainerHighest;
    final selBg = scheme.primaryContainer;
    final border = Paint()
      ..color = scheme.outline
      ..strokeWidth = 1;
    final label = TextStyle(fontSize: 11 * z, color: scheme.onSurfaceVariant, fontWeight: FontWeight.w500);
    final labelSel = TextStyle(fontSize: 11 * z, color: scheme.onPrimaryContainer, fontWeight: FontWeight.w700);
    final w = math.max(0.0, size.width - hw), h = math.max(0.0, size.height - hh);
    final fcw = math.min(g.fw, w), frh = math.min(g.fh, h);

    void cols(double o, Rect clip, int from, int to) {
      canvas.save();
      canvas.clipRect(clip);
      for (var c = from; c <= to; c++) {
        final rect = Rect.fromLTWH(hw + g.colPos[c] - o, 0, g.colW(c), hh);
        final on = c >= sel.c1 && c <= sel.c2;
        canvas.drawRect(rect, Paint()..color = on ? selBg : bg);
        canvas.drawLine(rect.bottomLeft, rect.bottomRight, border);
        canvas.drawLine(rect.topRight, rect.bottomRight, border);
        final tp = _tp(colNameOf(c), on ? labelSel : label);
        tp.paint(canvas, Offset(rect.center.dx - tp.width / 2, rect.center.dy - tp.height / 2));
      }
      canvas.restore();
    }

    void rows(double o, Rect clip, int from, int to) {
      canvas.save();
      canvas.clipRect(clip);
      final hidden = wb.hiddenRowSet(si);
      for (var r = from; r <= to; r++) {
        if (g.rowH(r) <= 0) continue;
        final rect = Rect.fromLTWH(0, hh + g.rowPos[r] - o, hw, g.rowH(r));
        final on = r >= sel.r1 && r <= sel.r2;
        canvas.drawRect(rect, Paint()..color = on ? selBg : bg);
        canvas.drawLine(rect.bottomLeft, rect.bottomRight, border);
        canvas.drawLine(rect.topRight, rect.bottomRight, border);
        final tp = _tp('${r + 1}', on ? labelSel : label);
        tp.paint(canvas, Offset(rect.center.dx - tp.width / 2, rect.center.dy - tp.height / 2));
      }
      // Markierung ausgeblendeter Zeilen: kleine Doppellinie an der Kante.
      final mark = Paint()
        ..color = scheme.primary
        ..strokeWidth = 2;
      for (final r in hidden) {
        if (r < from || r > to + 1) continue;
        final y = hh + g.rowPos[r] - o;
        canvas.drawLine(Offset(0, y), Offset(hw, y), mark);
      }
      canvas.restore();
    }

    cols(ox, Rect.fromLTWH(hw + fcw, 0, w - fcw, hh), g.colAt(ox + fcw), g.colAt(ox + w));
    if (g.fc > 0) cols(0, Rect.fromLTWH(hw, 0, fcw, hh), 0, g.fc - 1);
    rows(oy, Rect.fromLTWH(0, hh + frh, hw, h - frh), g.rowAt(oy + frh), g.rowAt(oy + h));
    if (g.fr > 0) rows(0, Rect.fromLTWH(0, hh, hw, frh), 0, g.fr - 1);

    final corner = Rect.fromLTWH(0, 0, hw, hh);
    canvas.drawRect(corner, Paint()..color = bg);
    canvas.drawLine(corner.bottomLeft, corner.bottomRight, border);
    canvas.drawLine(corner.topRight, corner.bottomRight, border);
  }
}
