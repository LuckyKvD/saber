import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/services.dart' show rootBundle;
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:saber/data/sheet/sheet_chart.dart';
import 'package:saber/data/sheet/sheet_format.dart';
import 'package:saber/data/sheet/sheet_formula.dart';
import 'package:saber/data/sheet/sheet_model.dart';
import 'package:saber/pages/sheet/chart_painter.dart';
import 'package:saber/pages/sheet/sheet_grid.dart';

enum PrintScope { selection, sheet, all }

enum PrintFit { none, page, width }

/// Einstellungen für Druck und PDF-Export einer Tabelle.
class SheetPrintOptions {
  SheetPrintOptions({
    this.scope = PrintScope.sheet,
    this.landscape = false,
    this.fit = PrintFit.none,
    this.percent = 100,
    this.gridlines = false,
    this.headings = false,
    this.header = '',
    this.footer = 'Seite {Seite} von {Seiten}',
    this.margin = 36,
  });

  PrintScope scope;
  bool landscape;
  PrintFit fit;

  /// Maßstab in Prozent, wenn [fit] = none.
  int percent;
  bool gridlines;

  /// Zeilen- und Spaltenüberschriften (A, B, … / 1, 2, …) mitdrucken.
  bool headings;

  /// Kopf- und Fußzeile: „links|mitte|rechts“ oder nur ein Text (mittig).
  /// Platzhalter: {Seite} {Seiten} {Blatt} {Datum} {Zeit}
  String header, footer;
  double margin;
}

/// Erzeugt das PDF einer Tabelle (A4).
abstract class SheetPdf {
  static const _pt = 0.75; // Bildschirmpixel -> Punkt

  static final _fontCache = <String, List<pw.Font>>{};

  static const _files = {
    'LiberationSans': 'assets/fonts/liberation/LiberationSans',
    'LiberationSerif': 'assets/fonts/liberation/LiberationSerif',
    'LiberationMono': 'assets/fonts/liberation/LiberationMono',
  };

  static Future<List<pw.Font>> _family(String? name) async {
    final key = _files.containsKey(name) ? name! : 'LiberationSans';
    final hit = _fontCache[key];
    if (hit != null) return hit;
    final fonts = <pw.Font>[];
    for (final suffix in ['Regular', 'Bold', 'Italic', 'BoldItalic']) {
      fonts.add(pw.Font.ttf(await rootBundle.load('${_files[key]}-$suffix.ttf')));
    }
    return _fontCache[key] = fonts;
  }

  static PdfColor _col(int argb) => PdfColor.fromInt(argb);

  /// Teilt [n] Elemente mit den Größen [size] in Seitengruppen (erster, letzter Index).
  static List<(int, int)> groups(int from, int to, double Function(int) size, double limit, Set<int> breaks) {
    final out = <(int, int)>[];
    var start = from;
    var acc = 0.0;
    for (var i = from; i <= to; i++) {
      final s = size(i);
      if (i > start && (acc + s > limit + 0.01 || breaks.contains(i))) {
        out.add((start, i - 1));
        start = i;
        acc = 0;
      }
      acc += s;
    }
    out.add((start, to));
    return out;
  }

  static Future<Uint8List?> _chartPng(Workbook wb, int si, SheetChart ch, double pxScale) async {
    final w = (ch.w * pxScale).round();
    final h = (ch.h * pxScale).round();
    final rec = ui.PictureRecorder();
    final canvas = ui.Canvas(rec);
    paintChart(
      canvas,
      ui.Size(w.toDouble(), h.toDouble()),
      ch,
      buildChartData(wb, si, ch),
      bg: const ui.Color(0xFFFFFFFF),
      fg: const ui.Color(0xFF000000),
      gridColor: const ui.Color(0xFFD0D0D0),
      s: pxScale,
    );
    final img = await rec.endRecording().toImage(w, h);
    final bytes = await img.toByteData(format: ui.ImageByteFormat.png);
    return bytes?.buffer.asUint8List();
  }

  static String _fill(String t, int page, int pages, String sheet, DateTime now) {
    String two(int v) => v.toString().padLeft(2, '0');
    return t
        .replaceAll('{Seite}', '$page')
        .replaceAll('{Seiten}', '$pages')
        .replaceAll('{Blatt}', sheet)
        .replaceAll('{Datum}', '${two(now.day)}.${two(now.month)}.${now.year}')
        .replaceAll('{Zeit}', '${two(now.hour)}:${two(now.minute)}');
  }

  /// [si]: aktuelles Blatt, [selection]: markierter Bereich (für [PrintScope.selection]).
  static Future<Uint8List> build(
    Workbook wb,
    SheetPrintOptions o, {
    required int si,
    ({int c1, int r1, int c2, int r2})? selection,
    DateTime? now,
  }) async {
    final stamp = now ?? DateTime.now();
    final fmt = o.landscape ? PdfPageFormat.a4.landscape : PdfPageFormat.a4;
    final fonts = <String, List<pw.Font>>{for (final n in _files.keys) n: await _family(n)};
    final sheetIdx = o.scope == PrintScope.all ? [for (var i = 0; i < wb.sheets.length; i++) i] : [si];

    final hasHeader = o.header.trim().isNotEmpty;
    final hasFooter = o.footer.trim().isNotEmpty;
    final top = o.margin + (hasHeader ? 14 : 0);
    final bottom = o.margin + (hasFooter ? 14 : 0);
    final printW = fmt.width - 2 * o.margin;
    final printH = fmt.height - top - bottom;
    final hx = o.headings ? 26.0 : 0.0;
    final hy = o.headings ? 14.0 : 0.0;

    // Seiten sammeln (erst zählen, dann zeichnen, damit {Seiten} stimmt)
    final plans = <_Page>[];
    for (final s in sheetIdx) {
      final sh = wb.sheets[s];
      var c1 = 0, r1 = 0;
      var c2 = math.max(0, sh.maxCol);
      var r2 = math.max(0, sh.maxRow);
      final sel = o.scope == PrintScope.selection && s == si ? selection : null;
      if (sel != null) {
        c1 = sel.c1;
        r1 = sel.r1;
        c2 = sel.c2;
        r2 = sel.r2;
      } else {
        for (final m in sh.merges) {
          c2 = math.max(c2, m.c2);
          r2 = math.max(r2, m.r2);
        }
        for (final ch in sh.charts) {
          // Diagramme erweitern den Druckbereich um die nötigen Standardzeilen/-spalten.
          final g0 = GridGeom(wb, s, c2 + 1, r2 + 1, 1);
          if (ch.x + ch.w > g0.totalW) c2 += ((ch.x + ch.w - g0.totalW) / GridGeom.defColW).ceil();
          if (ch.y + ch.h > g0.totalH) r2 += ((ch.y + ch.h - g0.totalH) / GridGeom.defRowH).ceil();
        }
        for (final i in sh.images) {
          final g0 = GridGeom(wb, s, c2 + 1, r2 + 1, 1);
          if (i.x + i.w > g0.totalW) c2 += ((i.x + i.w - g0.totalW) / GridGeom.defColW).ceil();
          if (i.y + i.h > g0.totalH) r2 += ((i.y + i.h - g0.totalH) / GridGeom.defRowH).ceil();
        }
        if (sh.maxRow < 0 && sh.charts.isEmpty && sh.images.isEmpty && sh.merges.isEmpty) {
          continue; // leeres Blatt
        }
      }
      if (c2 > 2000) c2 = 2000;
      if (r2 > 20000) r2 = 20000;
      final g = GridGeom(wb, s, c2 + 1, r2 + 1, 1);
      final totalW = (g.colPos[c2 + 1] - g.colPos[c1]) * _pt;
      final totalH = (g.rowPos[r2 + 1] - g.rowPos[r1]) * _pt;
      final scale = switch (o.fit) {
        PrintFit.page => math.min(1.0, math.min((printW - hx) / math.max(1, totalW), (printH - hy) / math.max(1, totalH))),
        PrintFit.width => math.min(1.0, (printW - hx) / math.max(1, totalW)),
        PrintFit.none => o.percent.clamp(10, 400) / 100,
      };
      final k = _pt * scale;
      final rowG = groups(r1, r2, (r) => g.rowH(r) * k, printH - hy, sh.rowBreaks);
      final colG = groups(c1, c2, (c) => g.colW(c) * k, printW - hx, sh.colBreaks);
      for (final cg in colG) {
        for (final rg in rowG) {
          plans.add(_Page(s, g, k, rg, cg, (c1: c1, r1: r1, c2: c2, r2: r2), sel != null));
        }
      }
    }
    if (plans.isEmpty) {
      final doc = pw.Document();
      doc.addPage(pw.Page(pageFormat: fmt, build: (_) => pw.Center(child: pw.Text('Keine Daten zum Drucken', style: pw.TextStyle(font: fonts['LiberationSans']![0])))));
      return doc.save();
    }

    final pngs = <SheetChart, pw.MemoryImage?>{};
    final doc = pw.Document();
    for (var n = 0; n < plans.length; n++) {
      final p = plans[n];
      final sh = wb.sheets[p.si];
      final g = p.geom;
      final k = p.k;
      final (r1, r2) = p.rows;
      final (c1, c2) = p.cols;
      double x(int c) => hx + (g.colPos[c] - g.colPos[c1]) * k;
      double y(int r) => hy + (g.rowPos[r] - g.rowPos[r1]) * k;
      final w = x(c2 + 1);
      final h = y(r2 + 1);

      final fills = <(Rect4, int)>[];
      final lines = <(double, double, double, double, double, int)>[]; // x1,y1,x2,y2,Breite,Farbe
      final texts = <pw.Widget>[];
      final headStyle = pw.TextStyle(font: fonts['LiberationSans']![1], fontSize: 8, color: PdfColors.grey800);
      if (o.headings) {
        const hc = 0xFFE8E8E8;
        fills.add((((l: 0.0, t: 0.0, r: w, b: hy)), hc));
        fills.add((((l: 0.0, t: 0.0, r: hx, b: h)), hc));
        for (var c = c1; c <= c2; c++) {
          texts.add(pw.Positioned(left: x(c), top: 0, child: pw.SizedBox(width: x(c + 1) - x(c), height: hy, child: pw.Center(child: pw.Text(colNameOf(c), style: headStyle)))));
          lines.add((x(c + 1), 0.0, x(c + 1), h, 0.5, 0xFF999999));
        }
        for (var r = r1; r <= r2; r++) {
          if (y(r + 1) - y(r) <= 0) continue;
          texts.add(pw.Positioned(left: 0, top: y(r), child: pw.SizedBox(width: hx, height: y(r + 1) - y(r), child: pw.Center(child: pw.Text('${r + 1}', style: headStyle)))));
          lines.add((0.0, y(r + 1), w, y(r + 1), 0.5, 0xFF999999));
        }
        lines.add((0.0, hy, w, hy, 0.5, 0xFF999999));
        lines.add((hx, 0.0, hx, h, 0.5, 0xFF999999));
      }
      final merged = <MergeRange>[
        for (final m in sh.merges)
          if (m.c1 >= c1 && m.c1 <= c2 && m.r1 >= r1 && m.r1 <= r2) m,
      ];

      void borders(Rect4 r, CellStyle st) {
        if (st.border == 0) return;
        final col = st.borderColor ?? 0xFF000000;
        double wd(int sd) => const [0.0, 0.6, 1.2, 2.0][st.side(sd)] * math.max(0.7, p.k / _pt);
        if (st.side(CellStyle.top) > 0) lines.add((r.l, r.t, r.r, r.t, wd(CellStyle.top), col));
        if (st.side(CellStyle.right) > 0) lines.add((r.r, r.t, r.r, r.b, wd(CellStyle.right), col));
        if (st.side(CellStyle.bottom) > 0) lines.add((r.l, r.b, r.r, r.b, wd(CellStyle.bottom), col));
        if (st.side(CellStyle.left) > 0) lines.add((r.l, r.t, r.l, r.b, wd(CellStyle.left), col));
      }

      void cellContent(SheetCell? cell, int c, int r, Rect4 rect) {
        final base = cell?.style ?? CellStyle.none;
        final cf = wb.condAt(p.si, c, r);
        final st = cf == null ? base : cf.applyTo(base);
        if (st.fill != null) fills.add((rect, st.fill!));
        borders(rect, st);
        if (cell == null || cell.raw.isEmpty) return;
        final v = wb.valueAt(p.si, c, r);
        final text = formatValue(v, st.numFmt);
        if (text.isEmpty) return;
        var align = st.align;
        if (align == 0) align = v is double ? 3 : (v is bool || v is SheetError ? 2 : 1);
        final fam = fonts[st.font ?? 'LiberationSans'] ?? fonts['LiberationSans']!;
        final font = st.bold && st.italic ? fam[3] : (st.bold ? fam[1] : (st.italic ? fam[2] : fam[0]));
        final Color4 color = st.color != null
            ? st.color!
            : (st.fill != null && ui.Color(st.fill!).computeLuminance() <= 0.5 ? 0xFFFFFFFF : 0xFF000000);
        final size = (st.size ?? CellStyle.defaultSize) * p.k / _pt * 0.9545;
        final deco = [
          if (st.underline > 0) pw.TextDecoration.underline,
          if (st.strike) pw.TextDecoration.lineThrough,
        ];
        texts.add(
          pw.Positioned(
            left: rect.l,
            top: rect.t,
            child: pw.SizedBox(
              width: rect.r - rect.l,
              height: rect.b - rect.t,
              child: pw.ClipRect(
                child: pw.Container(
                  padding: pw.EdgeInsets.symmetric(horizontal: 3 * p.k / _pt, vertical: 1 * p.k / _pt),
                  alignment: align == 2
                      ? pw.Alignment.center
                      : (align == 3 ? pw.Alignment.centerRight : pw.Alignment.centerLeft),
                  child: pw.Text(
                    text,
                    maxLines: st.wrap ? null : 1,
                    softWrap: st.wrap,
                    textAlign: align == 2 ? pw.TextAlign.center : (align == 3 ? pw.TextAlign.right : pw.TextAlign.left),
                    style: pw.TextStyle(
                      font: font,
                      fontSize: size,
                      color: _col(color),
                      decoration: deco.isEmpty ? null : pw.TextDecoration.combine(deco),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
      }

      for (var r = r1; r <= r2; r++) {
        if (y(r + 1) - y(r) <= 0) continue;
        for (var c = c1; c <= c2; c++) {
          if (sh.mergeAt(c, r) != null) continue;
          cellContent(sh.at(c, r), c, r, (l: x(c), t: y(r), r: x(c + 1), b: y(r + 1)));
        }
      }
      for (final m in merged) {
        final rect = (
          l: x(m.c1),
          t: y(m.r1),
          r: x(math.min(m.c2, c2) + 1),
          b: y(math.min(m.r2, r2) + 1),
        );
        cellContent(sh.at(m.c1, m.r1), m.c1, m.r1, rect);
      }

      // Diagramme dieser Seite
      final charts = <pw.Widget>[];
      for (final ch in sh.charts) {
        final px = (ch.x - g.colPos[c1]) * k;
        final py = (ch.y - g.rowPos[r1]) * k;
        final pw_ = ch.w * k;
        final ph = ch.h * k;
        if (px >= w || py >= h || px + pw_ <= 0 || py + ph <= 0) continue;
        if (p.selectionOnly) {
          final box = p.range;
          final l = g.colPos[box.c1];
          final t = g.rowPos[box.r1];
          if (ch.x < l || ch.y < t || ch.x + ch.w > g.colPos[box.c2 + 1] || ch.y + ch.h > g.rowPos[box.r2 + 1]) continue;
        }
        if (!pngs.containsKey(ch)) {
          final bytes = await _chartPng(wb, p.si, ch, math.max(1.0, math.min(3.0, 2 * k / _pt)));
          pngs[ch] = bytes == null ? null : pw.MemoryImage(bytes);
        }
        final img = pngs[ch];
        if (img == null) continue;
        charts.add(pw.Positioned(left: px, top: py, child: pw.SizedBox(width: pw_, height: ph, child: pw.Image(img, fit: pw.BoxFit.fill))));
      }

      for (final i in sh.images) {
        if (!i.drawable || i.ext == 'webp') continue;
        final px = (i.x - g.colPos[c1]) * k;
        final py = (i.y - g.rowPos[r1]) * k;
        if (px >= w || py >= h || px + i.w * k <= 0 || py + i.h * k <= 0) continue;
        charts.add(pw.Positioned(left: px, top: py, child: pw.SizedBox(width: i.w * k, height: i.h * k, child: pw.Image(pw.MemoryImage(i.bytes), fit: pw.BoxFit.fill))));
      }

      final grid = o.gridlines;
      final gridCols = [for (var c = c1; c <= c2 + 1; c++) x(c)];
      final gridRows = [for (var r = r1; r <= r2 + 1; r++) y(r)];
      final content = pw.SizedBox(
        width: w,
        height: h,
        child: pw.ClipRect(
          child: pw.Stack(
            children: [
              pw.CustomPaint(
                size: PdfPoint(w, h),
                painter: (canvas, size) {
                  for (final (r, col) in fills) {
                    canvas
                      ..setFillColor(_col(col))
                      ..drawRect(r.l, size.y - r.b, r.r - r.l, r.b - r.t)
                      ..fillPath();
                  }
                  if (grid) {
                    canvas
                      ..setStrokeColor(const PdfColor(0.78, 0.78, 0.78))
                      ..setLineWidth(0.4);
                    for (final gx in gridCols) {
                      canvas
                        ..moveTo(gx, 0)
                        ..lineTo(gx, size.y)
                        ..strokePath();
                    }
                    for (final gy in gridRows) {
                      canvas
                        ..moveTo(0, size.y - gy)
                        ..lineTo(size.x, size.y - gy)
                        ..strokePath();
                    }
                  }
                  for (final (x1, y1, x2, y2, wd, col) in lines) {
                    canvas
                      ..setStrokeColor(_col(col))
                      ..setLineWidth(wd)
                      ..moveTo(x1, size.y - y1)
                      ..lineTo(x2, size.y - y2)
                      ..strokePath();
                  }
                },
              ),
              ...texts,
              ...charts,
            ],
          ),
        ),
      );

      pw.Widget bar(String spec, double top, {required bool isTop}) {
        final filled = _fill(spec, n + 1, plans.length, sh.name, stamp);
        final parts = filled.split('|');
        final l = parts.length > 1 ? parts[0] : '';
        final m = parts.length > 2 ? parts[1] : (parts.length == 1 ? parts[0] : parts[1]);
        final r = parts.length > 2 ? parts[2] : '';
        final style = pw.TextStyle(font: fonts['LiberationSans']![0], fontSize: 9, color: PdfColors.grey800);
        return pw.Positioned(
          left: o.margin,
          top: top,
          child: pw.SizedBox(
            width: printW,
            child: pw.Row(
              children: [
                pw.Expanded(child: pw.Text(l, style: style)),
                pw.Expanded(child: pw.Text(m, style: style, textAlign: pw.TextAlign.center)),
                pw.Expanded(child: pw.Text(r, style: style, textAlign: pw.TextAlign.right)),
              ],
            ),
          ),
        );
      }

      doc.addPage(
        pw.Page(
          pageFormat: fmt,
          margin: pw.EdgeInsets.zero,
          build: (_) => pw.Stack(
            children: [
              pw.Positioned(left: o.margin, top: top, child: content),
              if (hasHeader) bar(o.header, o.margin * 0.6 + 4, isTop: true),
              if (hasFooter) bar(o.footer, fmt.height - o.margin * 0.6 - 14, isTop: false),
            ],
          ),
        ),
      );
    }
    return doc.save();
  }
}

typedef Rect4 = ({double l, double t, double r, double b});
typedef Color4 = int;

class _Page {
  _Page(this.si, this.geom, this.k, this.rows, this.cols, this.range, this.selectionOnly);
  final int si;
  final GridGeom geom;
  final double k;
  final (int, int) rows, cols;
  final ({int c1, int r1, int c2, int r2}) range;
  final bool selectionOnly;
}
