import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/painting.dart' show TextDirection, TextPainter, TextSpan;
import 'package:flutter/services.dart' show rootBundle;
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:saber/data/sheet/sheet_chart.dart';
import 'package:saber/data/sheet/sheet_format.dart';
import 'package:saber/data/sheet/sheet_formula.dart';
import 'package:saber/data/sheet/sheet_model.dart';
import 'package:saber/data/sheet/sheet_page.dart';
import 'package:saber/pages/sheet/chart_painter.dart';
import 'package:saber/pages/sheet/sheet_grid.dart';

enum PrintScope { selection, sheet, all }

enum PrintFit { none, page, width, height }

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
    this.paper = 'A4',
  });

  /// Vorgaben aus dem Seitenlayout einer Datei.
  factory SheetPrintOptions.fromPage(SheetPage p, {PrintScope scope = PrintScope.sheet}) => SheetPrintOptions(
    scope: scope,
    paper: p.paper,
    landscape: p.landscape,
    fit: !p.fit ? PrintFit.none : (p.fitH == 0 ? PrintFit.width : (p.fitW == 0 ? PrintFit.height : PrintFit.page)),
    percent: p.scale,
    gridlines: p.gridlines,
    headings: p.headings,
    header: p.header,
    footer: p.footer,
  );

  /// Papierformat, siehe [SheetPage.papers].
  String paper;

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

/// Erzeugt das PDF einer Tabelle.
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
  static List<(int, int)> groups(int from, int to, double Function(int) size, double limit, Set<int> breaks, {double Function(int start)? extra}) {
    final out = <(int, int)>[];
    var start = from;
    var acc = extra?.call(from) ?? 0.0;
    for (var i = from; i <= to; i++) {
      final s = size(i);
      if (i > start && (acc + s > limit + 0.01 || breaks.contains(i))) {
        out.add((start, i - 1));
        start = i;
        acc = extra?.call(i) ?? 0;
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

  /// Letzte Spalte, bis zu der übergelaufener Text reicht (sonst würde eine Überschrift abgeschnitten).
  static int _overflowCol(Workbook wb, int si, int last) {
    final sh = wb.sheets[si];
    var out = last;
    sh.cells.forEach((key, cell) {
      final st = cell.style;
      if (cell.raw.isEmpty || st.wrap || st.align > 1) return;
      final c = Sheet.colOf(key), r = Sheet.rowOf(key);
      if (sh.mergeAt(c, r) != null) return;
      final v = wb.valueAt(si, c, r);
      if (v is! String) return;
      final tp = TextPainter(text: TextSpan(text: formatValue(v, st.numFmt), style: GridGeom.textStyle(st, 1)), textDirection: TextDirection.ltr)..layout();
      final need = tp.width + 8;
      var w = 0.0;
      var cc = c;
      for (; cc < c + 50; cc++) {
        if (cc > c && !(sh.at(cc, r)?.raw.isEmpty ?? true)) {
          cc--;
          break;
        }
        w += sh.colWidths[cc] ?? GridGeom.defColW;
        if (w >= need) break;
      }
      if (cc > out) out = cc;
    });
    return out;
  }

  /// Was auf dem Papier wirklich zu sehen ist: Text, Rahmen, farbige (nicht weiße)
  /// Flächen, Diagramme und Bilder. Leere, nur formatierte Zellen (etwa weiß gefüllt
  /// oder Formeln ohne Ergebnis) zählen nicht. `null`, wenn nichts zu sehen ist.
  static ({int c1, int r1, int c2, int r2})? visibleBounds(Workbook wb, int si) {
    final sh = wb.sheets[si];
    int? c1, r1, c2, r2;
    void add(int a, int b, int c, int d) {
      c1 = math.min(c1 ?? a, a);
      r1 = math.min(r1 ?? b, b);
      c2 = math.max(c2 ?? c, c);
      r2 = math.max(r2 ?? d, d);
    }

    bool colored(int? argb) => argb != null && argb >>> 24 != 0 && argb & 0xFFFFFF != 0xFFFFFF;
    sh.cells.forEach((key, cell) {
      final c = Sheet.colOf(key), r = Sheet.rowOf(key);
      final st = cell.style;
      var seen = st.border != 0 || colored(st.fill);
      if (!seen && cell.raw.isNotEmpty) seen = formatValue(wb.valueAt(si, c, r), st.numFmt).isNotEmpty;
      if (!seen) return;
      final m = sh.mergeAt(c, r);
      if (m == null) {
        add(c, r, c, r);
      } else {
        add(m.c1, m.r1, m.c2, m.r2);
      }
    });
    if (sh.charts.isNotEmpty || sh.images.isNotEmpty) {
      var right = 0.0, bottom = 0.0;
      for (final b in [for (final ch in sh.charts) (ch.x, ch.y, ch.w, ch.h), for (final i in sh.images) (i.x, i.y, i.w, i.h)]) {
        right = math.max(right, b.$1 + b.$3);
        bottom = math.max(bottom, b.$2 + b.$4);
      }
      final g = GridGeom(wb, si, math.min(2000, right ~/ 8 + 2), math.min(20000, bottom ~/ 8 + 2), 1);
      int at(List<double> pos, double v) {
        var i = 0;
        while (i + 2 < pos.length && pos[i + 1] <= v) {
          i++;
        }
        return i;
      }

      for (final b in [for (final ch in sh.charts) (ch.x, ch.y, ch.w, ch.h), for (final i in sh.images) (i.x, i.y, i.w, i.h)]) {
        add(at(g.colPos, b.$1), at(g.rowPos, b.$2), at(g.colPos, b.$1 + b.$3 - 0.5), at(g.rowPos, b.$2 + b.$4 - 0.5));
      }
    }
    if (c1 == null) return null;
    final last = _overflowCol(wb, si, c2!);
    return (c1: c1!, r1: r1!, c2: math.min(2000, last), r2: math.min(20000, r2!));
  }

  /// Vorschlag für den Druckdialog, wenn die Datei nichts vorgibt: breite Blätter quer;
  /// passt alles gut lesbar auf eine Seite, wird diese ausgefüllt, sonst nur die Breite angepasst.
  static ({bool landscape, PrintFit fit}) suggest(Workbook wb, int si, {({int c1, int r1, int c2, int r2})? selection, String paper = 'A4'}) {
    final sh = wb.sheets[si];
    final seen = selection == null ? visibleBounds(wb, si) : null;
    final c1 = selection?.c1 ?? seen?.c1 ?? 0, r1 = selection?.r1 ?? seen?.r1 ?? 0;
    final c2 = selection?.c2 ?? seen?.c2 ?? math.max(0, sh.maxCol);
    final r2 = math.min(selection?.r2 ?? seen?.r2 ?? math.max(0, sh.maxRow), 20000);
    final g = GridGeom(wb, si, c2 + 1, r2 + 1, 1);
    final w = math.max(1.0, (g.colPos[c2 + 1] - g.colPos[c1]) * _pt);
    final h = math.max(1.0, (g.rowPos[r2 + 1] - g.rowPos[r1]) * _pt);
    final landscape = w > h;
    final (pw0, ph0) = SheetPage.papers[paper] ?? SheetPage.papers['A4']!;
    final scale = math.min(((landscape ? ph0 : pw0) - 72) / w, ((landscape ? pw0 : ph0) - 72) / h);
    return (landscape: landscape, fit: scale >= 0.6 ? PrintFit.page : PrintFit.width);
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
    final (paperW, paperH) = SheetPage.papers[o.paper] ?? SheetPage.papers['A4']!;
    final fmt = o.landscape ? PdfPageFormat(paperH, paperW) : PdfPageFormat(paperW, paperH);
    final fonts = <String, List<pw.Font>>{for (final n in _files.keys) n: await _family(n)};
    final sheetIdx = o.scope == PrintScope.all ? [for (var i = 0; i < wb.sheets.length; i++) i] : [si];

    final hasHeader = o.header.trim().isNotEmpty;
    final hasFooter = o.footer.trim().isNotEmpty;
    final hx = o.headings ? 26.0 : 0.0;
    final hy = o.headings ? 14.0 : 0.0;

    // Seiten sammeln (erst zählen, dann zeichnen, damit {Seiten} stimmt)
    final plans = <_Page>[];
    for (final s in sheetIdx) {
      final sh = wb.sheets[s];
      final page = sh.page;
      // Ränder: aus der Datei, sonst Feders Vorgabe.
      final left = page?.left ?? o.margin, right = page?.right ?? o.margin;
      final top = page == null ? o.margin + (hasHeader ? 14 : 0) : math.max(page.top, hasHeader ? page.headerDist + 14 : page.top);
      final bottom = page == null ? o.margin + (hasFooter ? 14 : 0) : math.max(page.bottom, hasFooter ? page.footerDist + 14 : page.bottom);
      final printW = math.max(72.0, fmt.width - left - right);
      final printH = math.max(72.0, fmt.height - top - bottom);
      var c1 = 0, r1 = 0;
      var c2 = math.max(0, sh.maxCol);
      var r2 = math.max(0, sh.maxRow);
      final sel = o.scope == PrintScope.selection && s == si ? selection : null;
      if (sel != null) {
        c1 = sel.c1;
        r1 = sel.r1;
        c2 = sel.c2;
        r2 = sel.r2;
      } else if (page?.area != null) {
        final a = page!.area!;
        c1 = a.c1;
        r1 = a.r1;
        c2 = a.c2;
        r2 = a.r2;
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
        // Gefärbte oder umrahmte leere Zellen (z. B. Kalenderraster) gehören zum Blatt.
        sh.cells.forEach((key, cell) {
          if (cell.style.fill == null && cell.style.border == 0) return;
          final c = Sheet.colOf(key), r = Sheet.rowOf(key);
          if (c > c2 && c <= c2 + 50) c2 = c;
          if (r > r2 && r <= r2 + 200) r2 = r;
        });
        c2 = math.max(c2, _overflowCol(wb, s, c2));
      }
      // Beim Einpassen zählt nur, was zu sehen ist: Sonst verkleinern unsichtbare
      // Zellen am Rand das Blatt, und es wird nicht bis zum Papierrand vergrößert.
      if (sel == null && o.fit != PrintFit.none) {
        final seen = visibleBounds(wb, s);
        if (seen != null) {
          final area = page?.area;
          // Ein Druckbereich aus der Datei wird nur enger, nie weiter.
          final a = area == null ? seen.c1 : math.max(area.c1, seen.c1), b = area == null ? seen.r1 : math.max(area.r1, seen.r1);
          final c = area == null ? seen.c2 : math.min(area.c2, seen.c2), d = area == null ? seen.r2 : math.min(area.r2, seen.r2);
          if (a <= c && b <= d) {
            c1 = a;
            r1 = b;
            c2 = c;
            r2 = d;
          }
        }
      }
      if (c2 > 2000) c2 = 2000;
      if (r2 > 20000) r2 = 20000;
      final g = GridGeom(wb, s, c2 + 1, r2 + 1, 1);
      final totalW = (g.colPos[c2 + 1] - g.colPos[c1]) * _pt;
      final totalH = (g.rowPos[r2 + 1] - g.rowPos[r1]) * _pt;
      // „Alles auf eine Seite“ nutzt die Seite aus und vergrößert dafür auch;
      // die beiden anderen Arten verkleinern nur.
      final byW = (printW - hx) / math.max(1, totalW), byH = (printH - hy) / math.max(1, totalH);
      final scale = switch (o.fit) {
        PrintFit.page => math.min(4.0, math.min(byW, byH)),
        PrintFit.width => math.min(1.0, byW),
        PrintFit.height => math.min(1.0, byH),
        PrintFit.none => o.percent.clamp(10, 400) / 100,
      };
      final k = _pt * scale;
      // Wiederholte Zeilen/Spalten: nur auf Seiten, die hinter ihnen beginnen.
      final rr = sel == null ? page?.repeatRows : null, rc = sel == null ? page?.repeatCols : null;
      double span(List<double> pos, (int, int)? x, int count) => x == null || x.$2 >= count ? 0 : (pos[x.$2 + 1] - pos[x.$1]) * k;
      final repH = span(g.rowPos, rr, r2 + 1), repW = span(g.colPos, rc, c2 + 1);
      final rowG = groups(r1, r2, (r) => g.rowH(r) * k, printH - hy, o.fit == PrintFit.page || o.fit == PrintFit.height ? const {} : sh.rowBreaks, extra: (start) => rr != null && start > rr.$2 ? repH : 0);
      final colG = groups(c1, c2, (c) => g.colW(c) * k, printW - hx, o.fit == PrintFit.page || o.fit == PrintFit.width ? const {} : sh.colBreaks, extra: (start) => rc != null && start > rc.$2 ? repW : 0);
      for (final cg in colG) {
        for (final rg in rowG) {
          plans.add(
            _Page(
              s, g, k, rg, cg, (c1: c1, r1: r1, c2: c2, r2: r2), sel != null,
              repeatRows: rr != null && repH > 0 && rg.$1 > rr.$2 ? rr : null,
              repeatCols: rc != null && repW > 0 && cg.$1 > rc.$2 ? rc : null,
              margins: (l: left, t: top, r: right, b: bottom),
              center: o.fit == PrintFit.page,
            ),
          );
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
      final rr = p.repeatRows, rc = p.repeatCols;
      final repH = rr == null ? 0.0 : (g.rowPos[rr.$2 + 1] - g.rowPos[rr.$1]) * k;
      final repW = rc == null ? 0.0 : (g.colPos[rc.$2 + 1] - g.colPos[rc.$1]) * k;
      final rowList = [if (rr != null) for (var r = rr.$1; r <= rr.$2; r++) r, for (var r = r1; r <= r2; r++) r];
      final colList = [if (rc != null) for (var c = rc.$1; c <= rc.$2; c++) c, for (var c = c1; c <= c2; c++) c];
      double x(int c) => rc != null && c >= rc.$1 && c <= rc.$2 && c < c1 ? hx + (g.colPos[c] - g.colPos[rc.$1]) * k : hx + repW + (g.colPos[c] - g.colPos[c1]) * k;
      double y(int r) => rr != null && r >= rr.$1 && r <= rr.$2 && r < r1 ? hy + (g.rowPos[r] - g.rowPos[rr.$1]) * k : hy + repH + (g.rowPos[r] - g.rowPos[r1]) * k;
      double xr(int c) => x(c) + g.colW(c) * k;
      double yb(int r) => y(r) + g.rowH(r) * k;
      final w = x(c2) + g.colW(c2) * k;
      final h = y(r2) + g.rowH(r2) * k;

      final fills = <(Rect4, int)>[];
      final lines = <(double, double, double, double, double, int)>[]; // x1,y1,x2,y2,Breite,Farbe
      final texts = <pw.Widget>[];
      final headStyle = pw.TextStyle(font: fonts['LiberationSans']![1], fontSize: 8, color: PdfColors.grey800);
      if (o.headings) {
        const hc = 0xFFE8E8E8;
        fills.add((((l: 0.0, t: 0.0, r: w, b: hy)), hc));
        fills.add((((l: 0.0, t: 0.0, r: hx, b: h)), hc));
        for (final c in colList) {
          texts.add(pw.Positioned(left: x(c), top: 0, child: pw.SizedBox(width: xr(c) - x(c), height: hy, child: pw.Center(child: pw.Text(colNameOf(c), style: headStyle)))));
          lines.add((xr(c), 0.0, xr(c), h, 0.5, 0xFF999999));
        }
        for (final r in rowList) {
          if (yb(r) - y(r) <= 0) continue;
          texts.add(pw.Positioned(left: 0, top: y(r), child: pw.SizedBox(width: hx, height: yb(r) - y(r), child: pw.Center(child: pw.Text('${r + 1}', style: headStyle)))));
          lines.add((0.0, yb(r), w, yb(r), 0.5, 0xFF999999));
        }
        lines.add((0.0, hy, w, hy, 0.5, 0xFF999999));
        lines.add((hx, 0.0, hx, h, 0.5, 0xFF999999));
      }
      final merged = <MergeRange>[
        for (final m in sh.merges)
          if (colList.contains(m.c1) && rowList.contains(m.r1)) m,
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
        // Wie am Bildschirm: Langer Text läuft in die leeren Zellen rechts daneben.
        var right = rect.r;
        if (align == 1 && v is String && !st.wrap && sh.mergeAt(c, r) == null) {
          for (var cc = c + 1; cc <= c2 && (sh.at(cc, r)?.raw.isEmpty ?? true) && sh.mergeAt(cc, r) == null; cc++) {
            right = xr(cc);
          }
        }
        texts.add(
          pw.Positioned(
            left: rect.l,
            top: rect.t,
            child: pw.SizedBox(
              width: right - rect.l,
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

      for (final r in rowList) {
        if (yb(r) - y(r) <= 0) continue;
        for (final c in colList) {
          if (sh.mergeAt(c, r) != null) continue;
          cellContent(sh.at(c, r), c, r, (l: x(c), t: y(r), r: xr(c), b: yb(r)));
        }
      }
      for (final m in merged) {
        final rect = (
          l: x(m.c1),
          t: y(m.r1),
          r: xr(rc != null && m.c1 < c1 ? math.min(m.c2, rc.$2) : math.min(m.c2, c2)),
          b: yb(rr != null && m.r1 < r1 ? math.min(m.r2, rr.$2) : math.min(m.r2, r2)),
        );
        cellContent(sh.at(m.c1, m.r1), m.c1, m.r1, rect);
      }

      // Diagramme dieser Seite
      final charts = <pw.Widget>[];
      for (final ch in sh.charts) {
        final px = repW + (ch.x - g.colPos[c1]) * k;
        final py = repH + (ch.y - g.rowPos[r1]) * k;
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
        final px = repW + (i.x - g.colPos[c1]) * k;
        final py = repH + (i.y - g.rowPos[r1]) * k;
        if (px >= w || py >= h || px + i.w * k <= 0 || py + i.h * k <= 0) continue;
        charts.add(pw.Positioned(left: px, top: py, child: pw.SizedBox(width: i.w * k, height: i.h * k, child: pw.Image(pw.MemoryImage(i.bytes), fit: pw.BoxFit.fill))));
      }

      final grid = o.gridlines;
      final gridCols = [for (final c in colList) x(c), w];
      final gridRows = [for (final r in rowList) y(r), h];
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

      final m = p.margins;
      final page = sh.page;
      final printW = fmt.width - m.l - m.r;
      final dx = p.center || page != null && page.centerH ? math.max(0.0, (printW - w) / 2) : 0.0;
      final dy = page != null && page.centerV ? math.max(0.0, (fmt.height - m.t - m.b - h) / 2) : 0.0;

      pw.Widget bar(String spec, double top) {
        final filled = _fill(spec, n + 1, plans.length, sh.name, stamp);
        final parts = filled.split('|');
        final l = parts.length > 1 ? parts[0] : '';
        final mid = parts.length > 2 ? parts[1] : (parts.length == 1 ? parts[0] : parts[1]);
        final r = parts.length > 2 ? parts[2] : '';
        final style = pw.TextStyle(font: fonts['LiberationSans']![0], fontSize: 9, color: PdfColors.grey800);
        return pw.Positioned(
          left: m.l,
          top: top,
          child: pw.SizedBox(
            width: printW,
            child: pw.Row(
              children: [
                pw.Expanded(child: pw.Text(l, style: style)),
                pw.Expanded(child: pw.Text(mid, style: style, textAlign: pw.TextAlign.center)),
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
              pw.Positioned(left: m.l + dx, top: m.t + dy, child: content),
              if (hasHeader) bar(o.header, page?.headerDist ?? o.margin * 0.6 + 4),
              if (hasFooter) bar(o.footer, fmt.height - (page == null ? o.margin * 0.6 + 14 : page.footerDist + 11)),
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
  _Page(this.si, this.geom, this.k, this.rows, this.cols, this.range, this.selectionOnly, {this.repeatRows, this.repeatCols, required this.margins, this.center = false});
  final bool center;
  final (int, int)? repeatRows, repeatCols;
  final ({double l, double t, double r, double b}) margins;
  final int si;
  final GridGeom geom;
  final double k;
  final (int, int) rows, cols;
  final ({int c1, int r1, int c2, int r2}) range;
  final bool selectionOnly;
}
