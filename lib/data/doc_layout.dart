import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:saber/data/doc_export.dart';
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
  });

  final int para;
  final int firstLine, endLine; // endLine exklusiv
  final double y; // Oberkante auf der Seite (pt)
  final double height;
  final double paintOffset; // Oberkante der ersten Zeile im Absatz (pt)
  final int page;
}

class PageLayout {
  final parts = <PagePart>[];
}

/// Fertig gesetzter Absatz (wird zwischengespeichert).
class LaidPara {
  LaidPara(this.tp, this.x, this.marker, this.markerX, this.lineTops, this.lineHeights, this.length);
  final TextPainter tp;
  final double x;
  final String? marker;
  final double markerX;
  final List<double> lineTops, lineHeights;
  final int length; // Zeichen ohne Absatzende

  int lineAtY(double y) {
    var j = 0;
    for (var i = 0; i < lineTops.length; i++) {
      if (lineTops[i] <= y + 0.5) j = i;
    }
    return j;
  }
}

typedef DocLayoutCache = Map<String, LaidPara>;

/// Zeilengenaues Seitenlayout eines Dokuments (A4, Punkt-Einheiten).
///
/// Dieselben Zahlen sollen später Editor, PDF und Word nutzen.
class DocLayout {
  DocLayout._(this.doc, this.paras, this.starts, this.pages, this.partsByPara);

  static const pageW = 595.28;
  static const pageH = 841.89;
  static const ptPerCm = 28.3465;
  static const lineHeight = 1.15;
  static const headerDist = 1.25 * ptPerCm;
  static const hfSize = 9.0;
  static const spaceAfter = 6.0;

  final FederDoc doc;
  final List<LaidPara> paras;
  final List<int> starts; // Dokument-Offset des Absatzanfangs
  final List<PageLayout> pages;
  final Map<int, List<PagePart>> partsByPara;

  double get left => doc.margins.left * ptPerCm;
  double get contentW => pageW - (doc.margins.left + doc.margins.right) * ptPerCm;

  /// Länge des Dokuments in Zeichen inkl. Absatzenden.
  int get docLength => starts.last + paras.last.length + 1;

  static TextStyle _style(DocRun r, DocPara p) {
    final hs = p.header != null ? DocDefaults.headerSizes[p.header] : null;
    return TextStyle(
      fontFamily: r.font ?? DocDefaults.defaultFont,
      fontSize: r.size ?? hs ?? DocDefaults.fontSize,
      fontWeight: (r.bold || hs != null) ? FontWeight.bold : FontWeight.normal,
      fontStyle: r.italic ? FontStyle.italic : FontStyle.normal,
      height: lineHeight,
      color: const Color(0xFF000000),
      decoration: TextDecoration.combine([
        if (r.underline) TextDecoration.underline,
        if (r.strike) TextDecoration.lineThrough,
      ]),
    );
  }

  static DocLayout build(FederDoc doc, {DocLayoutCache? cache}) {
    final m = doc.margins;
    final contentW = pageW - (m.left + m.right) * ptPerCm;
    final contentTop = m.top * ptPerCm;
    final contentH = pageH - (m.top + m.bottom) * ptPerCm;
    final dparas = parseDelta(doc.delta);
    if (dparas.isEmpty) dparas.add(DocPara());

    final laid = <LaidPara>[];
    final starts = <int>[];
    final used = <String>{};
    final counters = <int, int>{};
    var off = 0;
    for (final p in dparas) {
      final indentPt = p.indent * DocDefaults.indentCm * ptPerCm;
      final isList = p.list != null;
      const listPad = 0.63 * ptPerCm;
      final x = indentPt + (isList ? listPad : 0);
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
      final key = StringBuffer()
        ..write('${p.align}|${p.header}|${p.list}|${p.indent}|$marker|${contentW.toStringAsFixed(2)}#');
      for (final r in p.runs) {
        key.write('${r.text}\u0001${r.bold ? 1 : 0}${r.italic ? 1 : 0}${r.underline ? 1 : 0}${r.strike ? 1 : 0}'
            '${r.size}\u0001${r.font}\u0002');
      }
      final k = key.toString();
      used.add(k);
      var lp = cache?[k];
      if (lp == null) {
        lp = _layoutPara(p, x, marker, listPad, contentW);
        cache?[k] = lp;
      }
      laid.add(lp);
      starts.add(off);
      off += lp.length + 1;
    }
    if (cache != null && cache.length > used.length * 2 + 64) {
      cache.removeWhere((k, _) => !used.contains(k));
    }

    final pages = <PageLayout>[PageLayout()];
    final byPara = <int, List<PagePart>>{};
    void add(PagePart part) {
      pages.last.parts.add(part);
      (byPara[part.para] ??= []).add(part);
    }

    var y = 0.0;
    for (var i = 0; i < laid.length; i++) {
      final lp = laid[i];
      var start = 0;
      var partTop = y;
      for (var j = 0; j < lp.lineHeights.length; j++) {
        final h = lp.lineHeights[j];
        if (y + h > contentH + 0.01 && y > 0) {
          if (j > start) {
            add(
              PagePart(
                para: i,
                firstLine: start,
                endLine: j,
                y: contentTop + partTop,
                height: y - partTop,
                paintOffset: lp.lineTops[start],
                page: pages.length - 1,
              ),
            );
          }
          pages.add(PageLayout());
          y = 0;
          partTop = 0;
          start = j;
        }
        y += h;
      }
      add(
        PagePart(
          para: i,
          firstLine: start,
          endLine: lp.lineHeights.length,
          y: contentTop + partTop,
          height: y - partTop,
          paintOffset: lp.lineTops[start],
          page: pages.length - 1,
        ),
      );
      y += spaceAfter;
    }
    return DocLayout._(doc, laid, starts, pages, byPara);
  }

  static LaidPara _layoutPara(DocPara p, double x, String? marker, double listPad, double contentW) {
    final spans = <InlineSpan>[
      for (final r in p.runs) TextSpan(text: r.text, style: _style(r, p)),
    ];
    var length = 0;
    for (final r in p.runs) {
      length += r.text.length;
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
    )..layout(maxWidth: math.max(40, contentW - x));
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
    return LaidPara(tp, x, marker, x - listPad + 2, tops, hs, length);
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
    PagePart part = parts.first;
    for (final p in parts) {
      part = p;
      if (pt.dy < p.y + p.height + spaceAfter / 2) break;
    }
    final lp = paras[part.para];
    final local = Offset(pt.dx - left - lp.x, pt.dy - part.y + part.paintOffset);
    // in den Zeilenbereich des Stücks begrenzen
    final minY = lp.lineTops[part.firstLine];
    final lastLine = part.endLine - 1;
    final maxY = lp.lineTops[lastLine] + lp.lineHeights[lastLine] - 0.5;
    final clamped = Offset(local.dx, local.dy.clamp(minY, maxY).toDouble());
    final pos = lp.tp.getPositionForOffset(clamped);
    return starts[part.para] + pos.offset.clamp(0, lp.length);
  }

  /// Seite und Rechteck (Seitenkoordinaten) des Cursors bei [docOffset].
  ({int page, Rect rect})? caretRect(int docOffset) {
    final i = paraIndexAt(docOffset);
    final lp = paras[i];
    final off = (docOffset - starts[i]).clamp(0, lp.length);
    final pos = TextPosition(offset: off);
    final o = lp.tp.getOffsetForCaret(pos, Rect.zero);
    final j = lp.lineAtY(o.dy + 1);
    final h = lp.lineHeights[j];
    PagePart? part;
    for (final p in partsByPara[i] ?? const <PagePart>[]) {
      if (j >= p.firstLine && j < p.endLine) part = p;
    }
    if (part == null) return null;
    final top = part.y + (lp.lineTops[j] - part.paintOffset);
    return (
      page: part.page,
      rect: Rect.fromLTWH(left + lp.x + o.dx, top, 1.2, h),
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
    final topLimit = doc.margins.top * ptPerCm;
    final bottomLimit = pageH - doc.margins.bottom * ptPerCm;
    if (y < topLimit) {
      if (page == 0) return 0;
      page -= 1;
      y = bottomLimit - lh / 2;
    } else if (y > bottomLimit) {
      if (page >= pages.length - 1) return docLength - 1;
      page += 1;
      y = topLimit + lh / 2;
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
        for (final box in lp.tp.getBoxesForSelection(TextSelection(baseOffset: s, extentOffset: e))) {
          final cy = (box.top + box.bottom) / 2;
          if (cy < minY || cy > maxY) continue;
          out.add(
            Rect.fromLTRB(
              left + lp.x + box.left,
              part.y + box.top - part.paintOffset,
              left + lp.x + box.right,
              part.y + box.bottom - part.paintOffset,
            ),
          );
        }
      } else if (lp.length == 0) {
        out.add(Rect.fromLTWH(left + lp.x, part.y, 6, part.height));
      }
      // Absatzende mitmarkieren, wenn die Auswahl darüber hinausgeht
      if (b > pe && part.endLine == lp.lineHeights.length) {
        final lastTop = part.y + lp.lineTops[lastLine] - part.paintOffset;
        final lm = lp.tp.getOffsetForCaret(TextPosition(offset: lp.length), Rect.zero);
        out.add(Rect.fromLTWH(left + lp.x + lm.dx, lastTop, 5, lp.lineHeights[lastLine]));
      }
    }
    return out;
  }

  // ------------------------------------------------------------- Zeichnen

  String _hf(String t, int page) =>
      t.replaceAll('{Seite}', '${page + 1}').replaceAll('{Seiten}', '${pages.length}');

  TextPainter _hfPainter(String t, int page) => TextPainter(
    text: TextSpan(
      text: _hf(t, page),
      style: const TextStyle(
        fontFamily: DocDefaults.defaultFont,
        fontSize: hfSize,
        color: Color(0xFF555555),
      ),
    ),
    textAlign: TextAlign.center,
    textDirection: TextDirection.ltr,
  )..layout(minWidth: contentW, maxWidth: contentW);

  /// Zeichnet Seite [index] im Punktmaßstab (595,28 × 841,89).
  void paintPage(
    Canvas canvas,
    int index, {
    int? selStart,
    int? selEnd,
    int? caretOffset,
    bool showCaret = false,
  }) {
    canvas.drawRect(
      const Rect.fromLTWH(0, 0, pageW, pageH),
      Paint()..color = const Color(0xFFFFFFFF),
    );
    if (selStart != null && selEnd != null && selStart != selEnd) {
      final paint = Paint()..color = const Color(0x553B82F6);
      for (final r in selectionRects(index, selStart, selEnd)) {
        canvas.drawRect(r, paint);
      }
    }
    for (final part in pages[index].parts) {
      final lp = paras[part.para];
      canvas.save();
      canvas.clipRect(
        Rect.fromLTWH(left + lp.x - 2, part.y, contentW - lp.x + 4, part.height + 1),
      );
      canvas.translate(left + lp.x, part.y - part.paintOffset);
      lp.tp.paint(canvas, Offset.zero);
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
        mp.paint(canvas, Offset(left + lp.markerX, part.y));
      }
    }
    if (doc.header.isNotEmpty) {
      _hfPainter(doc.header, index).paint(canvas, Offset(left, headerDist));
    }
    if (doc.footer.isNotEmpty) {
      final tp = _hfPainter(doc.footer, index);
      tp.paint(canvas, Offset(left, pageH - headerDist - tp.height));
    }
    if (showCaret && caretOffset != null) {
      final c = caretRect(caretOffset);
      if (c != null && c.page == index) {
        canvas.drawRect(c.rect, Paint()..color = const Color(0xFF000000));
      }
    }
  }
}

class _PagePainter extends CustomPainter {
  _PagePainter(this.layout, this.index);
  final DocLayout layout;
  final int index;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(size.width / DocLayout.pageW);
    layout.paintPage(canvas, index);
  }

  @override
  bool shouldRepaint(_PagePainter old) => old.layout != layout || old.index != index;
}

/// Seitenansicht: alle Seiten untereinander, schreibgeschützt.
class DocPagesView extends StatelessWidget {
  const DocPagesView({super.key, required this.layout});

  final DocLayout layout;

  @override
  Widget build(BuildContext context) {
    return Container(
      color: Theme.of(context).colorScheme.surfaceContainerHighest,
      child: LayoutBuilder(
        builder: (context, box) {
          final w = math.min(box.maxWidth - 16, 900.0);
          final h = w * DocLayout.pageH / DocLayout.pageW;
          return ListView.builder(
            padding: const EdgeInsets.symmetric(vertical: 8),
            itemCount: layout.pages.length,
            itemBuilder: (context, i) => Center(
              child: Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: Material(
                  elevation: 2,
                  child: RepaintBoundary(
                    child: CustomPaint(
                      size: Size(w, h),
                      painter: _PagePainter(layout, i),
                    ),
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}
