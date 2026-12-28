/// Textfelder und Formen in Feder-Dokumenten.
class DocShape {
  DocShape({
    this.kind = 'textbox',
    this.fill,
    this.line = 0xFF000000,
    this.lineWidth = 0.75,
    this.text = '',
    this.size = 11,
    this.color = 0xFF000000,
    this.bold = false,
    this.italic = false,
    this.align = 'left',
    this.flip = false,
  });

  /// `textbox`, `rect`, `round`, `ellipse`, `triangle`, `diamond`, `arrow`,
  /// `line` oder `lineArrow`.
  String kind;

  /// Farben als 0xAARRGGBB; `null` = keine Füllung bzw. keine Linie.
  int? fill, line;
  double lineWidth;

  /// Text ohne Zwischenformatierung; Zeilen durch `\n` getrennt.
  String text;
  double size;
  int color;
  bool bold, italic;

  /// `left`, `center` oder `right`.
  String align;

  /// Schräge Linie von unten links nach oben rechts.
  bool flip;

  bool get isLine => kind == 'line' || kind == 'lineArrow';

  /// Textfelder und Formen, in der Reihenfolge des Einfügemenüs.
  static const kinds = <String, String>{
    'textbox': 'Textfeld',
    'rect': 'Rechteck',
    'round': 'Abgerundetes Rechteck',
    'ellipse': 'Ellipse',
    'triangle': 'Dreieck',
    'diamond': 'Raute',
    'arrow': 'Blockpfeil',
    'line': 'Linie',
    'lineArrow': 'Pfeillinie',
  };

  /// Eckpunkte (0 bis 1) der eckigen Formen, sonst `null`.
  static List<(double, double)>? outline(String kind) => switch (kind) {
    'triangle' => const [(0.5, 0), (1, 1), (0, 1)],
    'diamond' => const [(0.5, 0), (1, 0.5), (0.5, 1), (0, 0.5)],
    'arrow' => const [(0, 0.25), (0.6, 0.25), (0.6, 0), (1, 0.5), (0.6, 1), (0.6, 0.75), (0, 0.75)],
    _ => null,
  };

  /// Neue Form mit üblichen Vorgaben.
  static DocShape create(String kind) => switch (kind) {
    'textbox' => DocShape(),
    'line' || 'lineArrow' => DocShape(kind: kind, lineWidth: 1.5),
    _ => DocShape(kind: kind, fill: 0xFFDBEAFE, line: 0xFF1D4ED8, align: 'center'),
  };

  DocShape copy() => DocShape.fromJson(toJson());

  Map<String, dynamic> toJson() => {
    'k': kind,
    if (fill != null) 'f': fill,
    if (line != null) 'l': line,
    'lw': lineWidth,
    if (text.isNotEmpty) 't': text,
    's': size,
    'c': color,
    if (bold) 'b': true,
    if (italic) 'i': true,
    'a': align,
    if (flip) 'fl': true,
  };

  static DocShape fromJson(Map<String, dynamic> j) => DocShape(
    kind: kinds.containsKey(j['k']) ? j['k'] as String : 'rect',
    fill: j['f'] as int?,
    line: j['l'] as int?,
    lineWidth: (j['lw'] as num?)?.toDouble() ?? 0.75,
    text: (j['t'] as String?) ?? '',
    size: (j['s'] as num?)?.toDouble() ?? 11,
    color: (j['c'] as int?) ?? 0xFF000000,
    bold: j['b'] == true,
    italic: j['i'] == true,
    align: (j['a'] as String?) ?? 'left',
    flip: j['fl'] == true,
  );
}
