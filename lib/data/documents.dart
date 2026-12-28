import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:saber/data/doc_styles.dart';
import 'package:logging/logging.dart';
import 'package:saber/data/doc_shape.dart';
import 'package:saber/data/feder_pack.dart';
import 'package:saber/data/file_manager/file_manager.dart';

/// Seitenränder in Zentimetern.
class DocMargins {
  const DocMargins({
    this.top = 2.5,
    this.bottom = 2.0,
    this.left = 2.5,
    this.right = 2.0,
  });

  final double top, bottom, left, right;

  DocMargins copyWith({double? top, double? bottom, double? left, double? right}) =>
      DocMargins(
        top: top ?? this.top,
        bottom: bottom ?? this.bottom,
        left: left ?? this.left,
        right: right ?? this.right,
      );

  List<double> toJson() => [top, bottom, left, right];

  static DocMargins fromJson(Object? json) {
    if (json is List && json.length == 4) {
      final v = [for (final e in json) (e as num).toDouble()];
      return DocMargins(top: v[0], bottom: v[1], left: v[2], right: v[3]);
    }
    return const DocMargins();
  }
}

/// Ein Bild im Dokument. Die Bytes liegen im Dokument selbst (damit sind sie
/// mit dem Dokument verschlüsselt, synchronisiert und gesichert).
class DocImage {
  DocImage({
    required this.data,
    required this.ext,
    required this.wPt,
    required this.hPt,
    this.rot = 0,
    this.mode = 'inline',
    this.hrel = 'margin',
    this.vrel = 'para',
    this.x = 0,
    this.y = 0,
    this.rows,
    this.shape,
  });

  /// Gesetzt, wenn dieses Objekt eine Tabelle ist (statt eines Bildes): ihre
  /// Zeilen. Breite [wPt] bestimmt der Benutzer, die Höhe [hPt] ergibt sich beim
  /// Setzen aus dem Inhalt.
  List<DocTableRow>? rows;

  bool get isTable => rows != null;

  /// Gesetzt, wenn dieses Objekt ein Textfeld oder eine Form ist; [data] ist dann leer.
  DocShape? shape;

  /// JPEG- oder PNG-Bytes.
  Uint8List data;
  String ext; // jpg | png

  /// Größe in Punkt (ohne Drehung).
  double wPt, hPt;

  /// Drehung in Grad.
  double rot;

  /// `inline` = wie ein Zeichen im Text, `free` = frei platziert ohne Umfluss,
  /// `wrap` = frei platziert, Text läuft links/rechts herum,
  /// `tb` = frei platziert, Text steht nur oberhalb und unterhalb.
  String mode;

  /// Bezug bei freier Platzierung: waagerecht `page`|`margin`, senkrecht
  /// `page`|`margin`|`para`. [x], [y] sind Abstände in Punkt.
  String hrel, vrel;
  double x, y;

  bool get isFree => mode != 'inline';

  /// Ob der Text dem Bild ausweicht.
  bool get wrapsText => mode == 'wrap' || mode == 'tb';

  /// Mit [blobs] wandert das Bild unverändert in den Behälter, im JSON steht nur seine Nummer.
  Map<String, dynamic> toJson([List<Uint8List>? blobs]) => {
    if (shape != null)
      'sh': shape!.toJson()
    else if (blobs == null)
      'd': base64Encode(data)
    else
      'db': (blobs..add(data)).length - 1,
    'e': ext,
    'w': wPt,
    'h': hPt,
    if (rot != 0) 'r': rot,
    'm': mode,
    'hr': hrel,
    'vr': vrel,
    'x': x,
    'y': y,
    if (rows != null) 'tb': [for (final r in rows!) r.toMap()],
  };

  static DocImage fromJson(Map<String, dynamic> j, [List<Uint8List> blobs = const []]) => DocImage(
    shape: j['sh'] is Map ? DocShape.fromJson((j['sh'] as Map).cast<String, dynamic>()) : null,
    data: j['sh'] is Map
        ? Uint8List(0)
        : j['db'] is int
        ? Uint8List.fromList(blobs[j['db'] as int])
        : base64Decode(j['d'] as String),
    ext: (j['e'] as String?) ?? 'jpg',
    wPt: (j['w'] as num).toDouble(),
    hPt: (j['h'] as num).toDouble(),
    rot: (j['r'] as num?)?.toDouble() ?? 0,
    mode: (j['m'] as String?) ?? 'inline',
    hrel: (j['hr'] as String?) ?? 'margin',
    vrel: (j['vr'] as String?) ?? 'para',
    x: (j['x'] as num?)?.toDouble() ?? 0,
    y: (j['y'] as num?)?.toDouble() ?? 0,
    rows: j['tb'] == null
        ? null
        : [for (final r in (j['tb'] as List)) DocTableRow.fromMap((r as Map).cast<String, dynamic>())],
  );
}

/// Ein Federstrich der Zeichenebene (Unterschrift, Markierung). Koordinaten in
/// Punkt, bezogen auf die Seite (A4, 595,28 x 841,89).
class DocStroke {
  DocStroke({required this.color, required this.w, required this.marker, required this.pts});

  /// ARGB ohne Transparenz; Markierer werden beim Zeichnen durchscheinend.
  final int color;
  final double w;
  final bool marker;

  /// x0, y0, x1, y1, …
  final List<double> pts;

  Map<String, dynamic> toJson() => {
    'c': color,
    'w': w,
    if (marker) 'm': 1,
    'p': [for (final v in pts) (v * 10).round() / 10],
  };

  static DocStroke fromJson(Map<String, dynamic> j) => DocStroke(
    color: (j['c'] as num).toInt(),
    w: (j['w'] as num).toDouble(),
    marker: j['m'] == 1,
    pts: [for (final v in (j['p'] as List)) (v as num).toDouble()],
  );
}

/// Art der Bild-Einbettung im Quill-Delta.
const docImageEmbed = 'fimg';

/// Harter Seitenumbruch: eigener Absatz mit genau dieser Einbettung; danach beginnt eine neue Seite.
const docBreakEmbed = 'fbreak';

/// Inhaltsverzeichnis: Marke in der Überschriftszeile des Verzeichnisses; der Wert ist die
/// Zahl der Eintragszeilen darunter (siehe doc_toc.dart).
const docTocEmbed = 'ftoc';

/// Fußnote: Einbettung im Text, Wert = Fußnotentext. Die Nummer ergibt sich aus der Reihenfolge.
const docFootnoteEmbed = 'ffn';

/// Kommentar: Einbettung (Marke) im Text, Wert = `Autor\u001FText`, siehe [docComment].
const docCommentEmbed = 'fcm';

({String author, String text}) docComment(String value) {
  final i = value.indexOf('\u001F');
  return i < 0 ? (author: '', text: value) : (author: value.substring(0, i), text: value.substring(i + 1));
}

String docCommentValue(String author, String text) => '$author\u001F$text';

/// Stichwort für das Stichwortverzeichnis: Einbettung (unsichtbar) an der Fundstelle, Wert = Stichwort.
const docIndexEmbed = 'fidx';

/// Marke des Stichwortverzeichnisses (Wert = Zahl der Eintragszeilen darunter), wie [docTocEmbed].
const docIndexListEmbed = 'fidxl';

/// Art der Tabellenzeilen-Einbettung im Quill-Delta. Eine Tabelle besteht aus
/// aufeinanderfolgenden Absätzen mit je einer solchen Zeile (gleiche `t`-ID);
/// jede Zeile ist damit eine Einheit für den Seitenumbruch.
const docRowEmbed = 'frow';

/// Eine Tabellenzeile: Spaltenbreiten (Anteile) und der Inhalt jeder Zelle
/// als Quill-Delta.
class DocTableRow {
  DocTableRow({
    required this.table,
    required this.widths,
    required this.cells,
    this.header = false,
    this.minH = 0,
    this.src,
  });

  /// Verknüpfung mit einer Feder-Tabelle (`p` Pfad, `si` Blattnummer, `n` Blattname,
  /// `r` Bereich, `h` Kopfzeile 1/0); `null` = reine Momentaufnahme.
  final Map<String, dynamic>? src;

  /// Gemeinsame ID aller Zeilen einer Tabelle.
  final String table;
  final List<double> widths;
  final List<List<dynamic>> cells;
  final bool header;

  /// Mindesthöhe der Zeile in Punkt (0 = nach Inhalt).
  final double minH;

  static final _parsed = <String, DocTableRow>{};

  /// Leere Zeile mit [cols] gleich breiten Spalten.
  factory DocTableRow.empty(String table, int cols, {bool header = false}) => DocTableRow(
    table: table,
    widths: List.filled(cols, 1.0 / cols),
    cells: List.generate(cols, (_) => <dynamic>[]),
    header: header,
  );

  factory DocTableRow.parse(String s) {
    final hit = _parsed[s];
    if (hit != null) return hit;
    DocTableRow row;
    try {
      final j = jsonDecode(s) as Map<String, dynamic>;
      final cells = [
        for (final c in (j['c'] as List)) List<dynamic>.from(c as List),
      ];
      var widths = [for (final w in (j['w'] as List)) (w as num).toDouble()];
      if (cells.isEmpty) cells.add(<dynamic>[]);
      if (widths.length != cells.length) widths = List.filled(cells.length, 1.0 / cells.length);
      row = DocTableRow(
        table: '${j['t']}',
        widths: widths,
        cells: cells,
        header: j['h'] == 1,
        minH: (j['mh'] as num?)?.toDouble() ?? 0,
        src: j['src'] is Map ? Map<String, dynamic>.from(j['src'] as Map) : null,
      );
    } catch (_) {
      row = DocTableRow.empty('?', 1);
    }
    if (_parsed.length > 2000) _parsed.clear();
    return _parsed[s] = row;
  }

  Map<String, dynamic> toMap() => {
    't': table,
    'w': widths,
    'c': cells,
    if (header) 'h': 1,
    if (minH > 0) 'mh': minH,
    if (src != null) 'src': src,
  };

  /// Umkehrung von [toMap].
  static DocTableRow fromMap(Map<String, dynamic> j) => DocTableRow.parse(jsonEncode(j));

  String? _enc;

  String encode() => _enc ??= jsonEncode(toMap());

  DocTableRow copyWith({
    List<double>? widths,
    List<List<dynamic>>? cells,
    bool? header,
    double? minH,
    bool clearSrc = false,
  }) => DocTableRow(
    table: table,
    widths: widths ?? this.widths,
    cells: cells ?? this.cells,
    header: header ?? this.header,
    minH: minH ?? this.minH,
    src: clearSrc ? null : src,
  );
}

/// Alle Bild-IDs, die in [delta] vorkommen.
Set<String> docImageIds(List<dynamic> delta) {
  final out = <String>{};
  for (final op in delta) {
    if (op is Map && op['insert'] is Map) {
      final id = (op['insert'] as Map)[docImageEmbed];
      if (id is String) out.add(id);
    }
  }
  return out;
}

/// Delta für einen einfachen Text (z. B. umgewandelte alte Kopfzeile).
List<dynamic> textDelta(String text, {String? align, double? size}) => text.isEmpty
    ? const []
    : [
        {
          'insert': text,
          if (size != null) 'attributes': {'size': '${size.round()}'},
        },
        {
          'insert': '\n',
          if (align != null) 'attributes': {'align': align},
        },
      ];

/// Inhalt eines Feder-Dokuments: Quill-Delta, Seitenränder, Kopf-/Fußzeilen
/// (ebenfalls Deltas) und Bilder.
class FederDoc {
  FederDoc({
    List<dynamic>? delta,
    this.margins = const DocMargins(),
    List<dynamic>? header,
    List<dynamic>? headerFirst,
    List<dynamic>? footer,
    List<dynamic>? footerFirst,
    this.firstDiff = false,
    Map<String, DocImage>? images,
    Map<int, List<DocStroke>>? ink,
  }) : ink = ink ?? <int, List<DocStroke>>{},
       delta = delta ?? const [],
       header = header ?? const [],
       headerFirst = headerFirst ?? const [],
       footer = footer ?? const [],
       footerFirst = footerFirst ?? const [],
       images = images ?? <String, DocImage>{};

  List<dynamic> delta;
  DocMargins margins;

  /// Kopf-/Fußzeile (Deltas); `{Seite}`, `{Seiten}` und `{Tagesdatum}` werden ersetzt.
  /// Die `…First`-Varianten gelten für Seite 1, wenn [firstDiff] gesetzt ist.
  List<dynamic> header, headerFirst, footer, footerFirst;
  bool firstDiff;
  Map<String, DocImage> images;

  /// Änderungsverfolgung: eigene Eingaben werden aufgezeichnet.
  bool trackChanges = false;

  /// Spalten (1–3), Abstand in cm und wie viele Absätze am Anfang über die ganze Breite gehen.
  int columns = 1;
  double colGap = 1.25;
  int colSpan = 0;

  /// Formatvorlagen: Kennung → Vorlage.
  Map<String, DocStyle> styles = <String, DocStyle>{};

  /// Zeichenebene: Striche je Seitennummer (ab 0).
  Map<int, List<DocStroke>> ink;

  bool get hasInk => ink.values.any((l) => l.isNotEmpty);

  /// Seitenmaße in Punkt (Hochformat A4 ist Standard; breiter als hoch = Querformat).
  double pageW = a4W, pageH = a4H;
  static const a4W = 595.28, a4H = 841.89;
  static const minSide = 200.0, maxSide = 2400.0;

  /// Setzt die Seitenmaße; fast genau A4 wird zu A4.
  void setPage(double w, double h) {
    double side(double v) => v.clamp(minSide, maxSide).toDouble();
    double snap(double v) => (v - a4W).abs() < 6 ? a4W : ((v - a4H).abs() < 6 ? a4H : side(v));
    pageW = snap(w);
    pageH = snap(h);
  }

  /// Gleiches Dokument mit anderem Text (teilt Kopfzeilen und Bilder).
  FederDoc withDelta(List<dynamic> d) => FederDoc(
    delta: d,
    margins: margins,
    header: header,
    headerFirst: headerFirst,
    footer: footer,
    footerFirst: footerFirst,
    firstDiff: firstDiff,
    images: images,
    ink: ink,
  )
    ..setPage(pageW, pageH)
    ..trackChanges = trackChanges
    ..columns = columns
    ..colGap = colGap
    ..colSpan = colSpan
    ..styles = styles;

  /// Kopie für ein neues Dokument aus einer Vorlage: `{Datum}` (und im Text auch
  /// `{Tagesdatum}`) wird durch das heutige Datum ersetzt.
  FederDoc instantiate([DateTime? now]) {
    final t = now ?? DateTime.now();
    String two(int n) => n.toString().padLeft(2, '0');
    final date = '${two(t.day)}.${two(t.month)}.${t.year}';
    final copy = FederDoc.fromJsonString(toJsonString());
    // Im Text gelten {Datum} und {Tagesdatum} (Groß-/Kleinschreibung egal) als
    // Datum der Anlage; in Kopf-/Fußzeilen bleibt {Tagesdatum} ein lebendes Feld.
    final bodyRe = RegExp(r'\{(?:Tages)?datum\}', caseSensitive: false);
    final hfRe = RegExp(r'\{datum\}', caseSensitive: false);
    List<dynamic> fix(List<dynamic> d, RegExp re) => [
      for (final op in d)
        if (op is Map && op['insert'] is String)
          {...op, 'insert': (op['insert'] as String).replaceAll(re, date)}
        else
          op,
    ];
    copy.delta = fix(copy.delta, bodyRe);
    copy.header = fix(copy.header, hfRe);
    copy.headerFirst = fix(copy.headerFirst, hfRe);
    copy.footer = fix(copy.footer, hfRe);
    copy.footerFirst = fix(copy.footerFirst, hfRe);
    return copy;
  }

  /// Entfernt Bilder, die nirgends mehr vorkommen.
  void pruneImages() {
    final used = {
      ...docImageIds(delta),
      ...docImageIds(header),
      ...docImageIds(headerFirst),
      ...docImageIds(footer),
      ...docImageIds(footerFirst),
    };
    images.removeWhere((k, _) => !used.contains(k));
  }

  String toJsonString() => _encode(null);

  /// Inhalt, wie er gespeichert wird: ohne Bilder reines JSON, mit Bildern der Behälter.
  Uint8List toBytes() {
    final blobs = <Uint8List>[];
    final json = _encode(blobs);
    return blobs.isEmpty ? Uint8List.fromList(utf8.encode(json)) : FederPack.pack(json, blobs);
  }

  static FederDoc fromBytes(Uint8List bytes) {
    if (!FederPack.isPacked(bytes)) return fromJsonString(utf8.decode(bytes));
    final p = FederPack.unpack(bytes);
    return fromJsonString(p.json, p.blobs);
  }

  String _encode(List<Uint8List>? blobs) => jsonEncode({
    'v': 2,
    'm': margins.toJson(),
    if (pageW != a4W || pageH != a4H) 'pg': [pageW, pageH],
    'd': delta,
    if (header.isNotEmpty) 'hd': header,
    if (headerFirst.isNotEmpty) 'h1': headerFirst,
    if (footer.isNotEmpty) 'fd': footer,
    if (footerFirst.isNotEmpty) 'f1': footerFirst,
    if (firstDiff) 'fx': true,
    if (trackChanges) 'tc': true,
    if (columns > 1) 'co': [columns, colGap, colSpan],
    if (styles.isNotEmpty) 'st': {for (final e in styles.entries) e.key: e.value.toJson()},
    if (images.isNotEmpty) 'im': {for (final e in images.entries) e.key: e.value.toJson(blobs)},
    if (hasInk)
      'ik': {
        for (final e in ink.entries)
          if (e.value.isNotEmpty) '${e.key}': [for (final st in e.value) st.toJson()],
      },
  });

  static List<dynamic> _list(Object? o) => o is List ? List<dynamic>.from(o) : const [];

  static FederDoc fromJsonString(String source, [List<Uint8List> blobs = const []]) {
    final json = jsonDecode(source) as Map<String, dynamic>;
    // Alte Fassung (v1): Kopf-/Fußzeile waren einfache Texte.
    final oldH = json['h'];
    final oldF = json['f'];
    final im = <String, DocImage>{};
    final raw = json['im'];
    if (raw is Map) {
      for (final e in raw.entries) {
        im['${e.key}'] = DocImage.fromJson((e.value as Map).cast<String, dynamic>(), blobs);
      }
    }
    final inkOut = <int, List<DocStroke>>{};
    final rawInk = json['ik'];
    if (rawInk is Map) {
      for (final e in rawInk.entries) {
        final page = int.tryParse('${e.key}');
        if (page == null || e.value is! List) continue;
        inkOut[page] = [
          for (final st in (e.value as List)) DocStroke.fromJson((st as Map).cast<String, dynamic>()),
        ];
      }
    }
    final pg = json['pg'];
    final doc = FederDoc(
      ink: inkOut,
      delta: _list(json['d']),
      margins: DocMargins.fromJson(json['m']),
      header: oldH is String ? textDelta(oldH, align: 'center', size: 9) : _list(json['hd']),
      headerFirst: _list(json['h1']),
      footer: oldF is String ? textDelta(oldF, align: 'center', size: 9) : _list(json['fd']),
      footerFirst: _list(json['f1']),
      firstDiff: json['fx'] == true,
      images: im,
    );
    doc.trackChanges = json['tc'] == true;
    final co = json['co'];
    if (co is List && co.length >= 3) {
      doc
        ..columns = (co[0] as num).toInt().clamp(1, 3)
        ..colGap = (co[1] as num).toDouble()
        ..colSpan = (co[2] as num).toInt();
    }
    final st = json['st'];
    if (st is Map) doc.styles = {for (final e in st.entries) '${e.key}': DocStyle.fromJson(e.value)};
    if (pg is List && pg.length == 2) doc.setPage((pg[0] as num).toDouble(), (pg[1] as num).toDouble());
    return doc;
  }
}

/// Feder-Dokumente (Textverarbeitung): `/Dokumente/…/Name.fdoc`. Verschlüsselung,
/// Nextcloud-Sync und Sicherung laufen wie bei allen anderen Dateien.
abstract class Documents {
  static final _log = Logger('Documents');

  static const rootName = 'Dokumente';
  static const root = '/$rootName';
  static const extension = '.fdoc';

  /// Ordner für Vorlagen (liegt im Dokumentenbereich, also ebenfalls
  /// verschlüsselt, synchronisiert und in der Sicherung).
  static const templatesName = 'Vorlagen';
  static const templatesDir = '$root/$templatesName';

  static bool isDocPath(String path) => path.startsWith('$root/');

  static String baseName(String path) =>
      path.substring(path.lastIndexOf('/') + 1);

  /// Ordner und Dokumente (Pfad ohne Endung) direkt in [dir].
  static ({List<String> folders, List<String> docs}) list(String dir) {
    final d = Directory('${FileManager.documentsDirectory}$dir');
    final folders = <String>[];
    final docs = <String>[];
    if (d.existsSync()) {
      for (final e in d.listSync(followLinks: false)) {
        final name = e.path.substring(e.path.lastIndexOf(Platform.pathSeparator) + 1);
        if (e is Directory) {
          folders.add(name);
        } else if (e is File && name.endsWith(extension)) {
          docs.add(name.substring(0, name.length - extension.length));
        }
      }
    }
    int cmp(String a, String b) => a.toLowerCase().compareTo(b.toLowerCase());
    folders.sort(cmp);
    docs.sort(cmp);
    return (folders: folders, docs: docs);
  }

  static bool exists(String path) =>
      FileManager.doesFileExist('$path$extension');

  static Future<FederDoc> load(String path) async {
    if (!exists(path)) return FederDoc();
    try {
      final bytes = await FileManager.readBytes(
        FileManager.getFile('$path$extension'),
      );
      if (bytes.isEmpty) return FederDoc();
      return FederDoc.fromBytes(bytes);
    } catch (e, st) {
      _log.severe('Dokument nicht lesbar: $path', e, st);
      rethrow;
    }
  }

  /// Feder: wird nach jedem Speichern aufgerufen (z. B. um eine geöffnete Originaldatei zu aktualisieren).
  static void Function(String path, FederDoc doc)? onSaved;

  static Future<void> save(String path, FederDoc doc) async {
    await FileManager.writeFile(
      '$path$extension',
      doc.toBytes(),
      awaitWrite: true,
    );
    onSaved?.call(path, doc);
  }

  /// Freier Name in [dir] (hängt bei Bedarf " 2", " 3" … an).
  static String uniquePath(String dir, String name) {
    var path = '$dir/$name';
    var n = 2;
    while (exists(path)) {
      path = '$dir/$name $n';
      n++;
    }
    return path;
  }

  static Future<void> delete(String path) =>
      FileManager.deleteFile('$path$extension');

  /// Benennt um oder verschiebt (neuer vollständiger Pfad ohne Endung).
  static Future<String> move(String oldPath, String newPath) async {
    final moved = await FileManager.moveFile(
      '$oldPath$extension',
      '$newPath$extension',
    );
    return moved.substring(0, moved.length - extension.length);
  }
}
