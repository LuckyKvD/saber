import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:saber/data/doc_export.dart';
import 'package:saber/data/doc_images.dart';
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

class PageLayout {
  final parts = <PagePart>[];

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
    this.images,
  );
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

/// Gesetzte Kopf- oder Fußzeile.
class HfLayout {
  HfLayout(this.paras, this.ys, this.height);
  final List<LaidPara> paras;
  final List<double> ys;
  final double height;
}

typedef DocLayoutCache = Map<String, LaidPara>;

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

  static const pageW = 595.28;
  static const pageH = 841.89;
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

  /// Oberkante / Unterkante des Textbereichs auf Seite [page] (pt).
  double topOf(int page) => page == 0 ? _tops[0] : _tops[1];
  double bottomOf(int page) => page == 0 ? _bottoms[0] : _bottoms[1];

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
      color: Color(r.color ?? 0xFF000000),
      decoration: TextDecoration.combine([
        if (r.underline) TextDecoration.underline,
        if (r.strike) TextDecoration.lineThrough,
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

  static bool _hasTokens(List<dynamic> delta) {
    for (final op in delta) {
      if (op is Map && op['insert'] is String) {
        final t = op['insert'] as String;
        if (t.contains('{Seite')) return true;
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
      ..write('${p.align}|${p.header}|${p.list}|${p.indent}|$marker|${contentW.toStringAsFixed(2)}#');
    for (final r in p.runs) {
      key.write(
        '${r.text}\u0001${r.bold ? 1 : 0}${r.italic ? 1 : 0}${r.underline ? 1 : 0}${r.strike ? 1 : 0}'
        '${r.size}\u0001${r.font}\u0001${r.color}',
      );
      final id = r.image;
      if (id != null) {
        final im = images[id];
        key.write('\u0004$id:${im?.wPt}:${im?.hPt}:${im?.mode}');
      }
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
    final out = <LaidPara>[];
    final ys = <double>[];
    var y = 0.0;
    for (final p in parseDelta(delta)) {
      final q = DocPara()
        ..align = p.align
        ..header = p.header
        ..indent = p.indent;
      for (final r in p.runs) {
        q.runs.add(
          r.image != null
              ? r
              : r.withText(r.text.replaceAll('{Seite}', '$pageNo').replaceAll('{Seiten}', '$total')),
        );
      }
      final x = q.indent * DocDefaults.indentCm * ptPerCm;
      final lp = _laid(q, x, null, contentW, doc.images, _cache, null);
      out.add(lp);
      ys.add(y);
      y += lp.height;
    }
    return HfLayout(out, ys, y);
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

  static DocLayout build(FederDoc doc, {DocLayoutCache? cache}) {
    final m = doc.margins;
    final contentW = pageW - (m.left + m.right) * ptPerCm;
    final dparas = parseDelta(doc.delta);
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
      return pageH - (h.height > 0 ? math.max(base, headerDist + h.height + 8) : base);
    }

    final tops = [top(hdr(true)), top(hdr(false))];
    final bottoms = [bottom(ftr(true)), bottom(ftr(false))];

    final laid = <LaidPara>[];
    final starts = <int>[];
    final used = <String>{};
    final counters = <int, int>{};
    var off = 0;
    for (final p in dparas) {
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
      final lp = _laid(p, x, marker, contentW, doc.images, cache, used);
      laid.add(lp);
      starts.add(off);
      off += lp.length + 1;
    }
    if (cache != null && cache.length > used.length * 2 + 64) {
      cache.removeWhere((k, _) => !used.contains(k));
    }

    double topOf(int page) => page == 0 ? tops[0] : tops[1];
    double botOf(int page) => page == 0 ? bottoms[0] : bottoms[1];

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
        final pg = pages.length - 1;
        final contentH = botOf(pg) - topOf(pg);
        if (y + h > contentH + 0.01 && y > 0) {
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
        ),
      );
      y += spaceAfter;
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
        final pg = part.page;
        final px = (meta.hrel == 'page' ? 0.0 : left) + meta.x;
        final py = switch (meta.vrel) {
          'page' => meta.y,
          'margin' => topOf(pg) + meta.y,
          _ => part.y + meta.y,
        };
        final placed = PlacedImage(
          im.id,
          Rect.fromLTWH(px, py, meta.wPt, meta.hPt),
          meta.rot,
          starts[i] + im.offset,
          inline: false,
        );
        pages[pg].free.add(placed);
        freeByOffset[placed.docOffset] = (pg, placed);
      }
    }
    return DocLayout._(doc, laid, starts, pages, byPara, tops, bottoms, freeByOffset, cache);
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
    var length = 0;
    for (final r in p.runs) {
      final id = r.image;
      if (id != null) {
        final im = images[id];
        final free = im == null || im.isFree;
        var w = 0.0, h = 0.0;
        if (!free) {
          w = math.min(im.wPt, avail);
          h = im.hPt * (w / im.wPt);
        }
        spans.add(const WidgetSpan(child: SizedBox.shrink(), alignment: PlaceholderAlignment.bottom));
        dims.add(PlaceholderDimensions(size: Size(w, h), alignment: PlaceholderAlignment.bottom));
        refs.add((id, length, free));
        length += 1;
      } else {
        spans.add(TextSpan(text: r.text, style: _style(r, p)));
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
    tp.layout(maxWidth: avail);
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
      final rect = k < boxes.length ? boxes[k].toRect() : Rect.zero;
      imgs.add(InlineImg(r.$1, r.$2, rect, r.$3));
    }
    final listPad = p.list != null ? _listPad : 0.0;
    return LaidPara(tp, x, marker, x - listPad + 2, tops, hs, length, imgs);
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
      final r = im.rect.shift(Offset(left + lp.x, part.y - part.paintOffset));
      return (page: part.page, image: PlacedImage(im.id, r, meta.rot, docOffset, inline: true));
    }
    return null;
  }

  /// Bild unter dem Punkt [pt] auf Seite [page] (oberstes zuerst).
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
        final r = im.rect.shift(Offset(left + lp.x, part.y - part.paintOffset));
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
    final image = ImageStore.request(id, meta);
    canvas.save();
    if (rot != 0) {
      canvas.translate(r.center.dx, r.center.dy);
      canvas.rotate(rot * math.pi / 180);
      canvas.translate(-r.center.dx, -r.center.dy);
    }
    if (image == null) {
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
    final out = <PlacedImage>[];
    for (var i = 0; i < hf.paras.length; i++) {
      for (final im in hf.paras[i].images) {
        final meta = doc.images[im.id];
        if (!im.free || meta == null) continue;
        final x = (meta.hrel == 'page' ? 0.0 : left) + meta.x;
        final y = switch (meta.vrel) {
          'page' => meta.y,
          'margin' => doc.margins.top * ptPerCm + meta.y,
          _ => originY + hf.ys[i] + meta.y,
        };
        out.add(PlacedImage(im.id, Rect.fromLTWH(x, y, meta.wPt, meta.hPt), meta.rot, -1, inline: false));
      }
    }
    return out;
  }

  /// Gesetzte Kopf- (oder Fuß-)zeile für Seite [page].
  HfLayout hfLayoutFor(bool footer, int page) => _hfFor(footer, page);

  void _paintHf(Canvas canvas, HfLayout hf, double originY) {
    for (var i = 0; i < hf.paras.length; i++) {
      final lp = hf.paras[i];
      canvas.save();
      canvas.translate(left + lp.x, originY + hf.ys[i]);
      lp.tp.paint(canvas, Offset.zero);
      for (final im in lp.images) {
        if (!im.free) _drawImage(canvas, im.id, im.rect, doc.images[im.id]?.rot ?? 0);
      }
      canvas.restore();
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
  }) {
    canvas.drawRect(
      const Rect.fromLTWH(0, 0, pageW, pageH),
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
        Rect.fromLTWH(left + lp.x - 2, part.y, contentW - lp.x + 4, part.height + 1),
      );
      canvas.translate(left + lp.x, part.y - part.paintOffset);
      lp.tp.paint(canvas, Offset.zero);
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
        mp.paint(canvas, Offset(left + lp.markerX, part.y));
      }
    }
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
