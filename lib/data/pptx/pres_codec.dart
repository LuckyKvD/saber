import 'dart:convert';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:saber/data/feder_pack.dart';
import 'package:saber/data/pptx/pptx_model.dart';

/// Das eigene Format für Präsentationen (`.fpres`): JSON, Bilder nur einmal
/// gespeichert. Maße in Punkt.
abstract class PresCodec {
  /// Höchste verständliche Fassung. Fassung 2 (Masterfolie, Schriften,
  /// Übergänge) und 3 (Animationen, weitere Übergänge) werden nur geschrieben,
  /// wenn davon etwas vorkommt, Fassung 4 bei verknüpften Objekten: ältere
  /// Feder-Stände öffnen solche Dateien nicht, statt Teile zu verlieren.
  static const version = 4;

  /// Eine leere Präsentation im Format 16:9 mit einer Titelfolie.
  static PptxDeck blank() => PptxDeck(width: 960, height: 540, slides: [titleSlide()]);

  static PptxShape textBox(double x, double y, double w, double h, {double size = 24, bool bold = false, int align = 0, String anchor = 't'}) => PptxShape(
    kind: PptxKind.text,
    x: x,
    y: y,
    w: w,
    h: h,
    anchor: anchor,
    paras: [
      PptxPara([PptxRun('', size: size, bold: bold)], align: align),
    ],
  );

  static PptxSlide titleSlide() => PptxSlide(
    background: 0xFFFFFFFF,
    shapes: [
      textBox(80, 150, 800, 120, size: 44, bold: true, align: 1, anchor: 'b'),
      textBox(80, 300, 800, 80, size: 24, align: 1),
    ],
  );

  /// Neue Folie mit Überschrift und Textfeld.
  static PptxSlide contentSlide({int? background}) => PptxSlide(
    background: background ?? 0xFFFFFFFF,
    shapes: [
      textBox(50, 30, 860, 80, size: 36, bold: true, anchor: 'ctr'),
      textBox(50, 130, 860, 370, size: 24),
    ],
  );

  static String encode(PptxDeck deck) => _encode(deck, null);

  /// Inhalt, wie er gespeichert wird: ohne Bilder reines JSON, mit Bildern der Behälter.
  static Uint8List encodeBytes(PptxDeck deck) {
    final blobs = <Uint8List>[];
    final json = _encode(deck, blobs);
    return blobs.isEmpty ? Uint8List.fromList(utf8.encode(json)) : FederPack.pack(json, blobs);
  }

  static String _encode(PptxDeck deck, List<Uint8List>? blobs) {
    final media = <Object>[];
    final seen = <String, int>{};
    int? put(Uint8List? bytes) {
      if (bytes == null) return null;
      return seen.putIfAbsent(sha256.convert(bytes).toString(), () {
        if (blobs == null) {
          media.add(base64Encode(bytes));
        } else {
          blobs.add(bytes);
          media.add(blobs.length - 1);
        }
        return media.length - 1;
      });
    }

    Map<String, Object?> slide(PptxSlide s) => {
      if (s.background != null) 'bg': s.background,
      if (s.backgroundImage != null) 'bgi': put(s.backgroundImage),
      if (s.notes.isNotEmpty) 'n': s.notes,
      if (s.transition.isNotEmpty) 't': s.transition,
      if (s.transitionMs > 0) 'tm': s.transitionMs,
      's': [for (final o in s.shapes) _shape(o, put)],
    };
    final slides = [for (final s in deck.slides) slide(s)];
    final master = deck.master == null ? null : slide(deck.master!);
    bool fonts(PptxShape o) =>
        o.paras.any((p) => p.runs.any((r) => r.font != null)) ||
        (o.table?.rows.any((r) => r.cells.any((c) => c.paras.any((p) => p.runs.any((r) => r.font != null)))) ?? false);
    final newer = master != null || deck.slides.any((s) => s.transition.isNotEmpty || s.shapes.any(fonts));
    return jsonEncode({
      'fpres': [...deck.slides, ?deck.master].any((s) => s.shapes.any((o) => o.link.isNotEmpty))
          ? 4
          : deck.slides.any((s) => !const {'', 'fade', 'push', 'wipe'}.contains(s.transition) || s.shapes.any((o) => o.anim.isNotEmpty))
          ? 3
          : (newer ? 2 : 1),
      'w': deck.width,
      'h': deck.height,
      'media': media,
      'slides': slides,
      if (master != null) 'master': master,
    });
  }

  static Map<String, Object?> _shape(PptxShape o, int? Function(Uint8List?) put) => {
    'k': o.kind.name,
    'x': o.x,
    'y': o.y,
    'w': o.w,
    'h': o.h,
    if (o.rot != 0) 'r': o.rot,
    if (o.fill != null) 'f': o.fill,
    if (o.line != null) 'l': o.line,
    if (o.lineWidth != 1) 'lw': o.lineWidth,
    if (o.geom != 'rect') 'g': o.geom,
    if (o.anchor != 't') 'a': o.anchor,
    'ins': o.insets,
    if (o.paras.isNotEmpty) 'p': [for (final p in o.paras) _para(p)],
    if (o.image != null) 'img': put(o.image),
    if (o.table != null)
      'tb': {
        'cw': o.table!.colWidths,
        'rows': [
          for (final r in o.table!.rows)
            {
              'h': r.height,
              'c': [
                for (final c in r.cells)
                  {
                    'p': [for (final p in c.paras) _para(p)],
                    if (c.fill != null) 'f': c.fill,
                    if (c.span != 1) 's': c.span,
                    if (c.skip) 'x': true,
                  },
              ],
            },
        ],
      },
    if (o.label != null) 'lb': o.label,
    if (o.anim.isNotEmpty) 'an': o.anim,
    if (o.animMs > 0) 'am': o.animMs,
    if (o.link.isNotEmpty) 'ln': o.link,
  };

  static Map<String, Object?> _para(PptxPara p) => {
    if (p.align != 0) 'al': p.align,
    if (p.bullet != null) 'bu': p.bullet,
    if (p.level != 0) 'lv': p.level,
    'r': [
      for (final r in p.runs)
        {
          't': r.text,
          if (r.bold) 'b': true,
          if (r.italic) 'i': true,
          if (r.underline) 'u': true,
          's': r.size,
          'c': r.color,
          if (r.font != null) 'fn': r.font,
        },
    ],
  };

  /// Wirft [PptxException], wenn die Datei beschädigt ist oder aus einer
  /// neueren Version stammt. So wird nie etwas Unverstandenes überschrieben.
  static PptxDeck decodeBytes(Uint8List bytes) {
    if (!FederPack.isPacked(bytes)) return decode(utf8.decode(bytes, allowMalformed: true));
    final ({String json, List<Uint8List> blobs}) p;
    try {
      p = FederPack.unpack(bytes);
    } on FormatException {
      throw PptxException('Die Präsentation ist beschädigt und wird nicht geöffnet.');
    }
    return decode(p.json, p.blobs);
  }

  static PptxDeck decode(String text, [List<Uint8List> blobs = const []]) {
    try {
      final j = jsonDecode(text) as Map<String, dynamic>;
      final v = j['fpres'] as int;
      if (v > version) throw PptxException('Die Präsentation stammt aus einer neueren Feder-Version.');
      final media = [for (final m in j['media'] as List) m is int ? Uint8List.fromList(blobs[m]) : base64Decode(m as String)];
      Uint8List? get(Object? i) => i == null ? null : media[i as int];
      PptxSlide read(Map<String, dynamic> s) => PptxSlide(
        background: s['bg'] as int?,
        backgroundImage: get(s['bgi']),
        notes: s['n'] as String? ?? '',
        transition: s['t'] as String? ?? '',
        transitionMs: (s['tm'] as num?)?.toInt() ?? 0,
        shapes: [for (final o in (s['s'] as List).cast<Map<String, dynamic>>()) _readShape(o, get)],
      );
      final slides = [for (final s in (j['slides'] as List).cast<Map<String, dynamic>>()) read(s)];
      final master = j['master'] as Map<String, dynamic>?;
      if (slides.isEmpty) throw PptxException('Die Präsentation enthält keine Folien.');
      return PptxDeck(width: _n(j['w']), height: _n(j['h']), slides: slides, master: master == null ? null : read(master));
    } on PptxException {
      rethrow;
    } catch (_) {
      throw PptxException('Die Präsentation ist beschädigt und wird nicht geöffnet.');
    }
  }

  static double _n(Object? v) => (v as num).toDouble();

  static PptxShape _readShape(Map<String, dynamic> o, Uint8List? Function(Object?) get) {
    final tb = o['tb'] as Map<String, dynamic>?;
    return PptxShape(
      kind: PptxKind.values.byName(o['k'] as String),
      x: _n(o['x']),
      y: _n(o['y']),
      w: _n(o['w']),
      h: _n(o['h']),
      rot: o['r'] == null ? 0 : _n(o['r']),
      fill: o['f'] as int?,
      line: o['l'] as int?,
      lineWidth: o['lw'] == null ? 1 : _n(o['lw']),
      geom: o['g'] as String? ?? 'rect',
      anchor: o['a'] as String? ?? 't',
      insets: [for (final v in o['ins'] as List) _n(v)],
      paras: [for (final p in (o['p'] as List? ?? const [])) _readPara(p as Map<String, dynamic>)],
      image: get(o['img']),
      table: tb == null
          ? null
          : PptxTable(
              [for (final v in tb['cw'] as List) _n(v)],
              [
                for (final r in (tb['rows'] as List).cast<Map<String, dynamic>>())
                  PptxRow(_n(r['h']), [
                    for (final c in (r['c'] as List).cast<Map<String, dynamic>>())
                      PptxCell(
                        [for (final p in c['p'] as List) _readPara(p as Map<String, dynamic>)],
                        fill: c['f'] as int?,
                        span: c['s'] as int? ?? 1,
                        skip: c['x'] == true,
                      ),
                  ]),
              ],
            ),
      label: o['lb'] as String?,
      anim: o['an'] as String? ?? '',
      animMs: (o['am'] as num?)?.toInt() ?? 0,
      link: o['ln'] as String? ?? '',
    );
  }

  static PptxPara _readPara(Map<String, dynamic> p) => PptxPara(
    [
      for (final r in (p['r'] as List).cast<Map<String, dynamic>>())
        PptxRun(r['t'] as String, bold: r['b'] == true, italic: r['i'] == true, underline: r['u'] == true, size: _n(r['s']), color: r['c'] as int, font: r['fn'] as String?),
    ],
    align: p['al'] as int? ?? 0,
    bullet: p['bu'] as String?,
    level: p['lv'] as int? ?? 0,
  );
}
