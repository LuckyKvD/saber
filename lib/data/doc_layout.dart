import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:saber/data/doc_export.dart';
import 'package:saber/data/doc_images.dart';
import 'package:saber/data/doc_shape_paint.dart';
import 'package:saber/data/documents.dart';

/// Ein Stück eines Absatzes auf einer Seite (ganze Zeilen).
class PagePart {
  PagePart({
    required this.para,
    required this.firstLine,
    required this.endLine,
    required this.y,
    required this.height,
    required this.paintOffset,
    required this.page,
    this.dx = 0,
    required this.width,
  });

  /// Versatz der Spalte vom linken Rand und Breite der Spalte (pt).
  final double dx, width;
  final int para;
  final int firstLine, endLine; // endLine exklusiv
  final double y; // Oberkante auf der Seite (pt)
  final double height;
  final double paintOffset; // Oberkante der ersten Zeile im Absatz (pt)
  final int page;
}

/// Ein Bild, das auf einer Seite sitzt (Seitenkoordinaten in pt).
class PlacedImage {
  PlacedImage(this.id, this.rect, this.rot, this.docOffset, {required this.inline});
  final String id;
  final Rect rect;
  final double rot;
  final int docOffset;
  final bool inline;

  bool hit(Offset pt) {
    if (rot == 0) return rect.contains(pt);
    final a = -rot * math.pi / 180;
    final d = pt - rect.center;
    final q = Offset(
      d.dx * math.cos(a) - d.dy * math.sin(a),
      d.dx * math.sin(a) + d.dy * math.cos(a),
    );
    return rect.contains(q + rect.center);
  }
}

/// Fußnotenmarke im Absatz: Stelle, Platzhalternummer im Textpainter, Text.
typedef FnRef = ({int offset, int place, String text});

/// Breite des Platzhalters für die Nummer und Schriftgröße der Nummer im Text.
const fnMarkW = 8.0;

/// Platz für die Sprechblase eines Kommentars.
const cmMarkW = 17.0;
const fnMarkSize = 6.5;

/// Abstand über dem Fußnotenblock (Trennlinie) in pt.
const fnSep = 10.0;

/// Eine Fußnote am Seitenende: gesetzter Text samt Höhe.
class FnNote {
  FnNote(this.no, this.lp, [this.dx = 0]);
  final double dx;
  final int no;
  final LaidPara lp;
  double get height => lp.height;
}

class PageLayout {
  final parts = <PagePart>[];

  /// Fußnoten dieser Seite und die dafür unten reservierte Höhe (inkl. Trennlinienabstand).
  final notes = <FnNote>[];
  double noteH = 0;

  /// Frei platzierte Bilder dieser Seite.
  final free = <PlacedImage>[];
}

/// Ein Bild innerhalb eines Absatzes.
class InlineImg {
  InlineImg(this.id, this.offset, this.rect, this.free);
  final String id;
  final int offset; // Zeichenposition im Absatz
  final Rect rect; // Absatzkoordinaten (bei freien Bildern leer)
  final bool free;
}

/// Eine einzeln gesetzte Zeile eines Absatzes, der Bildern ausweicht.
class FlowLine {
  FlowLine(this.start, this.end, this.tp, this.dx, this.width, this.top, this.textH);
  final int start, end; // Zeichenbereich [start, end) im Absatz
  final TextPainter tp; // Teilabsatz ab [start]; nur dessen erste Zeile zählt
  final double dx; // Einrückung gegenüber dem Absatzrand (pt)
  final double width; // verfügbare Breite dieser Zeile
  final double top; // Oberkante im Absatz
  final double textH; // Höhe des Textes dieser Zeile
}

/// Fertig gesetzter Absatz (wird zwischengespeichert).
class LaidPara {
  LaidPara(
    this.tp,
    this.x,
    this.marker,
    this.markerX,
    this.lineTops,
    this.lineHeights,
    this.length,
    this.images, {
    this.flow,
    this.src,
  });

  /// Der gesetzte Absatz (für den PDF-Export).
  final DocPara? src;

  /// Fußnotenmarken dieses Absatzes (Stelle im Absatz, Platzhalter-Nr., Text).
  List<FnRef> fnRefs = const [];

  /// Nummern der Fußnotenmarken (parallel zu [fnRefs]); setzt [DocLayout.build] je Aufbau.
  List<int> fnNos = const [];

  /// Platzhalter der Kommentar-Marken dieses Absatzes.
  List<int> cmPlaces = const [];

  /// Stelle jeder Kommentarmarke im Absatz, gleiche Reihenfolge wie [cmPlaces].
  List<int> cmOffsets = const [];

  /// Zeichnet Kommentar-Marken und die Nummern der Fußnotenmarken (hochgestellt) an ihre Platzhalter.
  void paintFnMarks(Canvas canvas) {
    if ((fnRefs.isEmpty && cmPlaces.isEmpty) || flow != null) return;
    final boxes = tp.inlinePlaceholderBoxes ?? const <TextBox>[];
    final mark = Paint()..color = const Color(0xFFF9A825);
    for (final pl in cmPlaces) {
      if (pl >= boxes.length) continue;
      final b = boxes[pl];
      final top = b.bottom - 20;
      canvas.drawRRect(RRect.fromRectAndRadius(Rect.fromLTWH(b.left + .5, top, 16, 12.5), const Radius.circular(3)), mark);
      canvas.drawPath(Path()..moveTo(b.left + 3.5, top + 12)..lineTo(b.left + 3.5, top + 17)..lineTo(b.left + 9, top + 12)..close(), mark);
      // Zwei Zeilen „Text“ in der Blase.
      final ink = Paint()..color = const Color(0xFFFFFFFF)..strokeWidth = 1.4;
      canvas.drawLine(Offset(b.left + 4, top + 4.5), Offset(b.left + 13, top + 4.5), ink);
      canvas.drawLine(Offset(b.left + 4, top + 8.2), Offset(b.left + 10.5, top + 8.2), ink);
    }
    for (var k = 0; k < fnRefs.length && k < fnNos.length; k++) {
      final pl = fnRefs[k].place;
      if (pl >= boxes.length) continue;
      final b = boxes[pl];
      final t = TextPainter(
        text: TextSpan(
          text: '${fnNos[k]}',
          style: const TextStyle(fontFamily: DocDefaults.defaultFont, fontSize: fnMarkSize, color: Color(0xFF000000)),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      t.paint(canvas, Offset(b.left, b.bottom - t.height - 6));
    }
  }

  /// Gesetzt, wenn der Absatz eine Tabellenzeile ist.
  TableLayout? table;

  /// Gesetzt nur bei Absätzen, die um Bilder herumlaufen (zeilenweise gesetzt).
  final List<FlowLine>? flow;

  double textHeightOf(int j) => flow == null ? lineHeights[j] : flow![j].textH;

  int _flowLineOf(int off) {
    final f = flow!;
    var j = 0;
    for (var i = 0; i < f.length; i++) {
      if (f[i].start <= off) j = i;
    }
    return j;
  }

  /// Cursorposition im Absatz: x und Oberkante der Zeile.
  Offset caretXY(int off) {
    final f = flow;
    if (f == null) return tp.getOffsetForCaret(TextPosition(offset: off), Rect.zero);
    final l = f[_flowLineOf(off)];
    final o = l.tp.getOffsetForCaret(TextPosition(offset: math.max(0, off - l.start)), Rect.zero);
    return Offset(l.dx + o.dx, l.top);
  }

  /// Index der Zeile, in der [off] liegt.
  int lineOfOffset(int off) =>
      flow == null ? lineAtY(caretXY(off).dy + 1) : _flowLineOf(off);

  /// Zeichenposition an einem Punkt (Absatzkoordinaten).
  int offsetAtLocal(Offset local) {
    final f = flow;
    if (f == null) return tp.getPositionForOffset(local).offset;
    var j = lineAtY(local.dy);
    // mehrere Streifen in einer Zeile: den passenden nach x wählen
    final top = f[j].top;
    var best = j;
    var bestD = double.infinity;
    for (var k = j; k >= 0 && f[k].top == top; k--) {
      final d = local.dx < f[k].dx ? f[k].dx - local.dx : (local.dx > f[k].dx + f[k].width ? local.dx - f[k].dx - f[k].width : 0.0);
      if (d < bestD) {
        bestD = d;
        best = k;
      }
    }
    j = best;
    final l = f[j];
    var o = l.start + l.tp.getPositionForOffset(Offset(local.dx - l.dx, l.textH / 2)).offset;
    if (j < f.length - 1 && o >= l.end) o = math.max(l.start, l.end - 1);
    return o;
  }

  /// Auswahlrechtecke für [s, e) in Absatzkoordinaten.
  List<Rect> boxesFor(int s, int e) {
    final f = flow;
    if (f == null) {
      return [
        for (final b in tp.getBoxesForSelection(TextSelection(baseOffset: s, extentOffset: e)))
          Rect.fromLTRB(b.left, b.top, b.right, b.bottom),
      ];
    }
    final out = <Rect>[];
    for (final l in f) {
      final a = math.max(s, l.start), b = math.min(e, l.end);
      if (b <= a) continue;
      for (final bx in l.tp.getBoxesForSelection(
        TextSelection(baseOffset: a - l.start, extentOffset: b - l.start),
      )) {
        if ((bx.top + bx.bottom) / 2 > l.textH) continue;
        out.add(Rect.fromLTRB(l.dx + bx.left, l.top + bx.top, l.dx + bx.right, l.top + bx.bottom));
      }
    }
    return out;
  }

  static TextPainter? _breakLabel;

  void paintText(Canvas canvas) {
    table?.paint(canvas);
    if (src != null && src!.isPageBreak) {
      final w = tp.width;
      final label = _breakLabel ??= TextPainter(
        text: const TextSpan(text: 'Seitenumbruch', style: TextStyle(fontSize: 9, color: Color(0xFF8A9099))),
        textDirection: TextDirection.ltr,
      )..layout();
      final y = 7.0;
      final paint = Paint()
        ..color = const Color(0xFFB0B6BE)
        ..strokeWidth = 0.8;
      final gap = label.width + 12;
      final left = (w - gap) / 2;
      for (var x = 0.0; x < left; x += 6) {
        canvas.drawLine(Offset(x, y), Offset(math.min(x + 3, left), y), paint);
      }
      for (var x = left + gap; x < w; x += 6) {
        canvas.drawLine(Offset(x, y), Offset(math.min(x + 3, w), y), paint);
      }
      label.paint(canvas, Offset((w - label.width) / 2, y - label.height / 2));
      return;
    }
    final f = flow;
    if (f == null) {
      tp.paint(canvas, Offset.zero);
      paintFnMarks(canvas);
      return;
    }
    for (final l in f) {
      canvas.save();
      canvas.clipRect(Rect.fromLTWH(l.dx - 1, l.top, l.width + 2, l.textH + 1));
      canvas.translate(l.dx, l.top);
      l.tp.paint(canvas, Offset.zero);
      canvas.restore();
    }
  }

  final TextPainter tp;
  final double x;
  final String? marker;
  final double markerX;
  final List<double> lineTops, lineHeights;
  final int length; // Zeichen ohne Absatzende
  final List<InlineImg> images;

  int lineAtY(double y) {
    var j = 0;
    for (var i = 0; i < lineTops.length; i++) {
      if (lineTops[i] <= y + 0.5) j = i;
    }
    return j;
  }

  double get height {
    var h = 0.0;
    for (final x in lineHeights) {
      h += x;
    }
    return h;
  }
}

/// Eine gesetzte Tabellenzelle (Koordinaten relativ zur Zeile).
class TableCellLayout {
  TableCellLayout(this.rect, this.paras, this.ys);
  final Rect rect;
  final List<LaidPara> paras;

  /// Oberkante jedes Absatzes, relativ zum Zelleninhalt.
  final List<double> ys;
}

/// Eine gesetzte Tabellenzeile.
class TableLayout {
  TableLayout(this.tableId, this.cells, this.height, this.header);
  final String tableId;
  final List<TableCellLayout> cells;
  final double height;
  final bool header;

  /// Innenabstand der Zellen in Punkt.
  static const pad = 4.0;

  void paint(Canvas canvas) {
    final fill = Paint()..color = const Color(0xFFEAEEF3);
    final line = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 0.6
      ..color = const Color(0xFF6B7280);
    for (final c in cells) {
      if (header) canvas.drawRect(c.rect, fill);
      for (var i = 0; i < c.paras.length; i++) {
        canvas.save();
        canvas.translate(c.rect.left + pad, c.rect.top + pad + c.ys[i]);
        c.paras[i].paintText(canvas);
        canvas.restore();
      }
      canvas.drawRect(c.rect, line);
    }
  }
}

/// Eine als Objekt platzierte Tabelle: alle Zeilen untereinander.
class ObjTable {
  ObjTable(this.rows, this.ys, this.height);
  final List<TableLayout> rows;

  /// Oberkante jeder Zeile.
  final List<double> ys;
  final double height;

  void paint(Canvas canvas) {
    for (var i = 0; i < rows.length; i++) {
      canvas.save();
      canvas.translate(0, ys[i]);
      rows[i].paint(canvas);
      canvas.restore();
    }
  }
}

/// Gesetzte Kopf- oder Fußzeile.
class HfLayout {
  HfLayout(this.paras, this.ys, this.height, {this.free = const []});

  /// Frei platzierte Bilder (Koordinaten ab Oberkante der Zeile).
  final List<PlacedImage> free;
  final List<LaidPara> paras;
  final List<double> ys;
  final double height;
}

/// Heutiges Datum als TT.MM.JJJJ (für das Feld {Tagesdatum} in Kopf-/Fußzeilen).
String todayText([DateTime? now]) {
  final t = now ?? DateTime.now();
  String two(int n) => n.toString().padLeft(2, '0');
  return '${two(t.day)}.${two(t.month)}.${t.year}';
}

typedef DocLayoutCache = Map<String, LaidPara>;

/// Hindernis für den Textumfluss: aufgeblähter Umrisskasten, bei gedrehten
/// Bildern zusätzlich die echten Ecken (der Text folgt dann dem Umriss).
class _Obst {
  _Obst(this.rect, [this.quad]);
  final Rect rect;
  final List<Offset>? quad;

  _Obst shift(double dy) =>
      _Obst(rect.shift(Offset(0, dy)), quad == null ? null : [for (final q in quad!) q.translate(0, dy)]);
}

/// Zeile(n) eines Teilabsatzes für den Umfluss (zwischengespeichert).
typedef _Fl = ({TextPainter tp, double h, List<(String, int, bool)> refs});

/// Ein Wortstück mit Position (Absatzkoordinaten) für den PDF-Export.
class PlacedText {
  PlacedText(this.text, this.x, this.baseline, this.run, this.size, this.bold);
  final String text;
  final double x, baseline;
  final DocRun run;
  final double size;
  final bool bold;
}

/// Unterstreichung / Durchstreichung (Absatzkoordinaten).
class PlacedDeco {
  PlacedDeco(this.x1, this.x2, this.y, this.width, this.color, {this.fill = false});

  /// [fill]: gefülltes Rechteck (Textmarker); [y] ist dann die Oberkante, [width] die Höhe.
  final double x1, x2, y, width;
  final int? color;
  final bool fill;
}

/// Text eines Absatzes zeilenweise in Absatzkoordinaten, genau so, wie ihn der
/// Editor setzt (Grundlage für den PDF-Export).
({List<PlacedText> words, List<PlacedDeco> decos}) paraText(LaidPara lp, int fromLine, int toLine) {
  final words = <PlacedText>[];
  final decos = <PlacedDeco>[];
  final src = lp.src;
  if (src == null) return (words: words, decos: decos);
  final sb = StringBuffer();
  final runAt = <int>[];
  for (var ri = 0; ri < src.runs.length; ri++) {
    final r = src.runs[ri];
    if (r.image != null) {
      sb.write('\uFFFC');
      runAt.add(ri);
    } else {
      sb.write(r.pageBreak || r.toc != null || r.fn != null || r.cm != null || r.idx != null || r.idxl != null ? '\uFFFC' : DocLayout.shown(r));
      for (var k = 0; k < r.text.length; k++) {
        runAt.add(ri);
      }
    }
  }
  final plain = sb.toString();
  final flow = lp.flow;
  final metrics = flow == null ? lp.tp.computeLineMetrics() : null;
  final starts = metrics == null
      ? null
      : [
          for (final lm in metrics)
            lp.tp.getPositionForOffset(Offset(lm.left - 1000, lm.baseline - 1)).offset.clamp(0, plain.length).toInt(),
        ];
  for (var j = fromLine; j < toLine; j++) {
    final TextPainter tp;
    final int a0, b0;
    final double dx, top, baseline;
    if (flow != null) {
      final l = flow[j];
      tp = l.tp;
      a0 = l.start;
      b0 = l.end;
      dx = l.dx;
      top = l.top;
      final m = tp.computeLineMetrics();
      baseline = m.isEmpty ? 0 : m.first.baseline;
    } else {
      tp = lp.tp;
      a0 = starts![j];
      b0 = j + 1 < starts.length ? starts[j + 1] : plain.length;
      dx = 0;
      top = 0;
      baseline = metrics![j].baseline;
    }
    final base = flow != null ? a0 : 0; // Versatz zwischen Absatz- und Painter-Offsets
    var i = a0;
    while (i < b0) {
      final ch = plain[i];
      if (ch == ' ' || ch == '\uFFFC' || ch == '\n') {
        i++;
        continue;
      }
      // Wortstück: gleiche Schrift, keine Leerzeichen
      final ri = runAt[i];
      var e = i + 1;
      while (e < b0 && plain[e] != ' ' && plain[e] != '\uFFFC' && runAt[e] == ri) {
        e++;
      }
      final r = src.runs[ri];
      final boxes = tp.getBoxesForSelection(TextSelection(baseOffset: i - base, extentOffset: e - base));
      if (boxes.isNotEmpty) {
        final size = (r.size ?? DocDefaults.headerSizes[src.header] ?? DocDefaults.fontSize) * DocLayout.scriptScale(r);
        words.add(
          PlacedText(plain.substring(i, e), dx + boxes.first.left, top + baseline, r, size, r.bold || src.header != null),
        );
      }
      i = e;
    }
    // Nummern der Fußnotenmarken in dieser Zeile
    if (flow == null) {
      final boxes = lp.tp.inlinePlaceholderBoxes ?? const <TextBox>[];
      for (var k = 0; k < lp.fnRefs.length && k < lp.fnNos.length; k++) {
        final r0 = lp.fnRefs[k];
        if (r0.offset < a0 || r0.offset >= b0 || r0.place >= boxes.length) continue;
        words.add(PlacedText('${lp.fnNos[k]}', dx + boxes[r0.place].left, top + baseline - 4, DocRun(''), fnMarkSize, false));
      }
    }
    // Linien über die ganze Strecke eines Laufs in dieser Zeile
    var k = a0;
    while (k < b0) {
      final ri = runAt[k];
      var e = k + 1;
      while (e < b0 && runAt[e] == ri) {
        e++;
      }
      final r = src.runs[ri];
      if (r.bg != null && r.image == null && !r.pageBreak) {
        final fb = tp.getBoxesForSelection(TextSelection(baseOffset: k - base, extentOffset: e - base));
        for (final b in fb) {
          decos.add(PlacedDeco(dx + b.left, dx + b.right, top + b.top, b.bottom - b.top, r.bg, fill: true));
        }
      }
      if ((r.underline || r.strike) && r.image == null) {
        var te = e;
        while (te > k && plain[te - 1] == ' ') {
          te--;
        }
        if (te > k) {
          final boxes = tp.getBoxesForSelection(TextSelection(baseOffset: k - base, extentOffset: te - base));
          if (boxes.isNotEmpty) {
            final x1 = dx + boxes.first.left, x2 = dx + boxes.last.right;
            final size = (r.size ?? DocDefaults.headerSizes[src.header] ?? DocDefaults.fontSize) * DocLayout.scriptScale(r);
            if (r.underline) decos.add(PlacedDeco(x1, x2, top + baseline + size * 0.12, size * 0.06, r.color));
            if (r.strike) decos.add(PlacedDeco(x1, x2, top + baseline - size * 0.3, size * 0.06, r.color));
          }
        }
      }
      k = e;
    }
  }
  return (words: words, decos: decos);
}

/// Grundlinie der Zeile [j] in Absatzkoordinaten.
double lineBaseline(LaidPara lp, int j) {
  final f = lp.flow;
  if (f != null) {
    final m = f[j].tp.computeLineMetrics();
    return f[j].top + (m.isEmpty ? 0 : m.first.baseline);
  }
  final m = lp.tp.computeLineMetrics();
  return j < m.length ? m[j].baseline : 0;
}


/// Zeilengenaues Seitenlayout eines Dokuments (A4, Punkt-Einheiten).
///
/// Dieselben Zahlen sollen später Editor, PDF und Word nutzen.
class DocLayout {
  DocLayout._(
    this.doc,
    this.paras,
    this.starts,
    this.pages,
    this.partsByPara,
    this._tops,
    this._bottoms,
    this._freeByOffset,
    this._cache,
  );

  double get pageW => doc.pageW;
  double get pageH => doc.pageH;
  static const ptPerCm = 28.3465;
  static const lineHeight = 1.15;
  static const headerDist = 1.25 * ptPerCm;
  static const spaceAfter = 6.0;
  static const _listPad = 0.63 * ptPerCm;

  final FederDoc doc;
  final List<LaidPara> paras;
  final List<int> starts; // Dokument-Offset des Absatzanfangs
  final List<PageLayout> pages;
  final Map<int, List<PagePart>> partsByPara;
  final List<double> _tops, _bottoms; // [erste Seite, übrige Seiten]
  final Map<int, (int, PlacedImage)> _freeByOffset;
  final DocLayoutCache? _cache;
  final _hfCache = <String, HfLayout>{};

  double get left => doc.margins.left * ptPerCm;
  double get contentW => pageW - (doc.margins.left + doc.margins.right) * ptPerCm;

  int get columns => doc.columns.clamp(1, 3);
  double get columnGap => doc.colGap * ptPerCm;
  double get columnW => (contentW - columnGap * (columns - 1)) / columns;

  /// Oberkante / Unterkante des Textbereichs auf Seite [page] (pt).
  double topOf(int page) => page == 0 ? _tops[0] : _tops[1];
  double bottomOf(int page) => page == 0 ? _bottoms[0] : _bottoms[1];

  /// Länge des Dokuments in Zeichen inkl. Absatzenden.
  int get docLength => starts.last + paras.last.length + 1;

  static const _sup = {
    '0': '⁰', '1': '¹', '2': '²', '3': '³', '4': '⁴', '5': '⁵', '6': '⁶', '7': '⁷', '8': '⁸', '9': '⁹',
    '+': '⁺', '-': '⁻', '=': '⁼', '(': '⁽', ')': '⁾', 'n': 'ⁿ', 'i': 'ⁱ', ' ': ' ',
  };
  static const _subs = {
    '0': '₀', '1': '₁', '2': '₂', '3': '₃', '4': '₄', '5': '₅', '6': '₆', '7': '₇', '8': '₈', '9': '₉',
    '+': '₊', '-': '₋', '=': '₌', '(': '₍', ')': '₎', 'a': 'ₐ', 'e': 'ₑ', 'o': 'ₒ', 'x': 'ₓ', ' ': ' ',
  };

  /// Hoch-/tiefgestellter Text: Zeichen mit eigenem Unicode-Zeichen (Ziffern, + − = ( ) …)
  /// werden ersetzt (gleiche Länge, Cursor bleibt stimmig); alles andere wird nur verkleinert.
  static String? _scriptMapped(DocRun r) {
    final m = r.script == 'sub' ? _subs : (r.script == 'super' ? _sup : null);
    if (m == null || r.text.isEmpty) return null;
    final b = StringBuffer();
    for (final ch in r.text.split('')) {
      final x = m[ch];
      if (x == null) return null;
      b.write(x);
    }
    return b.toString();
  }

  /// Angezeigter Text eines Laufs (gleiche Länge wie [DocRun.text]).
  static String shown(DocRun r) {
    if (r.pageBreak || r.toc != null || r.fn != null || r.cm != null || r.idx != null || r.idxl != null) return '\u200B';
    if (r.script == null) return r.text;
    return _scriptMapped(r) ?? r.text;
  }

  /// Schriftgrößenfaktor für hoch-/tiefgestellten Text ohne eigenes Unicode-Zeichen.
  static double scriptScale(DocRun r) => r.script != null && _scriptMapped(r) == null ? 0.62 : 1.0;

  static TextStyle _style(DocRun r, DocPara p) {
    final hs = p.header != null ? DocDefaults.headerSizes[p.header] : null;
    return TextStyle(
      backgroundColor: r.bg == null ? null : Color(r.bg!),
      fontFamily: r.font ?? DocDefaults.defaultFont,
      fontSize: (r.size ?? hs ?? DocDefaults.fontSize) * scriptScale(r),
      fontWeight: (r.bold || hs != null) ? FontWeight.bold : FontWeight.normal,
      fontStyle: r.italic ? FontStyle.italic : FontStyle.normal,
      height: p.lineHeight ?? lineHeight,
      // Änderungsverfolgung: Gelöschtes rot durchgestrichen, Eingefügtes blau unterstrichen.
      color: Color(r.del != null ? 0xFFB3261E : (r.ins != null ? 0xFF1A5FB4 : r.color ?? 0xFF000000)),
      decoration: TextDecoration.combine([
        if (r.underline || r.ins != null) TextDecoration.underline,
        if (r.strike || r.del != null) TextDecoration.lineThrough,
      ]),
    );
  }

  static bool _blank(List<dynamic> delta) {
    for (final op in delta) {
      if (op is! Map) continue;
      final ins = op['insert'];
      if (ins is Map) return false;
      if (ins is String && ins.trim().isNotEmpty) return false;
    }
    return true;
  }

  static final _dateRe = RegExp(r'\{tagesdatum\}', caseSensitive: false);

  static bool _hasTokens(List<dynamic> delta) {
    for (final op in delta) {
      if (op is Map && op['insert'] is String) {
        final t = op['insert'] as String;
        if (t.contains('{Seite') || _dateRe.hasMatch(t)) return true;
      }
    }
    return false;
  }

  static LaidPara _laid(
    DocPara p,
    double x,
    String? marker,
    double contentW,
    Map<String, DocImage> images,
    DocLayoutCache? cache,
    Set<String>? used,
  ) {
    final key = StringBuffer()
      ..write('${p.align}|${p.header}|${p.list}|${p.indent}|${p.lineHeight}|$marker|${contentW.toStringAsFixed(2)}#');
    for (final r in p.runs) {
      key.write(
        '${r.text}\u0001${r.bold ? 1 : 0}${r.italic ? 1 : 0}${r.underline ? 1 : 0}${r.strike ? 1 : 0}'
        '${r.size}\u0001${r.font}\u0001${r.color}\u0001${r.script}\u0001${r.bg}\u0001${r.pageBreak ? 1 : 0}${r.toc}\u0001${r.fn}\u0001${r.cm}\u0001${r.idx}\u0001${r.idxl}',
      );
      final id = r.image;
      if (id != null) {
        final im = images[id];
        key.write('\u0004$id:${im?.wPt}:${im?.hPt}:${im?.mode}:${im?.rot}');
      }
      if (r.row != null) key.write('\u0005${r.row}');
      key.write('\u0002');
    }
    final k = key.toString();
    used?.add(k);
    var lp = cache?[k];
    if (lp == null) {
      lp = _layoutPara(p, x, marker, contentW, images);
      cache?[k] = lp;
    }
    return lp;
  }

  HfLayout _hfLayout(List<dynamic> delta, int pageNo, int total) {
    if (_blank(delta)) return HfLayout(const [], const [], 0);
    final d = [
      for (final op in delta)
        if (op is Map && op['insert'] is String)
          {...op, 'insert': (op['insert'] as String).replaceAll('{Seite}', '$pageNo').replaceAll('{Seiten}', '$total').replaceAll(_dateRe, todayText())}
        else
          op,
    ];
    // Die Zeile wird wie eine eigene Seite gesetzt (gleiche Technik wie der Text:
    // Umfluss um Bilder, Ausrichtung, Blocksatz); oben und unten ohne Rand.
    final mini = FederDoc(
      delta: d,
      margins: DocMargins(top: 0, bottom: 0, left: doc.margins.left, right: doc.margins.right),
      images: doc.images,
    );
    final nl = DocLayout.build(mini, cache: _cache, paraGap: 0);
    final page = nl.pages.first;
    final firstPart = <int, PagePart>{};
    var h = 0.0;
    for (final part in page.parts) {
      firstPart.putIfAbsent(part.para, () => part);
      h = math.max(h, part.y + part.height);
    }
    final out = <LaidPara>[];
    final ys = <double>[];
    for (var i = 0; i < nl.paras.length; i++) {
      final part = firstPart[i];
      if (part == null) continue;
      out.add(nl.paras[i]);
      ys.add(part.y - part.paintOffset);
    }
    for (final f in page.free) {
      final meta = doc.images[f.id];
      if (meta != null && meta.wrapsText) h = math.max(h, _rotBounds(f.rect, f.rot).bottom);
    }
    return HfLayout(out, ys, h, free: page.free);
  }

  HfLayout _hfFor(bool footer, int page) {
    final first = doc.firstDiff && page == 0;
    final delta = footer
        ? (first ? doc.footerFirst : doc.footer)
        : (first ? doc.headerFirst : doc.header);
    final tok = _hasTokens(delta);
    final key = '${footer ? 'f' : 'h'}${first ? 1 : 0}|${tok ? '${page + 1}/${pages.length}' : '-'}';
    return _hfCache[key] ??= _hfLayout(delta, page + 1, pages.length);
  }

  List<DocPara> _dparas = const [];
  List<LaidPara> _normal = const [];

  /// Setzt das Layout neu. Mit [reuse] (nur zulässig, wenn sich Text und
  /// Absatzformate nicht geändert haben, z. B. beim Verschieben eines freien
  /// Bildes) werden die gesetzten Absätze übernommen: sehr viel schneller.
  static DocLayout build(FederDoc doc, {DocLayoutCache? cache, DocLayout? reuse, double paraGap = spaceAfter}) {
    // Höhe der Tabellen-Objekte ergibt sich aus ihrem Inhalt
    for (final im in doc.images.values) {
      if (im.rows != null) im.hPt = objTable(im).height;
    }
    final m = doc.margins;
    final contentW = doc.pageW - (m.left + m.right) * ptPerCm;
    final dparas = reuse?._dparas ?? parseDelta(doc.delta);
    // Zeilen-Zwischenspeicher für Umfluss: bleibt beim schnellen Neusetzen
    // (Bild verschieben) erhalten, solange dieselben Absatzobjekte benutzt werden
    final flowCache = reuse?._flowCache ?? Map<DocPara, Map<String, _Fl>>.identity();
    if (flowCache.length > 4000) flowCache.clear();
    if (dparas.isEmpty) dparas.add(DocPara());

    // Kopf-/Fußzeilen vermessen (Seite 1 und übrige Seiten)
    final probe = DocLayout._(doc, const [], const [], const [], const {}, const [0, 0], const [0, 0], const {}, cache);
    HfLayout hdr(bool first) => probe._hfLayout(
      first && doc.firstDiff ? doc.headerFirst : doc.header,
      1,
      1,
    );
    HfLayout ftr(bool first) => probe._hfLayout(
      first && doc.firstDiff ? doc.footerFirst : doc.footer,
      1,
      1,
    );
    double top(HfLayout h) {
      final base = m.top * ptPerCm;
      return h.height > 0 ? math.max(base, headerDist + h.height + 8) : base;
    }

    double bottom(HfLayout h) {
      final base = m.bottom * ptPerCm;
      return doc.pageH - (h.height > 0 ? math.max(base, headerDist + h.height + 8) : base);
    }

    final tops = [top(hdr(true)), top(hdr(false))];
    final bottoms = [bottom(ftr(true)), bottom(ftr(false))];

    final laid = <LaidPara>[];
    final starts = <int>[];
    if (reuse != null) {
      laid.addAll(reuse._normal);
      starts.addAll(reuse.starts);
    } else {
      final used = <String>{};
      final counters = <int, int>{};
      var off = 0;
      final nCols = doc.columns.clamp(1, 3);
      final colWidth = (contentW - doc.colGap * ptPerCm * (nCols - 1)) / nCols;
      for (var i = 0; i < dparas.length; i++) {
        final p = dparas[i];
        final paraW = nCols > 1 && i >= doc.colSpan ? colWidth : contentW;
        final indentPt = p.indent * DocDefaults.indentCm * ptPerCm;
        final isList = p.list != null;
        final x = indentPt + (isList ? _listPad : 0);
        String? marker;
        if (isList) {
          if (p.list == 'ordered') {
            final n = (counters[p.indent] ?? 0) + 1;
            counters[p.indent] = n;
            counters.removeWhere((k, _) => k > p.indent);
            marker = '$n.';
          } else {
            counters.clear();
            marker = switch (p.list) {
              'checked' => '☑',
              'unchecked' => '☐',
              _ => '•',
            };
          }
        } else {
          counters.clear();
        }
        final lp = _laid(p, x, marker, paraW, doc.images, cache, used);
        laid.add(lp);
        starts.add(off);
        off += lp.length + 1;
      }
      if (cache != null && cache.length > used.length * 2 + 64) {
        cache.removeWhere((k, _) => !used.contains(k));
      }
    }
    final normalList = List<LaidPara>.of(laid);

    double topOf(int page) => page == 0 ? tops[0] : tops[1];
    double botOf(int page) => page == 0 ? bottoms[0] : bottoms[1];

    // Fußnoten in Dokumentreihenfolge nummerieren (die Absätze selbst sind zwischengespeichert).
    var fnCount = 0;
    for (final lp in laid) {
      lp.fnNos = lp.fnRefs.isEmpty ? const [] : [for (var k = 0; k < lp.fnRefs.length; k++) ++fnCount];
    }
    // Gesetzte Fußnoten (nur für Absätze mit Marken), erst bei Bedarf
    final noteLaid = <int, List<LaidPara>>{};
    final nCols = doc.columns.clamp(1, 3);
    final gapPt = doc.colGap * ptPerCm;
    final colWidth = (contentW - gapPt * (nCols - 1)) / nCols;
    bool inCols(int i) => nCols > 1 && i >= doc.colSpan;
    double widthOf(int i) => inCols(i) ? colWidth : contentW;
    List<LaidPara> notesOf(int i) => noteLaid[i] ??= [
      for (var k = 0; k < laid[i].fnRefs.length; k++) notePara(laid[i].fnNos[k], laid[i].fnRefs[k].text, widthOf(i)),
    ];

    final pages = <PageLayout>[PageLayout()];
    final byPara = <int, List<PagePart>>{};
    void add(PagePart part) {
      pages.last.parts.add(part);
      (byPara[part.para] ??= []).add(part);
    }

    var y = 0.0;
    final leftX = m.left * ptPerCm;

    // Umfluss: Hindernisse (Bilder mit Umfluss) je Seite und Absatz
    final obstacles = <int, Map<int, List<_Obst>>>{};
    final wrapPlaced = <String, (int, Rect)>{};

    bool hasWrap(LaidPara lp) {
      for (final im in lp.images) {
        if (im.free && (doc.images[im.id]?.wrapsText ?? false)) return true;
      }
      return false;
    }

    void register(int i, int pg, double absTop) {
      for (final mm in obstacles.values) {
        mm.remove(i);
      }
      final list = <_Obst>[];
      for (final im in laid[i].images) {
        if (!im.free) continue;
        final meta = doc.images[im.id];
        if (meta == null || !meta.wrapsText) continue;
        final px = (meta.hrel == 'page' ? 0.0 : leftX) + meta.x;
        final py = switch (meta.vrel) {
          'page' => meta.y,
          'margin' => topOf(pg) + meta.y,
          _ => absTop + meta.y,
        };
        final base = Rect.fromLTWH(px, py, meta.wPt, meta.hPt);
        wrapPlaced['$i|${im.offset}'] = (pg, base);
        final r = _rotBounds(base, meta.rot).inflate(8);
        if (meta.mode == 'tb') {
          list.add(_Obst(Rect.fromLTRB(0, r.top, doc.pageW, r.bottom)));
        } else if (meta.rot % 90 != 0) {
          list.add(_Obst(r, _corners(base, meta.rot)));
        } else {
          list.add(_Obst(r));
        }
      }
      // Ragt ein Bild über den Seitenrand hinaus, wirkt es auch auf den Folgeseiten
      for (var k = 0; k < 6; k++) {
        final shifted = [for (final r in list) r.shift(-doc.pageH * k)];
        final hit = [
          for (final r in shifted)
            if (r.rect.bottom > 0 && r.rect.top < doc.pageH) r,
        ];
        if (hit.isNotEmpty) (obstacles[pg + k] ??= {})[i] = hit;
      }
    }

    void flowPara(int i) {
      final p = dparas[i];
      final normal = laid[i];
      final x = normal.x;
      final avail = math.max(40.0, contentW - x);
      final originX = leftX + x;
      final anchored = hasWrap(normal);
      final total = normal.length;
      final sb = StringBuffer();
      for (final r in p.runs) {
        sb.write(r.image != null ? '\uFFFC' : r.text);
      }
      final plain = sb.toString();
      // So viele Zeichen passen höchstens in eine Zeile (kleinste Schrift, schmale Zeichen)
      var minSz = double.infinity;
      for (final r in p.runs) {
        if (r.image == null) minSz = math.min(minSz, _style(r, p).fontSize ?? DocDefaults.fontSize);
      }
      if (!minSz.isFinite) minSz = DocDefaults.fontSize;
      final sliceLen = math.min(500, (avail / (minSz * 0.22)).ceil() + 16);
      final fcache = flowCache[p] ??= <String, _Fl>{};
      final flows = <FlowLine>[];
      final tops = <double>[];
      final hs = <double>[];
      final inlineImgs = <InlineImg>[];
      var pos = 0;
      var acc = 0.0;
      var partStart = 0;
      var partAcc = 0.0;
      var partTop = y;
      var registered = false;
      var ignoreObs = false;

      void emitPart() {
        final pg = pages.length - 1;
        add(
          PagePart(
            para: i,
            firstLine: partStart,
            endLine: flows.length,
            y: topOf(pg) + partTop,
            height: y - partTop,
            paintOffset: partAcc,
            page: pg,
            width: contentW,
          ),
        );
      }

      while (true) {
        final pg = pages.length - 1;
        if (anchored && !registered) {
          register(i, pg, topOf(pg) + y);
          registered = true;
        }
        final obs = ignoreObs
            ? const <_Obst>[]
            : <_Obst>[for (final l in obstacles[pg]?.values ?? const <List<_Obst>>[]) ...l];
        final to = math.min(total, pos + sliceLen);
        final probe = _flowLayout(p, doc.images, pos, to, avail, avail, fcache);
        var h = probe.h;
        var gap = 0.0;
        var segs = <(double, double)>[(originX, originX + avail)];
        for (var it = 0; it < 80; it++) {
          final r = _segments(obs, originX, originX + avail, topOf(pg) + y + gap, h);
          if (r.skip != null) {
            gap = r.skip! - (topOf(pg) + y);
            continue;
          }
          segs = r.segs;
          break;
        }
        // Zeile auf alle freien Streifen verteilen (links, dann rechts vom Bild)
        final row = <({int start, int end, TextPainter tp, double l, double w, double h, List<(String, int, bool)> refs})>[];
        var p2 = pos;
        var rowH = 0.0;
        for (final sg in segs) {
          final w = sg.$2 - sg.$1;
          final to2 = math.min(total, p2 + sliceLen);
          final fl = (segs.length == 1 && p2 == pos && (w - avail).abs() < 0.01)
              ? probe
              : _flowLayout(p, doc.images, p2, to2, w, avail, fcache);
          var end = total;
          if (total > 0) {
            final sliceLen = to2 - p2;
            final rel = fl.tp.getLineBoundary(const TextPosition(offset: 0)).end;
            if (to2 >= total && rel >= sliceLen) {
              end = total;
            } else {
              var e = math.max(1, rel);
              while (p2 + e < to2 && plain[p2 + e] == ' ') {
                e++;
              }
              end = math.min(total, p2 + e);
            }
          }
          row.add((start: p2, end: end, tp: fl.tp, l: sg.$1, w: w, h: fl.h, refs: fl.refs));
          rowH = math.max(rowH, fl.h);
          p2 = end;
          if (p2 >= total) break;
        }
        h = rowH;
        final contentH = botOf(pg) - topOf(pg);
        if (y + gap + h > contentH + 0.01 && (y > 0 || gap > 0)) {
          if (y == 0 && !ignoreObs) {
            // Hindernis füllt die ganze Seite: ohne Hindernis setzen
            ignoreObs = true;
            continue;
          }
          if (flows.length > partStart) emitPart();
          pages.add(PageLayout());
          y = 0;
          partStart = flows.length;
          partAcc = acc;
          partTop = 0;
          if (flows.isEmpty) registered = false;
          ignoreObs = false;
          continue;
        }
        if (flows.length == partStart) {
          partTop = y + gap;
        } else if (gap > 0) {
          hs[hs.length - 1] += gap;
          acc += gap;
        }
        for (var q = 0; q < row.length; q++) {
          final rw = row[q];
          flows.add(FlowLine(rw.start, rw.end, rw.tp, rw.l - originX, rw.w, acc, rw.h));
          tops.add(acc);
          hs.add(q == row.length - 1 ? rowH : 0.0);
          final boxes = rw.tp.inlinePlaceholderBoxes ?? const <TextBox>[];
          for (var k = 0; k < rw.refs.length; k++) {
            final r = rw.refs[k];
            if (r.$2 >= rw.end) break;
            if (r.$3) continue;
            final rect = k < boxes.length ? _inlineRect(boxes[k].toRect(), doc.images[r.$1], avail).shift(Offset(rw.l - originX, acc)) : Rect.zero;
            inlineImgs.add(InlineImg(r.$1, r.$2, rect, false));
          }
        }
        acc += rowH;
        y += gap + rowH;
        pos = p2;
        if (pos >= total) break;
      }
      emitPart();
      y += paraGap;
      laid[i] = LaidPara(
        _dummy,
        x,
        normal.marker,
        normal.markerX,
        tops,
        hs,
        total,
        [...normal.images.where((e) => e.free), ...inlineImgs],
        flow: flows,
        src: p,
      );
    }

    // Spalten: aktuelle Spalte, ihre Oberkante und die Höhe ihrer Fußnoten
    var col = 0;
    var colTop = 0.0;
    var colNoteH = 0.0;
    void newPage() {
      pages.add(PageLayout());
      y = 0;
      col = 0;
      colTop = 0;
      colNoteH = 0;
    }

    for (var i = 0; i < laid.length; i++) {
      if (i > 0 && dparas[i - 1].hasBreak) newPage();
      if (nCols > 1 && i == doc.colSpan) {
        colTop = y;
        colNoteH = 0;
      }
      final lp = laid[i];
      final w = widthOf(i);
      double dx() => inCols(i) ? col * (colWidth + gapPt) : 0;
      // Mit Spalten läuft Text nicht um Bilder.
      var needFlow = nCols == 1 && lp.table == null && hasWrap(lp);
      if (nCols == 1 && !needFlow && lp.table == null) {
        final obs = obstacles[pages.length - 1];
        if (obs != null) {
          final absY = topOf(pages.length - 1) + y;
          final hh = lp.height;
          for (final list in obs.values) {
            for (final r in list) {
              if (r.rect.bottom > absY && r.rect.top < absY + hh) needFlow = true;
            }
          }
        }
      }
      if (needFlow) {
        flowPara(i);
        continue;
      }
      var start = 0;
      var partTop = y;
      // Fußnoten je Zeile dieses Absatzes (Index in lp.fnRefs)
      Map<int, List<int>>? noteLines;
      if (lp.fnRefs.isNotEmpty && lp.table == null) {
        noteLines = {};
        for (var k = 0; k < lp.fnRefs.length; k++) {
          (noteLines[lp.lineOfOffset(lp.fnRefs[k].offset)] ??= []).add(k);
        }
      }
      for (var j = 0; j < lp.lineHeights.length; j++) {
        final h = lp.lineHeights[j];
        var pg = pages.length - 1;
        final contentH = botOf(pg) - topOf(pg);
        final nk = noteLines?[j];
        var exH = 0.0;
        if (nk != null) {
          for (final k in nk) {
            exH += notesOf(i)[k].height;
          }
        }
        final used = colNoteH;
        final need = exH + (used == 0 && exH > 0 ? fnSep : 0);
        if (y + h + used + need > contentH + 0.01 && y > (inCols(i) ? colTop : 0)) {
          if (j > start) {
            add(
              PagePart(
                para: i,
                firstLine: start,
                endLine: j,
                y: topOf(pg) + partTop,
                height: y - partTop,
                paintOffset: lp.lineTops[start],
                page: pg,
                dx: dx(),
                width: w,
              ),
            );
          }
          if (inCols(i) && col < nCols - 1) {
            col++;
            y = colTop;
            colNoteH = 0;
          } else {
            newPage();
          }
          partTop = y;
          start = j;
          pg = pages.length - 1;
        }
        if (nk != null) {
          final pl = pages[pg];
          if (colNoteH == 0) colNoteH = fnSep;
          for (final k in nk) {
            final nl = notesOf(i)[k];
            pl.notes.add(FnNote(lp.fnNos[k], nl, dx()));
            colNoteH += nl.height;
          }
          pl.noteH = math.max(pl.noteH, colNoteH);
        }
        y += h;
      }
      final pg = pages.length - 1;
      add(
        PagePart(
          para: i,
          firstLine: start,
          endLine: lp.lineHeights.length,
          y: topOf(pg) + partTop,
          height: y - partTop,
          paintOffset: lp.lineTops[start],
          page: pg,
          dx: dx(),
          width: w,
        ),
      );
      final nxt = i + 1 < laid.length ? laid[i + 1].table : null;
      y += (lp.table != null && nxt != null && nxt.tableId == lp.table!.tableId) ? 0 : paraGap;
    }

    // Frei platzierte Bilder den Seiten zuordnen
    final freeByOffset = <int, (int, PlacedImage)>{};
    final left = m.left * ptPerCm;
    for (var i = 0; i < laid.length; i++) {
      for (final im in laid[i].images) {
        if (!im.free) continue;
        final meta = doc.images[im.id];
        final parts = byPara[i];
        if (meta == null || parts == null || parts.isEmpty) continue;
        final part = parts.first;
        var pg = part.page;
        final px = (meta.hrel == 'page' ? 0.0 : left) + meta.x;
        final py = switch (meta.vrel) {
          'page' => meta.y,
          'margin' => topOf(pg) + meta.y,
          _ => part.y + meta.y,
        };
        var rect = Rect.fromLTWH(px, py, meta.wPt, meta.hPt);
        final wp = meta.wrapsText ? wrapPlaced['$i|${im.offset}'] : null;
        if (wp != null) {
          pg = wp.$1;
          rect = wp.$2;
        }
        final placed = PlacedImage(
          im.id,
          rect,
          meta.rot,
          starts[i] + im.offset,
          inline: false,
        );
        pages[pg].free.add(placed);
        freeByOffset[placed.docOffset] = (pg, placed);
        // Ragt das Bild in die nächste(n) Seite(n), dort ebenfalls zeichnen
        for (var k = 1; k < 4 && pg + k < pages.length; k++) {
          final r2 = _rotBounds(rect, meta.rot).shift(Offset(0, -doc.pageH * k));
          if (r2.bottom <= 0 || r2.top >= doc.pageH) continue;
          pages[pg + k].free.add(
            PlacedImage(im.id, rect.shift(Offset(0, -doc.pageH * k)), meta.rot, placed.docOffset, inline: false),
          );
        }
      }
    }
    final result = DocLayout._(doc, laid, starts, pages, byPara, tops, bottoms, freeByOffset, cache);
    result._dparas = dparas;
    result._flowCache = flowCache;
    result._normal = normalList;
    return result;
  }

  // ------------------------------------------------------------- Umfluss

  Map<DocPara, Map<String, _Fl>> _flowCache = Map<DocPara, Map<String, _Fl>>.identity();

  static TextPainter? _dummyPainter;
  static TextPainter get _dummy =>
      _dummyPainter ??= TextPainter(text: const TextSpan(text: ' '), textDirection: TextDirection.ltr)..layout();

  /// Platz eines Bildes im Text: so groß wie sein gedrehter Umriss, höchstens [avail] breit.
  static Size _inlineBox(DocImage im, double avail) {
    final box = _rotBounds(Rect.fromLTWH(0, 0, im.wPt, im.hPt), im.rot).size;
    return box.width <= avail ? box : box * (avail / box.width);
  }

  /// Das ungedrehte Bild mittig in seinem Platz [box] (gedreht wird beim Zeichnen).
  static Rect _inlineRect(Rect box, DocImage? im, double avail) {
    if (im == null || box == Rect.zero) return box;
    final full = _rotBounds(Rect.fromLTWH(0, 0, im.wPt, im.hPt), im.rot).width;
    final k = full <= avail ? 1.0 : avail / full;
    return Rect.fromCenter(center: box.center, width: im.wPt * k, height: im.hPt * k);
  }

  static Rect _rotBounds(Rect r, double rot) {
    if (rot == 0) return r;
    final a = rot * math.pi / 180;
    final c = r.center;
    var minX = double.infinity, minY = double.infinity, maxX = -double.infinity, maxY = -double.infinity;
    for (final q in [r.topLeft, r.topRight, r.bottomLeft, r.bottomRight]) {
      final d = q - c;
      final x = c.dx + d.dx * math.cos(a) - d.dy * math.sin(a);
      final y = c.dy + d.dx * math.sin(a) + d.dy * math.cos(a);
      minX = math.min(minX, x);
      maxX = math.max(maxX, x);
      minY = math.min(minY, y);
      maxY = math.max(maxY, y);
    }
    return Rect.fromLTRB(minX, minY, maxX, maxY);
  }

  /// Freie Streifen der Zeile [yTop, yTop+h] zwischen [x0, x1], von links nach
  /// rechts; ist keiner breit genug, steht in `skip` die Höhe, bis zu der man
  /// springt.
  static ({List<(double, double)> segs, double? skip}) _segments(
    List<_Obst> obs,
    double x0,
    double x1,
    double yTop,
    double h,
  ) {
    var free = <(double, double)>[(x0, x1)];
    double? nextBottom;
    var tight = false;
    for (final o in obs) {
      if (o.rect.bottom <= yTop || o.rect.top >= yTop + h) continue;
      var ol = o.rect.left, or = o.rect.right;
      final q = o.quad;
      if (q != null) {
        final sp = _quadSpan(q, yTop - 8, yTop + h + 8);
        if (sp == null) continue;
        ol = sp.$1 - 8;
        or = sp.$2 + 8;
        tight = true;
      }
      if (nextBottom == null || o.rect.bottom < nextBottom) nextBottom = o.rect.bottom;
      final nf = <(double, double)>[];
      for (final (a, b) in free) {
        if (or <= a || ol >= b) {
          nf.add((a, b));
          continue;
        }
        if (ol > a) nf.add((a, ol));
        if (or < b) nf.add((or, b));
      }
      free = nf;
    }
    // Sehr schmale Streifen werden nicht gefüllt (nur ein Wort je Zeile): ab ca. 2 cm
    final minW = math.min(math.max(60.0, (x1 - x0) * 0.12), (x1 - x0) * 0.5);
    final ok = [
      for (final f in free)
        if (f.$2 - f.$1 >= minW) f,
    ]..sort((p, q) => p.$1.compareTo(q.$1));
    if (ok.isNotEmpty) return (segs: ok, skip: null);
    return (segs: const [], skip: tight ? yTop + h : (nextBottom ?? yTop + h));
  }

  /// Ecken eines um seine Mitte gedrehten Rechtecks.
  static List<Offset> _corners(Rect r, double rot) {
    final a = rot * math.pi / 180;
    final c = r.center;
    return [
      for (final q in [r.topLeft, r.topRight, r.bottomRight, r.bottomLeft])
        Offset(
          c.dx + (q.dx - c.dx) * math.cos(a) - (q.dy - c.dy) * math.sin(a),
          c.dy + (q.dx - c.dx) * math.sin(a) + (q.dy - c.dy) * math.cos(a),
        ),
    ];
  }

  /// Waagerechte Ausdehnung des (konvexen) Vierecks im Streifen [y0, y1].
  static (double, double)? _quadSpan(List<Offset> quad, double y0, double y1) {
    List<Offset> clip(List<Offset> poly, bool keepBelow, double y) {
      final out = <Offset>[];
      for (var i = 0; i < poly.length; i++) {
        final a = poly[i], b = poly[(i + 1) % poly.length];
        final ain = keepBelow ? a.dy >= y : a.dy <= y;
        final bin = keepBelow ? b.dy >= y : b.dy <= y;
        if (ain) out.add(a);
        if (ain != bin) {
          final t = (y - a.dy) / (b.dy - a.dy);
          out.add(Offset(a.dx + (b.dx - a.dx) * t, y));
        }
      }
      return out;
    }

    var pts = clip(quad, true, y0);
    if (pts.isEmpty) return null;
    pts = clip(pts, false, y1);
    if (pts.isEmpty) return null;
    var lo = double.infinity, hi = -double.infinity;
    for (final p in pts) {
      lo = math.min(lo, p.dx);
      hi = math.max(hi, p.dx);
    }
    return (lo, hi);
  }

  /// Teilabsatz [from, to) in Breite [w] setzen (für zeilenweisen Umbruch).
  static _Fl _flowLayout(
    DocPara p,
    Map<String, DocImage> images,
    int from,
    int to,
    double w,
    double availFull,
    Map<String, _Fl> cache,
  ) {
    final key = '$from|$to|${w.toStringAsFixed(2)}|${availFull.toStringAsFixed(1)}';
    final hit = cache[key];
    if (hit != null) return hit;
    final spans = <InlineSpan>[];
    final dims = <PlaceholderDimensions>[];
    final refs = <(String, int, bool)>[];
    var pos = 0;
    for (final r in p.runs) {
      final id = r.image;
      if (id != null) {
        if (pos >= from && pos < to) {
          final im = images[id];
          final free = im == null || im.isFree;
          var iw = 0.0, ih = 0.0;
          if (!free) {
            final box = _inlineBox(im, availFull);
            iw = box.width;
            ih = box.height;
          }
          spans.add(const WidgetSpan(child: SizedBox.shrink(), alignment: PlaceholderAlignment.bottom));
          dims.add(PlaceholderDimensions(size: Size(iw, ih), alignment: PlaceholderAlignment.bottom));
          refs.add((id, pos, free));
        }
        pos += 1;
      } else {
        final a = math.max(from, pos), b = math.min(to, pos + r.text.length);
        if (b > a) spans.add(TextSpan(text: shown(r).substring(a - pos, b - pos), style: _style(r, p)));
        pos += r.text.length;
      }
    }
    final tp = TextPainter(
      text: TextSpan(
        style: _style(DocRun(''), p),
        children: spans.isEmpty ? [const TextSpan(text: ' ')] : spans,
      ),
      textAlign: switch (p.align) {
        'center' => TextAlign.center,
        'right' => TextAlign.right,
        // Blocksatz in schmalen Streifen reißt die Wörter auseinander
        'justify' => w < availFull * 0.6 ? TextAlign.left : TextAlign.justify,
        _ => TextAlign.left,
      },
      textDirection: TextDirection.ltr,
    );
    if (dims.isNotEmpty) tp.setPlaceholderDimensions(dims);
    // minWidth = maxWidth: sonst ist der Absatz nur so breit wie sein Text und
    // Zentrieren/Rechtsbündig wirken bei kurzen Zeilen nicht
    tp.layout(minWidth: w, maxWidth: w);
    final lm = tp.computeLineMetrics();
    return cache[key] = (tp: tp, h: lm.isEmpty ? tp.height : lm.first.height, refs: refs);
  }

  static LaidPara _layoutPara(
    DocPara p,
    double x,
    String? marker,
    double contentW,
    Map<String, DocImage> images,
  ) {
    final avail = math.max(40.0, contentW - x);
    final spans = <InlineSpan>[];
    final dims = <PlaceholderDimensions>[];
    final refs = <(String, int, bool)>[];
    final fnRefs = <FnRef>[];
    final cmPlaces = <int>[];
    final cmOffsets = <int>[];
    var length = 0;
    TableLayout? table;
    for (final r in p.runs) {
      final id = r.image;
      if (r.row != null) {
        table = _layoutTable(DocTableRow.parse(r.row!), avail);
        spans.add(const WidgetSpan(child: SizedBox.shrink(), alignment: PlaceholderAlignment.bottom));
        dims.add(PlaceholderDimensions(size: Size(avail, table.height), alignment: PlaceholderAlignment.bottom));
        length += 1;
      } else if (id != null) {
        final im = images[id];
        final free = im == null || im.isFree;
        var w = 0.0, h = 0.0;
        if (!free) {
          final box = _inlineBox(im, avail);
          w = box.width;
          h = box.height;
        }
        spans.add(const WidgetSpan(child: SizedBox.shrink(), alignment: PlaceholderAlignment.bottom));
        dims.add(PlaceholderDimensions(size: Size(w, h), alignment: PlaceholderAlignment.bottom));
        refs.add((id, length, free));
        length += 1;
      } else if (r.toc != null || r.idx != null || r.idxl != null) {
        spans.add(const WidgetSpan(child: SizedBox.shrink(), alignment: PlaceholderAlignment.bottom));
        dims.add(const PlaceholderDimensions(size: Size(0, 1), alignment: PlaceholderAlignment.bottom));
        length += 1;
      } else if (r.cm != null) {
        cmPlaces.add(dims.length);
        cmOffsets.add(length);
        spans.add(const WidgetSpan(child: SizedBox.shrink(), alignment: PlaceholderAlignment.bottom));
        dims.add(const PlaceholderDimensions(size: Size(cmMarkW, 1), alignment: PlaceholderAlignment.bottom));
        length += 1;
      } else if (r.fn != null) {
        // Platz für die hochgestellte Nummer (bis zu zwei Stellen); die Zahl wird beim Malen gesetzt.
        fnRefs.add((offset: length, place: dims.length, text: r.fn!));
        spans.add(const WidgetSpan(child: SizedBox.shrink(), alignment: PlaceholderAlignment.bottom));
        dims.add(const PlaceholderDimensions(size: Size(fnMarkW, 1), alignment: PlaceholderAlignment.bottom));
        length += 1;
      } else if (r.pageBreak) {
        spans.add(const WidgetSpan(child: SizedBox.shrink(), alignment: PlaceholderAlignment.bottom));
        dims.add(PlaceholderDimensions(size: Size(p.isPageBreak ? avail : 0, 14), alignment: PlaceholderAlignment.bottom));
        length += 1;
      } else {
        spans.add(TextSpan(text: shown(r), style: _style(r, p)));
        length += r.text.length;
      }
    }
    final tp = TextPainter(
      text: TextSpan(
        style: _style(DocRun(''), p),
        children: spans.isEmpty ? [const TextSpan(text: ' ')] : spans,
      ),
      textAlign: switch (p.align) {
        'center' => TextAlign.center,
        'right' => TextAlign.right,
        'justify' => TextAlign.justify,
        _ => TextAlign.left,
      },
      textDirection: TextDirection.ltr,
    );
    if (dims.isNotEmpty) tp.setPlaceholderDimensions(dims);
    tp.layout(minWidth: avail, maxWidth: avail);
    final metrics = tp.computeLineMetrics();
    final tops = <double>[];
    final hs = <double>[];
    var acc = 0.0;
    for (final lm in metrics) {
      tops.add(acc);
      hs.add(lm.height);
      acc += lm.height;
    }
    if (tops.isEmpty) {
      tops.add(0);
      hs.add(tp.height);
    }
    final boxes = tp.inlinePlaceholderBoxes ?? const <TextBox>[];
    final imgs = <InlineImg>[];
    for (var k = 0; k < refs.length; k++) {
      final r = refs[k];
      var rect = k < boxes.length ? boxes[k].toRect() : Rect.zero;
      if (!r.$3) rect = _inlineRect(rect, images[r.$1], avail);
      imgs.add(InlineImg(r.$1, r.$2, rect, r.$3));
    }
    final listPad = p.list != null ? _listPad : 0.0;
    final lp = LaidPara(tp, x, marker, x - listPad + 2, tops, hs, length, imgs, src: p);
    lp.table = table;
    lp.fnRefs = fnRefs;
    lp.cmPlaces = cmPlaces;
    lp.cmOffsets = cmOffsets;
    return lp;
  }

  static final _noteCache = <String, LaidPara>{};

  /// Eine Fußnote (Nummer hochgestellt, kleine Schrift) in Breite [w] setzen.
  static LaidPara notePara(int no, String text, double w) {
    final k = '$no|${w.toStringAsFixed(1)}|$text';
    final hit = _noteCache[k];
    if (hit != null) return hit;
    final p = DocPara()
      ..runs.addAll([
        DocRun('$no', size: 9, script: 'super'),
        DocRun(' ${text.replaceAll('\n', ' ')}', size: 9),
      ]);
    if (_noteCache.length > 300) _noteCache.clear();
    return _noteCache[k] = _layoutPara(p, 0, null, w, const {});
  }

  static final _objCache = <String, ObjTable>{};

  /// Tabellen-Objekt in seiner Breite setzen (zwischengespeichert).
  static ObjTable objTable(DocImage meta) {
    final rows = meta.rows!;
    final key = StringBuffer(meta.wPt.toStringAsFixed(2));
    for (final r in rows) {
      key
        ..write('\u0003')
        ..write(r.encode());
    }
    final k = key.toString();
    final hit = _objCache[k];
    if (hit != null) return hit;
    final ls = <TableLayout>[];
    final ys = <double>[];
    var y = 0.0;
    for (final r in rows) {
      final l = _layoutTable(r, meta.wPt);
      ys.add(y);
      ls.add(l);
      y += l.height;
    }
    if (_objCache.length > 64) _objCache.clear();
    return _objCache[k] = ObjTable(ls, ys, y);
  }

  /// Tabellenzeile in Breite [avail] setzen: Zellen nebeneinander, Höhe der
  /// höchsten Zelle.
  static TableLayout _layoutTable(DocTableRow row, double avail) {
    final n = row.cells.length;
    var sum = 0.0;
    for (final w in row.widths) {
      sum += w;
    }
    if (sum <= 0) sum = 1;
    final laidCells = <(double, double, List<LaidPara>, List<double>)>[];
    var x = 0.0;
    var maxH = 0.0;
    for (var i = 0; i < n; i++) {
      final w = i == n - 1 ? avail - x : avail * row.widths[i] / sum;
      final paras = parseDelta(row.cells[i]);
      if (paras.isEmpty) paras.add(DocPara());
      final ps = <LaidPara>[];
      final ys = <double>[];
      var y = 0.0;
      for (final p in paras) {
        if (row.header) {
          for (var k = 0; k < p.runs.length; k++) {
            p.runs[k] = p.runs[k].withBold();
          }
        }
        final lp = _layoutPara(p, 0, null, math.max(20.0, w - 2 * TableLayout.pad), const {});
        ys.add(y);
        ps.add(lp);
        y += lp.height + 2;
      }
      maxH = math.max(maxH, y - 2);
      laidCells.add((x, w, ps, ys));
      x += w;
    }
    final h = math.max(math.max(18.0, maxH + 2 * TableLayout.pad), row.minH);
    return TableLayout(
      row.table,
      [
        for (final c in laidCells) TableCellLayout(Rect.fromLTWH(c.$1, 0, c.$2, h), c.$3, c.$4),
      ],
      h,
      row.header,
    );
  }

  // ------------------------------------------------------------ Abfragen

  int paraIndexAt(int docOffset) {
    var lo = 0, hi = starts.length - 1;
    while (lo < hi) {
      final mid = (lo + hi + 1) >> 1;
      if (starts[mid] <= docOffset) {
        lo = mid;
      } else {
        hi = mid - 1;
      }
    }
    return lo;
  }

  /// Dokument-Offset an Punkt [pt] (Punkt-Einheiten) auf Seite [page].
  int offsetAtPoint(int page, Offset pt) {
    final parts = pages[page].parts;
    if (parts.isEmpty) return 0;
    final inColumn = _partsAt(page, pt.dx);
    PagePart part = inColumn.first;
    for (final p in inColumn) {
      part = p;
      if (pt.dy < p.y + p.height + spaceAfter / 2) break;
    }
    final lp = paras[part.para];
    final local = Offset(pt.dx - left - part.dx - lp.x, pt.dy - part.y + part.paintOffset);
    // in den Zeilenbereich des Stücks begrenzen
    final minY = lp.lineTops[part.firstLine];
    final lastLine = part.endLine - 1;
    final maxY = lp.lineTops[lastLine] + lp.lineHeights[lastLine] - 0.5;
    final clamped = Offset(local.dx, local.dy.clamp(minY, maxY).toDouble());
    final pos = lp.offsetAtLocal(clamped);
    return starts[part.para] + pos.clamp(0, lp.length);
  }

  /// Die Stücke der Seite, deren Spalte bei [x] liegt (ohne Spalten: alle).
  List<PagePart> _partsAt(int page, double x) {
    final parts = pages[page].parts;
    if (columns == 1) return parts;
    final half = columnGap / 2;
    final hit = [
      for (final p in parts)
        if (x >= left + p.dx - half && x <= left + p.dx + p.width + half) p,
    ];
    return hit.isEmpty ? parts : hit;
  }

  /// Seite und Rechteck (Seitenkoordinaten) des Cursors bei [docOffset].
  ({int page, Rect rect})? caretRect(int docOffset) {
    final i = paraIndexAt(docOffset);
    final lp = paras[i];
    final off = (docOffset - starts[i]).clamp(0, lp.length);
    final pos = TextPosition(offset: off);
    final o = lp.caretXY(pos.offset);
    final j = lp.lineOfOffset(off);
    final h = lp.textHeightOf(j);
    PagePart? part;
    for (final p in partsByPara[i] ?? const <PagePart>[]) {
      if (j >= p.firstLine && j < p.endLine) part = p;
    }
    if (part == null) return null;
    final top = part.y + (lp.lineTops[j] - part.paintOffset);
    return (
      page: part.page,
      rect: Rect.fromLTWH(left + part.dx + lp.x + o.dx, top, 1.2, h),
    );
  }

  /// Offset eine Zeile höher/tiefer bei gleicher x-Position (null am Rand).
  int? verticalMove(int docOffset, int dir, double? keepX) {
    final c = caretRect(docOffset);
    if (c == null) return null;
    final x = keepX ?? c.rect.left;
    final lh = c.rect.height;
    var page = c.page;
    var y = c.rect.center.dy + dir * lh;
    // Am Fuß bzw. Kopf einer Spalte in die Nachbarspalte derselben Seite wechseln.
    if (columns > 1) {
      final step = columnW + columnGap;
      final mine = _partsAt(page, x);
      if (mine.isNotEmpty) {
        final end = mine.map((p) => p.y + p.height).reduce(math.max);
        final begin = mine.map((p) => p.y).reduce(math.min);
        final nx = x + dir * step;
        final other = [
          for (final p in pages[page].parts)
            if (nx >= left + p.dx && nx <= left + p.dx + p.width && p.width < contentW - 1) p,
        ];
        if (other.isNotEmpty && ((dir > 0 && y > end) || (dir < 0 && y < begin))) {
          final target = dir > 0 ? other.first : other.last;
          return offsetAtPoint(page, Offset(nx, dir > 0 ? target.y + 1 : target.y + target.height - 1));
        }
      }
    }
    if (y < topOf(page)) {
      if (page == 0) return 0;
      page -= 1;
      y = bottomOf(page) - lh / 2;
    } else if (y > bottomOf(page)) {
      if (page >= pages.length - 1) return docLength - 1;
      page += 1;
      y = topOf(page) + lh / 2;
    }
    return offsetAtPoint(page, Offset(x, y));
  }

  /// Auswahlrechtecke auf Seite [page].
  List<Rect> selectionRects(int page, int a, int b) {
    if (a > b) {
      final t = a;
      a = b;
      b = t;
    }
    final out = <Rect>[];
    if (a == b) return out;
    for (final part in pages[page].parts) {
      final lp = paras[part.para];
      final ps = starts[part.para];
      final pe = ps + lp.length;
      if (b <= ps || a > pe) continue;
      final s = (a - ps).clamp(0, lp.length);
      final e = (b - ps).clamp(0, lp.length);
      final minY = lp.lineTops[part.firstLine] - 0.5;
      final lastLine = part.endLine - 1;
      final maxY = lp.lineTops[lastLine] + lp.lineHeights[lastLine] + 0.5;
      if (e > s) {
        for (final box in lp.boxesFor(s, e)) {
          final cy = (box.top + box.bottom) / 2;
          if (cy < minY || cy > maxY) continue;
          out.add(
            Rect.fromLTRB(
              left + part.dx + lp.x + box.left,
              part.y + box.top - part.paintOffset,
              left + part.dx + lp.x + box.right,
              part.y + box.bottom - part.paintOffset,
            ),
          );
        }
      } else if (lp.length == 0) {
        out.add(Rect.fromLTWH(left + part.dx + lp.x, part.y, 6, part.height));
      }
      // Absatzende mitmarkieren, wenn die Auswahl darüber hinausgeht
      if (b > pe && part.endLine == lp.lineHeights.length) {
        final lastTop = part.y + lp.lineTops[lastLine] - part.paintOffset;
        final lm = lp.caretXY(lp.length);
        out.add(Rect.fromLTWH(left + part.dx + lp.x + lm.dx, lastTop, 5, lp.textHeightOf(lastLine)));
      }
    }
    return out;
  }

  // --------------------------------------------------------------- Bilder

  PagePart? _partOfLine(int para, int line) {
    for (final p in partsByPara[para] ?? const <PagePart>[]) {
      if (line >= p.firstLine && line < p.endLine) return p;
    }
    return null;
  }

  /// Seitenposition des Bildes an [docOffset] (null, wenn dort keins liegt).
  ({int page, PlacedImage image})? imageAtOffset(int docOffset) {
    final f = _freeByOffset[docOffset];
    if (f != null) return (page: f.$1, image: f.$2);
    final i = paraIndexAt(docOffset);
    final lp = paras[i];
    final off = docOffset - starts[i];
    for (final im in lp.images) {
      if (im.free || im.offset != off) continue;
      final j = lp.lineAtY(im.rect.center.dy);
      final part = _partOfLine(i, j);
      final meta = doc.images[im.id];
      if (part == null || meta == null) return null;
      final r = im.rect.shift(Offset(left + part.dx + lp.x, part.y - part.paintOffset));
      return (page: part.page, image: PlacedImage(im.id, r, meta.rot, docOffset, inline: true));
    }
    return null;
  }

  /// Neuer Ankerabsatz für das frei platzierte Bild an [docOffset]: der Absatz,
  /// in dem seine Oberkante liegt. Der Umfluss wirkt nur auf Text hinter dem
  /// Anker, deshalb muss das Bild nach dem Verschieben dort verankert werden.
  /// Null, wenn der Anker bleibt. `offset` ist die Dokumentposition des
  /// Absatzanfangs, `y` der Abstand zur Absatzoberkante.
  ({int offset, double y})? reanchorFor(int docOffset) {
    final f = _freeByOffset[docOffset];
    if (f == null) return null;
    var pg = f.$1;
    var rect = f.$2.rect;
    // Das Bild kann über den Seitenrand hinaus verschoben sein: Seite bestimmen
    while (rect.center.dy >= pageH && pg < pages.length - 1) {
      rect = rect.shift(Offset(0, -pageH));
      pg++;
    }
    while (rect.center.dy < 0 && pg > 0) {
      rect = rect.shift(Offset(0, pageH));
      pg--;
    }
    final parts = pages[pg].parts;
    if (parts.isEmpty) return null;
    PagePart best = parts.first;
    for (final part in parts) {
      if (part.y <= rect.top + 0.5) best = part;
    }
    final i = best.para;
    final first = partsByPara[i]?.first;
    if (first == null) return null;
    // Fortsetzung eines Absatzes von einer Vorseite: Anker am Absatzanfang, der
    // Abstand zählt dann über die Seitengrenzen (der Umfluss wirkt auf alle Folgeseiten)
    final span = pg - first.page;
    if (span < 0 || span > 3) return null;
    if (i == paraIndexAt(docOffset)) return null;
    return (offset: starts[i], y: math.max(0.0, rect.top + span * pageH - first.y));
  }

  /// Bild unter dem Punkt [pt] auf Seite [page] (oberstes zuerst).
  /// Dokumentstelle des Kommentars, dessen Sprechblase bei [pt] liegt. Die
  /// Trefferfläche ist größer als die Blase, damit der Finger sie findet.
  int? commentAt(int page, Offset pt) {
    for (final part in pages[page].parts) {
      final lp = paras[part.para];
      if (lp.cmPlaces.isEmpty || lp.flow != null) continue;
      final boxes = lp.tp.inlinePlaceholderBoxes ?? const <TextBox>[];
      for (var k = 0; k < lp.cmPlaces.length; k++) {
        final pl = lp.cmPlaces[k];
        if (pl >= boxes.length) continue;
        final b = boxes[pl];
        final j = lp.lineAtY(b.bottom - 1);
        if (j < part.firstLine || j >= part.endLine) continue;
        final r = Rect.fromLTWH(b.left, b.bottom - 20, cmMarkW, 17)
            .shift(Offset(left + part.dx + lp.x, part.y - part.paintOffset))
            .inflate(7);
        if (r.contains(pt)) return starts[part.para] + lp.cmOffsets[k];
      }
    }
    return null;
  }

  PlacedImage? imageAt(int page, Offset pt) {
    final free = pages[page].free;
    for (var k = free.length - 1; k >= 0; k--) {
      if (free[k].hit(pt)) return free[k];
    }
    for (final part in pages[page].parts) {
      final lp = paras[part.para];
      for (final im in lp.images) {
        if (im.free) continue;
        final j = lp.lineAtY(im.rect.center.dy);
        if (j < part.firstLine || j >= part.endLine) continue;
        final meta = doc.images[im.id];
        if (meta == null) continue;
        final r = im.rect.shift(Offset(left + part.dx + lp.x, part.y - part.paintOffset));
        final placed = PlacedImage(im.id, r, meta.rot, starts[part.para] + im.offset, inline: true);
        if (placed.hit(pt)) return placed;
      }
    }
    return null;
  }

  // ------------------------------------------------------------- Zeichnen

  void _drawImage(Canvas canvas, String id, Rect r, double rot) {
    final meta = doc.images[id];
    if (meta == null || r.isEmpty) return;
    if (meta.rows != null) {
      canvas.save();
      canvas.translate(r.left, r.top);
      objTable(meta).paint(canvas);
      canvas.restore();
      return;
    }
    final shape = meta.shape;
    final image = shape == null ? ImageStore.request(id, meta) : null;
    canvas.save();
    if (rot != 0) {
      canvas.translate(r.center.dx, r.center.dy);
      canvas.rotate(rot * math.pi / 180);
      canvas.translate(-r.center.dx, -r.center.dy);
    }
    if (shape != null) {
      paintDocShape(canvas, r, shape);
    } else if (image == null) {
      canvas.drawRect(r, Paint()..color = const Color(0xFFE5E7EB));
    } else {
      canvas.drawImageRect(
        image,
        Rect.fromLTWH(0, 0, image.width.toDouble(), image.height.toDouble()),
        r,
        Paint()..filterQuality = FilterQuality.medium,
      );
    }
    canvas.restore();
  }

  /// Frei platzierte Bilder der Kopf- (oder Fuß-)zeile von Seite [page]
  /// in Seitenkoordinaten.
  List<PlacedImage> hfFree(bool footer, int page) {
    final hf = _hfFor(footer, page);
    final originY = footer ? pageH - headerDist - hf.height : headerDist;
    return [
      for (final f in hf.free)
        PlacedImage(f.id, f.rect.shift(Offset(0, originY)), f.rot, -1, inline: false),
    ];
  }

  /// Tabellenzeile unter dem Punkt [pt] (Seitenkoordinaten) auf Seite [page]:
  /// Dokumentposition der Zeile und Spaltennummer.
  ({int offset, int col})? tableAt(int page, Offset pt) {
    if (page < 0 || page >= pages.length) return null;
    for (final part in pages[page].parts) {
      final lp = paras[part.para];
      final t = lp.table;
      if (t == null) continue;
      final x0 = left + part.dx + lp.x;
      if (pt.dy < part.y || pt.dy > part.y + part.height || pt.dx < x0 - 4 || pt.dx > x0 + part.width + 4) continue;
      var col = 0;
      for (var k = 0; k < t.cells.length; k++) {
        if (pt.dx - x0 >= t.cells[k].rect.left) col = k;
      }
      return (offset: starts[part.para], col: col);
    }
    return null;
  }

  /// Zelle eines Tabellen-Objekts unter [pt] (Seitenkoordinaten) auf Seite [page].
  ({String id, int row, int col})? objTableAt(int page, Offset pt) {
    if (page < 0 || page >= pages.length) return null;
    for (final f in pages[page].free.reversed) {
      final meta = doc.images[f.id];
      if (meta == null || meta.rows == null || !f.rect.contains(pt)) continue;
      final t = objTable(meta);
      final local = pt - f.rect.topLeft;
      var row = 0;
      for (var i = 0; i < t.ys.length; i++) {
        if (t.ys[i] <= local.dy) row = i;
      }
      var col = 0;
      final cells = t.rows[row].cells;
      for (var k = 0; k < cells.length; k++) {
        if (local.dx >= cells[k].rect.left) col = k;
      }
      return (id: f.id, row: row, col: col);
    }
    return null;
  }

  /// Lage der Zelle ([row], [col]) des Tabellen-Objekts [id].
  ({int page, Rect rect, bool header, int cols, int rows, int anchor})? objCell(String id, int row, int col) {
    final meta = doc.images[id];
    if (meta == null || meta.rows == null) return null;
    final t = objTable(meta);
    if (row < 0 || row >= t.rows.length || col < 0 || col >= t.rows[row].cells.length) return null;
    for (var pg = 0; pg < pages.length; pg++) {
      for (final f in pages[pg].free) {
        if (f.id != id) continue;
        final c = t.rows[row].cells[col].rect;
        return (
          page: pg,
          rect: Rect.fromLTWH(f.rect.left + c.left, f.rect.top + t.ys[row] + c.top, c.width, c.height),
          header: t.rows[row].header,
          cols: t.rows[row].cells.length,
          rows: t.rows.length,
          anchor: f.docOffset,
        );
      }
    }
    return null;
  }

  /// Lage der Zelle [col] der Tabellenzeile an Dokumentposition [offset]:
  /// Seite und Rechteck in Seitenkoordinaten, dazu Zeilenhöhe.
  ({int page, Rect rect, bool header, int cols})? tableCell(int offset, int col) {
    final i = paraIndexAt(offset);
    if (i < 0 || i >= paras.length) return null;
    final t = paras[i].table;
    final parts = partsByPara[i];
    if (t == null || parts == null || parts.isEmpty || col < 0 || col >= t.cells.length) return null;
    final part = parts.first;
    final c = t.cells[col].rect;
    return (
      page: part.page,
      rect: Rect.fromLTWH(left + part.dx + paras[i].x + c.left, part.y + c.top, c.width, c.height),
      header: t.header,
      cols: t.cells.length,
    );
  }

  /// Gesetzte Kopf- (oder Fuß-)zeile für Seite [page].
  HfLayout hfLayoutFor(bool footer, int page) => _hfFor(footer, page);

  void _paintHf(Canvas canvas, HfLayout hf, double originY) {
    for (var i = 0; i < hf.paras.length; i++) {
      final lp = hf.paras[i];
      canvas.save();
      canvas.translate(left + lp.x, originY + hf.ys[i]);
      lp.paintText(canvas);
      for (final im in lp.images) {
        if (!im.free) _drawImage(canvas, im.id, im.rect, doc.images[im.id]?.rot ?? 0);
      }
      canvas.restore();
    }
  }

  /// Rote Wellenlinien unter den Fehlern ([spell]: aufsteigend sortierte Bereiche).
  void _paintSpell(Canvas canvas, int index, List<(int, int)> spell) {
    final ps = pages[index].parts;
    final lo = starts[ps.first.para];
    final hi = starts[ps.last.para] + paras[ps.last.para].length;
    // erster Bereich, der nicht vor dieser Seite endet
    var a = 0, b = spell.length;
    while (a < b) {
      final m = (a + b) >> 1;
      if (spell[m].$2 < lo) {
        a = m + 1;
      } else {
        b = m;
      }
    }
    final paint = Paint()
      ..color = const Color(0xFFE53935)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 0.7;
    for (var i = a; i < spell.length && spell[i].$1 <= hi; i++) {
      for (final r in selectionRects(index, spell[i].$1, spell[i].$2)) {
        final y = r.bottom - 1.3;
        final path = Path()..moveTo(r.left, y);
        var x = r.left;
        var up = true;
        while (x < r.right) {
          x = math.min(x + 2.0, r.right);
          path.lineTo(x, y + (up ? -1.1 : 1.1));
          up = !up;
        }
        canvas.drawPath(path, paint);
      }
    }
  }

  /// Zeichnet Seite [index] im Punktmaßstab (595,28 × 841,89).
  void paintPage(
    Canvas canvas,
    int index, {
    int? selStart,
    int? selEnd,
    int? caretOffset,
    bool showCaret = false,
    int? selImage,
    bool guides = false,
    List<(int, int)>? spell,
  }) {
    canvas.drawRect(
      Rect.fromLTWH(0, 0, pageW, pageH),
      Paint()..color = const Color(0xFFFFFFFF),
    );
    if (guides) {
      // Hilfslinien (nur am Bildschirm, nie im Export): Grenze von Text und Kopf-/Fußzeile
      final g = Paint()
        ..color = const Color(0xFFD5DAE1)
        ..strokeWidth = 0.75;
      final y1 = topOf(index) - 3;
      final y2 = bottomOf(index) + 3;
      canvas.drawLine(Offset(left, y1), Offset(left + contentW, y1), g);
      canvas.drawLine(Offset(left, y2), Offset(left + contentW, y2), g);
    }
    if (selStart != null && selEnd != null && selStart != selEnd && selImage == null) {
      final paint = Paint()..color = const Color(0x553B82F6);
      for (final r in selectionRects(index, selStart, selEnd)) {
        canvas.drawRect(r, paint);
      }
    }
    for (final part in pages[index].parts) {
      final lp = paras[part.para];
      canvas.save();
      canvas.clipRect(
        Rect.fromLTWH(left + part.dx + lp.x - 2, part.y, part.width - lp.x + 4, part.height + 1),
      );
      canvas.translate(left + part.dx + lp.x, part.y - part.paintOffset);
      lp.paintText(canvas);
      for (final im in lp.images) {
        if (im.free) continue;
        final j = lp.lineAtY(im.rect.center.dy);
        if (j < part.firstLine || j >= part.endLine) continue;
        _drawImage(canvas, im.id, im.rect, doc.images[im.id]?.rot ?? 0);
      }
      canvas.restore();
      if (lp.marker != null && part.firstLine == 0) {
        final mp = TextPainter(
          text: TextSpan(
            text: lp.marker,
            style: const TextStyle(
              fontFamily: DocDefaults.defaultFont,
              fontSize: DocDefaults.fontSize,
              height: lineHeight,
              color: Color(0xFF000000),
            ),
          ),
          textDirection: TextDirection.ltr,
        )..layout();
        mp.paint(canvas, Offset(left + part.dx + lp.markerX, part.y));
      }
    }
    _paintNotes(canvas, index);
    if (spell != null && spell.isNotEmpty && pages[index].parts.isNotEmpty) _paintSpell(canvas, index, spell);
    final hdr = _hfFor(false, index);
    if (hdr.paras.isNotEmpty) _paintHf(canvas, hdr, headerDist);
    final ftr = _hfFor(true, index);
    if (ftr.paras.isNotEmpty) _paintHf(canvas, ftr, pageH - headerDist - ftr.height);
    for (final f in [...hfFree(false, index), ...hfFree(true, index), ...pages[index].free]) {
      _drawImage(canvas, f.id, f.rect, f.rot);
    }
    if (selImage != null) {
      final pi = imageAtOffset(selImage);
      if (pi != null && pi.page == index) _paintImageFrame(canvas, pi.image);
    }
    if (showCaret && caretOffset != null) {
      final c = caretRect(caretOffset);
      if (c != null && c.page == index) {
        canvas.drawRect(c.rect, Paint()..color = const Color(0xFF000000));
      }
    }
  }

  /// Obere Kante des Fußnotenblocks von Seite [index] (Seitenkoordinaten).
  double notesTop(int index, [double dx = 0]) {
    final h = pages[index].notes.where((n) => n.dx == dx).fold(0.0, (s, n) => s + n.height);
    return bottomOf(index) - (h == 0 ? 0 : h + fnSep);
  }

  /// Trennlinie und Fußnoten am unteren Textrand.
  void _paintNotes(Canvas canvas, int index) {
    final pn = pages[index];
    for (final dx in {for (final n in pn.notes) n.dx}) {
      final top = notesTop(index, dx);
      canvas.drawLine(
        Offset(left + dx, top + fnSep / 2),
        Offset(left + dx + columnW * 0.3, top + fnSep / 2),
        Paint()
          ..color = const Color(0xFF000000)
          ..strokeWidth = 0.5,
      );
      var y = top + fnSep;
      for (final n in pn.notes.where((n) => n.dx == dx)) {
        canvas.save();
        canvas.translate(left + dx, y);
        n.lp.paintText(canvas);
        canvas.restore();
        y += n.height;
      }
    }
  }

  void _paintImageFrame(Canvas canvas, PlacedImage im) {
    final r = im.rect;
    canvas.save();
    canvas.translate(r.center.dx, r.center.dy);
    canvas.rotate(im.rot * math.pi / 180);
    canvas.translate(-r.center.dx, -r.center.dy);
    canvas.drawRect(
      r,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.5
        ..color = const Color(0xFF2563EB),
    );
    canvas.restore();
  }
}
