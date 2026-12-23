import 'dart:typed_data';

/// Ein Textabschnitt mit einheitlicher Formatierung (Größe in Punkt, Farbe als 0xAARRGGBB).
class PptxRun {
  const PptxRun(
    this.text, {
    this.bold = false,
    this.italic = false,
    this.underline = false,
    this.size = 18,
    this.color = 0xFF000000, this.font,
  });
  final String text;
  final bool bold;
  final bool italic;
  final bool underline;
  final double size;
  final int color;

  /// Schriftfamilie (in Feder enthaltene Schrift), `null` = Standard.
  final String? font;

  PptxRun copyWith({String? text, bool? bold, bool? italic, double? size, int? color, String? font, bool clearFont = false}) => PptxRun(
    text ?? this.text,
    bold: bold ?? this.bold,
    italic: italic ?? this.italic,
    underline: underline,
    size: size ?? this.size,
    color: color ?? this.color,
    font: clearFont ? null : font ?? this.font,
  );
}

class PptxPara {
  const PptxPara(this.runs, {this.align = 0, this.bullet, this.level = 0});
  final List<PptxRun> runs;

  /// 0 links, 1 zentriert, 2 rechts, 3 Blocksatz.
  final int align;
  final String? bullet;
  final int level;

  String get text => runs.map((r) => r.text).join();
}

class PptxCell {
  const PptxCell(this.paras, {this.fill, this.span = 1, this.skip = false});
  final List<PptxPara> paras;
  final int? fill;
  final int span;

  /// Von einer links stehenden verbundenen Zelle überdeckt.
  final bool skip;
}

class PptxRow {
  const PptxRow(this.height, this.cells);
  final double height;
  final List<PptxCell> cells;
}

class PptxTable {
  const PptxTable(this.colWidths, this.rows);
  final List<double> colWidths;
  final List<PptxRow> rows;
}

enum PptxKind { text, image, shape, table, unsupported }

/// Ein Objekt auf einer Folie. Maße in Punkt (1/72 Zoll) auf der Folienfläche.
class PptxShape {
  PptxShape({
    required this.kind,
    required this.x,
    required this.y,
    required this.w,
    required this.h,
    this.rot = 0,
    this.fill,
    this.line,
    this.lineWidth = 1,
    this.geom = 'rect',
    this.paras = const [],
    this.anchor = 't',
    this.insets = const [7.2, 3.6, 7.2, 3.6],
    this.image,
    this.table,
    this.label,
    this.anim = '', this.animMs = 0,
    this.link = '',
  });

  final PptxKind kind;
  final double x, y, w, h;

  /// Drehung in Grad.
  final double rot;
  final int? fill;
  final int? line;
  final double lineWidth;

  /// rect, roundRect, ellipse oder line.
  final String geom;
  final List<PptxPara> paras;

  /// t, ctr oder b.
  final String anchor;

  /// links, oben, rechts, unten in Punkt.
  final List<double> insets;
  final Uint8List? image;
  final PptxTable? table;
  final String? label;

  /// Einblenden beim Vortrag, je Antippen eines: '', 'appear', 'fade',
  /// 'fly' (von links), 'rise' (von unten), 'zoom' oder 'pixel'.
  final String anim;

  /// Dauer der Einblendung in Millisekunden, 0 = übliche Dauer.
  final int animMs;

  /// Verknüpfte Quelle (Feder-Dokument oder -Tabelle), leer = eigener Inhalt.
  final String link;

  PptxShape copyWith({double? x, double? y, double? w, double? h, int? fill, bool clearFill = false, List<PptxPara>? paras, PptxTable? table, String? anim, int? animMs, String? link}) => PptxShape(
    kind: kind,
    x: x ?? this.x,
    y: y ?? this.y,
    w: w ?? this.w,
    h: h ?? this.h,
    rot: rot,
    fill: clearFill ? null : fill ?? this.fill,
    line: line,
    lineWidth: lineWidth,
    geom: geom,
    paras: paras ?? this.paras,
    anchor: anchor,
    insets: insets,
    image: image,
    table: table ?? this.table,
    label: label,
    anim: anim ?? this.anim,
    animMs: animMs ?? this.animMs,
    link: link ?? this.link,
  );

  bool get hasText => paras.any((p) => p.text.trim().isNotEmpty);
}

class PptxSlide {
  PptxSlide({required this.shapes, this.background, this.backgroundImage, this.notes = '', this.transition = '', this.transitionMs = 0});
  final List<PptxShape> shapes;
  final int? background;
  final Uint8List? backgroundImage;
  final String notes;

  /// Übergang beim Wechsel auf diese Folie: '', 'fade', 'push', 'wipe', 'cube',
  /// 'page', 'fallin' oder 'fallout'.
  final String transition;

  /// Dauer des Übergangs in Millisekunden, 0 = übliche Dauer.
  final int transitionMs;

  /// Eine geänderte Kopie. Mit [background] entfällt ein Hintergrundbild.
  PptxSlide copyWith({List<PptxShape>? shapes, int? background, String? notes, String? transition, int? transitionMs, bool clearBackground = false}) => PptxSlide(
    shapes: shapes ?? this.shapes,
    background: clearBackground ? null : background ?? this.background,
    backgroundImage: background == null && !clearBackground ? backgroundImage : null,
    notes: notes ?? this.notes,
    transition: transition ?? this.transition,
    transitionMs: transitionMs ?? this.transitionMs,
  );

  /// Der erste Text, der wie eine Überschrift aussieht (für Titelzeile und Tests).
  String get title {
    for (final s in shapes) {
      if (s.kind == PptxKind.text && s.hasText) return s.paras.map((p) => p.text).join(' ').trim();
    }
    return '';
  }
}

class PptxDeck {
  PptxDeck({required this.width, required this.height, required this.slides, this.notes = const [], this.master});
  final double width;
  final double height;
  final List<PptxSlide> slides;

  /// Hinweise, was nicht dargestellt werden konnte.
  final List<String> notes;

  /// Masterfolie: liegt hinter jeder Folie. Folien ohne eigenen Hintergrund erben ihren.
  final PptxSlide? master;

  /// Die Folie so, wie sie zu sehen ist.
  PptxSlide effective(PptxSlide s) {
    final m = master;
    if (m == null || identical(s, m)) return s;
    final own = s.background != null || s.backgroundImage != null;
    return PptxSlide(
      shapes: [...m.shapes, ...s.shapes],
      background: own ? s.background : m.background,
      backgroundImage: own ? s.backgroundImage : m.backgroundImage,
      notes: s.notes,
      transition: s.transition,
      transitionMs: s.transitionMs,
    );
  }
}

class PptxException implements Exception {
  PptxException(this.message);
  final String message;
  @override
  String toString() => message;
}
