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
  });

  final int para;
  final int firstLine, endLine; // endLine exklusiv
  final double y; // Oberkante auf der Seite (pt)
  final double height;
  final double paintOffset; // Oberkante der ersten Zeile im Absatz (pt)
}

class PageLayout {
  final parts = <PagePart>[];
}

class _Para {
  _Para(this.tp, this.x, this.marker, this.markerX, this.lineTops, this.lineHeights, this.spaceAfter);
  final TextPainter tp;
  final double x;
  final String? marker;
  final double markerX;
  final List<double> lineTops, lineHeights;
  final double spaceAfter;
}

/// Zeilengenaues Seitenlayout eines Dokuments (A4, Punkt-Einheiten).
///
/// Dieselben Zahlen sollen später Editor, PDF und Word nutzen.
class DocLayout {
  DocLayout._(this.doc, this._paras, this.pages);

  static const pageW = 595.28;
  static const pageH = 841.89;
  static const ptPerCm = 28.3465;
  static const lineHeight = 1.15;
  static const headerDist = 1.25 * ptPerCm;
  static const hfSize = 9.0;

  final FederDoc doc;
  final List<_Para> _paras;
  final List<PageLayout> pages;

  double get contentW => pageW - (doc.margins.left + doc.margins.right) * ptPerCm;

  static TextStyle _style(DocRun r, DocPara p, bool header) {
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

  static DocLayout build(FederDoc doc) {
    final m = doc.margins;
    final contentW = pageW - (m.left + m.right) * ptPerCm;
    final contentTop = m.top * ptPerCm;
    final contentH = pageH - (m.top + m.bottom) * ptPerCm;
    final paras = parseDelta(doc.delta);
    if (paras.isEmpty) paras.add(DocPara());

    final laid = <_Para>[];
    final counters = <int, int>{};
    for (final p in paras) {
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
      final spans = <InlineSpan>[
        for (final r in p.runs) TextSpan(text: r.text, style: _style(r, p, false)),
      ];
      final baseRun = DocRun('');
      final tp = TextPainter(
        text: TextSpan(
          style: _style(baseRun, p, false),
          children: spans.isEmpty ? [TextSpan(text: ' ')] : spans,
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
      laid.add(
        _Para(tp, x, marker, x - listPad + 2, tops, hs, 6),
      );
    }

    // Seitenumbruch
    final pages = <PageLayout>[PageLayout()];
    var y = 0.0;
    for (var i = 0; i < laid.length; i++) {
      final lp = laid[i];
      var start = 0;
      var partTop = y;
      for (var j = 0; j < lp.lineHeights.length; j++) {
        final h = lp.lineHeights[j];
        if (y + h > contentH + 0.01 && y > 0) {
          if (j > start) {
            pages.last.parts.add(
              PagePart(
                para: i,
                firstLine: start,
                endLine: j,
                y: contentTop + partTop,
                height: y - partTop,
                paintOffset: lp.lineTops[start],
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
      pages.last.parts.add(
        PagePart(
          para: i,
          firstLine: start,
          endLine: lp.lineHeights.length,
          y: contentTop + partTop,
          height: y - partTop,
          paintOffset: lp.lineTops[start],
        ),
      );
      y += lp.spaceAfter;
    }
    return DocLayout._(doc, laid, pages);
  }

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
  void paintPage(Canvas canvas, int index) {
    canvas.drawRect(
      const Rect.fromLTWH(0, 0, pageW, pageH),
      Paint()..color = const Color(0xFFFFFFFF),
    );
    final left = doc.margins.left * ptPerCm;
    for (final part in pages[index].parts) {
      final lp = _paras[part.para];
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
            style: TextStyle(
              fontFamily: DocDefaults.defaultFont,
              fontSize: DocDefaults.fontSize,
              height: lineHeight,
              color: const Color(0xFF000000),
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
