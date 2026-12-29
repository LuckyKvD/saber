import 'dart:math' as math;
import 'dart:convert';
import 'dart:typed_data';

import 'package:saber/data/sheet/sheet_chart.dart';
import 'package:saber/data/sheet/sheet_image.dart';
import 'package:saber/data/sheet/sheet_page.dart';
import 'package:saber/data/sheet/sheet_pivot.dart';
import 'package:saber/data/sheet/sheet_filter.dart';
import 'package:saber/data/sheet/sheet_cond.dart';
import 'package:saber/data/sheet/sheet_format.dart';
import 'package:saber/data/sheet/sheet_validation.dart';
import 'package:saber/data/sheet/sheet_formula.dart';

/// Darstellung einer Zelle: Ausrichtung, Farben, Schrift, Zahlenformat.
const Object _keep = Object();

class CellStyle {
  const CellStyle({
    this.align = 0,
    this.fill,
    this.color,
    this.bold = false,
    this.italic = false,
    this.fmt,
    this.wrap = false,
    this.underline = 0,
    this.strike = false,
    this.size,
    this.font,
    this.border = 0,
    this.borderColor,
    this.unlocked = false,
  });

  /// Bei geschütztem Blatt trotzdem änderbar (Zelle „entsperrt“).
  final bool unlocked;

  /// 0 = automatisch (Text links, Zahl rechts), 1 links, 2 zentriert, 3 rechts.
  final int align;

  /// Hintergrund und Schriftfarbe als ARGB.
  final int? fill, color;
  final bool bold, italic;
  final NumFmt? fmt;

  /// Zeilenumbruch innerhalb der Zelle.
  final bool wrap;

  /// 0 keiner, 1 einfach, 2 doppelt unterstrichen.
  final int underline;
  final bool strike;

  /// Schriftgröße in pt (null = 11) und Schriftfamilie (null = Standard).
  final double? size;
  final String? font;

  /// Rahmen: je Seite 2 Bit (oben 0-1, rechts 2-3, unten 4-5, links 6-7);
  /// 0 keiner, 1 dünn, 2 mittel, 3 dick. [borderColor] gilt für alle Seiten (null = Textfarbe).
  final int border;
  final int? borderColor;

  static const top = 0, right = 2, bottom = 4, left = 6;

  int side(int shift) => (border >> shift) & 3;

  CellStyle withSide(int shift, int width) =>
      copyWith(border: (border & ~(3 << shift)) | ((width & 3) << shift));

  static const defaultSize = 11.0;

  /// Schriftgröße in Bildschirmpunkten bei Zoom 1 (11 pt entsprechen 14).
  double get px => (size ?? defaultSize) * 14 / 11;

  static const none = CellStyle();

  bool get isDefault =>
      align == 0 &&
      fill == null &&
      color == null &&
      !bold &&
      !italic &&
      fmt == null &&
      !wrap &&
      underline == 0 &&
      !strike &&
      size == null &&
      font == null &&
      border == 0 &&
      !unlocked;

  NumFmt get numFmt => fmt ?? NumFmt.general;

  CellStyle copyWith({
    int? align,
    bool? bold,
    bool? italic,
    bool? wrap,
    int? underline,
    bool? strike,
    Object? size = _keep,
    Object? font = _keep,
    Object? fill = _keep,
    Object? color = _keep,
    Object? fmt = _keep,
    int? border,
    Object? borderColor = _keep,
    bool? unlocked,
  }) => CellStyle(
    align: align ?? this.align,
    fill: identical(fill, _keep) ? this.fill : fill as int?,
    color: identical(color, _keep) ? this.color : color as int?,
    bold: bold ?? this.bold,
    italic: italic ?? this.italic,
    fmt: identical(fmt, _keep) ? this.fmt : fmt as NumFmt?,
    wrap: wrap ?? this.wrap,
    underline: underline ?? this.underline,
    strike: strike ?? this.strike,
    size: identical(size, _keep) ? this.size : size as double?,
    font: identical(font, _keep) ? this.font : font as String?,
    border: border ?? this.border,
    borderColor: identical(borderColor, _keep) ? this.borderColor : borderColor as int?,
    unlocked: unlocked ?? this.unlocked,
  );

  CellStyle withFill(int? v) => copyWith(fill: v);
  CellStyle withColor(int? v) => copyWith(color: v);
  CellStyle withFmt(NumFmt? v) => copyWith(fmt: v);

  Map<String, dynamic> toJson() => {
    if (align != 0) 'a': align,
    if (fill != null) 'f': fill,
    if (color != null) 'c': color,
    if (bold) 'b': 1,
    if (italic) 'i': 1,
    if (wrap) 'w': 1,
    if (underline != 0) 'u': underline,
    if (strike) 's': 1,
    if (size != null) 'z': size,
    if (font != null) 'ff': font,
    if (border != 0) 'bd': border,
    if (borderColor != null) 'bc': borderColor,
    if (unlocked) 'ul': 1,
    if (fmt != null) 'n': fmt!.toJson(),
  };

  static CellStyle fromJson(Map<String, dynamic> j) => CellStyle(
    align: ((j['a'] as num?)?.toInt() ?? 0).clamp(0, 3),
    fill: (j['f'] as num?)?.toInt(),
    color: (j['c'] as num?)?.toInt(),
    bold: j['b'] == 1,
    italic: j['i'] == 1,
    wrap: j['w'] == 1,
    underline: ((j['u'] as num?)?.toInt() ?? 0).clamp(0, 2),
    strike: j['s'] == 1,
    size: (j['z'] as num?)?.toDouble(),
    font: j['ff'] as String?,
    border: ((j['bd'] as num?)?.toInt() ?? 0) & 255,
    borderColor: (j['bc'] as num?)?.toInt(),
    unlocked: j['ul'] == 1,
    fmt: j['n'] is Map ? NumFmt.fromJson((j['n'] as Map).cast<String, dynamic>()) : null,
  );

  @override
  bool operator ==(Object other) =>
      other is CellStyle &&
      other.align == align &&
      other.fill == fill &&
      other.color == color &&
      other.bold == bold &&
      other.italic == italic &&
      other.wrap == wrap &&
      other.underline == underline &&
      other.strike == strike &&
      other.size == size &&
      other.font == font &&
      other.border == border &&
      other.borderColor == borderColor &&
      other.unlocked == unlocked &&
      other.fmt == fmt;

  @override
  int get hashCode =>
      Object.hash(align, fill, color, bold, italic, wrap, underline, strike, size, font, fmt, border, borderColor, unlocked);
}

/// Ausgewerteter Inhalt einer Eingabe.
class ParsedCell {
  const ParsedCell({this.formula, this.value, this.error});
  final Node? formula;
  final Object? value;

  /// Gesetzt, wenn die Formel nicht gelesen werden konnte.
  final SheetError? error;
}

class SheetCell {
  SheetCell(this.raw, [this.style = CellStyle.none]);

  String raw;
  CellStyle style;
  ParsedCell? _parsed;

  void setRaw(String v) {
    raw = v;
    _parsed = null;
  }

  ParsedCell get parsed => _parsed ??= _parse();

  ParsedCell _parse() {
    if (raw.length > 1 && raw.startsWith('=')) {
      try {
        return ParsedCell(formula: FormulaParser.parse(raw.substring(1)));
      } on FormulaParseException {
        return const ParsedCell(error: SheetError.formula);
      } catch (_) {
        return const ParsedCell(error: SheetError.formula);
      }
    }
    return ParsedCell(value: parseLiteral(raw).value);
  }

  bool get isEmpty => raw.isEmpty && style.isDefault;
}

/// Verbundener Zellbereich (alles 0-basiert, inklusive). Inhalt und Format
/// stehen in der Zelle oben links.
class MergeRange {
  const MergeRange(this.c1, this.r1, this.c2, this.r2);
  final int c1, r1, c2, r2;

  bool contains(int c, int r) => c >= c1 && c <= c2 && r >= r1 && r <= r2;
  bool overlaps(int a1, int b1, int a2, int b2) => !(a2 < c1 || a1 > c2 || b2 < r1 || b1 > r2);

  @override
  bool operator ==(Object o) =>
      o is MergeRange && o.c1 == c1 && o.r1 == r1 && o.c2 == c2 && o.r2 == r2;

  @override
  int get hashCode => Object.hash(c1, r1, c2, r2);
}

/// Kommentar an einer Zelle.
class SheetNote {
  const SheetNote(this.text, [this.author = '']);

  final String text;
  final String author;
}

/// Eine Zelle, die seit Beginn der Aufzeichnung anders ist.
class SheetChange {
  const SheetChange(this.sheet, this.col, this.row, this.before, this.after);
  final int sheet, col, row;
  final String before, after;
}

class Sheet {
  Sheet(this.name);

  /// Aufzeichnen: Inhalt der Zellen beim Einschalten (bzw. nach Annehmen).
  final Map<int, String> base = {};

  /// Aufzeichnen: Gelöschtes, das sich nicht zellweise zurückholen lässt.
  final List<String> trackLog = [];

  bool changedAt(int col, int row) =>
      (base[key(col, row)] ?? '') != (cells[key(col, row)]?.raw ?? '');

  /// Kommentare der Zellen (Zellschlüssel → Kommentar).
  final Map<int, SheetNote> notes = {};

  final List<MergeRange> merges = [];
  final List<CondRule> condRules = [];
  final List<SheetChart> charts = [];
  final List<SheetImage> images = [];

  /// Pivot-Tabellen, deren Ergebnis auf diesem Blatt steht.
  final List<SheetPivot> pivots = [];

  /// Datenüberprüfung (Dropdown-Listen und Eingaberegeln).
  final List<DataValidation> validations = [];

  /// Hyperlinks der Zellen (Zellschlüssel → Ziel, siehe `SheetLink`).
  final Map<int, String> links = {};

  /// Manuelle Seitenumbrüche beim Drucken: vor dieser Zeile bzw. Spalte (0-basiert).
  final Set<int> rowBreaks = {}, colBreaks = {};

  /// Seitenlayout aus der Datei; `null` = Feders Vorgaben.
  SheetPage? page;

  /// Fixierte Spalten links und Zeilen oben (Fenster fixieren).
  int freezeCols = 0, freezeRows = 0;

  /// Von Hand ausgeblendete Zeilen (0-basiert).
  final Set<int> hiddenRows = {};

  /// Autofilter, falls aktiv.
  SheetFilter? filter;

  /// Blattschutz: gesperrte Zellen (Standard) lassen sich nicht ändern.
  bool protected = false;

  /// Kennwort-Hash des Blattschutzes im Excel-Format (4 Hexziffern) oder `null`.
  /// Fakt: dieses Verfahren ist schwach (16 Bit) und dient nur dem Schutz vor
  /// Versehen, nicht vor Absicht; es ist aber mit Excel/Planmaker austauschbar.
  String? protectHash;

  /// Excel-Kennwort-Hash (ECMA-376 „legacy“).
  static String passwordHash(String pw) {
    var x = 0;
    final u = pw.codeUnits;
    for (var i = u.length - 1; i >= 0; i--) {
      x = ((x >> 14) & 1) | ((x << 1) & 0x7fff);
      x ^= u[i];
    }
    x = ((x >> 14) & 1) | ((x << 1) & 0x7fff);
    x ^= u.length;
    x ^= 0xCE4B;
    return x.toRadixString(16).toUpperCase().padLeft(4, '0');
  }

  bool checkPassword(String pw) => protectHash == null || protectHash == passwordHash(pw);

  /// Zusammenhängender Datenbereich um eine Zelle (wie Strg+A in Excel).
  ({int c1, int r1, int c2, int r2}) currentRegion(int c, int r) {
    bool filled(int cc, int rr) => (at(cc, rr)?.raw ?? '').isNotEmpty;
    var c1 = c, r1 = r, c2 = c, r2 = r;
    var grow = true;
    while (grow) {
      grow = false;
      bool anyRow(int rr) {
        for (var cc = math.max(0, c1 - 1); cc <= c2 + 1; cc++) {
          if (filled(cc, rr)) return true;
        }
        return false;
      }

      bool anyCol(int cc) {
        for (var rr = math.max(0, r1 - 1); rr <= r2 + 1; rr++) {
          if (filled(cc, rr)) return true;
        }
        return false;
      }

      if (r1 > 0 && anyRow(r1 - 1)) {
        r1--;
        grow = true;
      }
      if (r2 < maxRow + 1 && anyRow(r2 + 1)) {
        r2++;
        grow = true;
      }
      if (c1 > 0 && anyCol(c1 - 1)) {
        c1--;
        grow = true;
      }
      if (c2 < maxCol + 1 && anyCol(c2 + 1)) {
        c2++;
        grow = true;
      }
    }
    // Leere Randzeilen/-spalten (z. B. die gerade ausgewählte leere Zelle) abschneiden.
    bool rowEmpty(int rr) {
      for (var cc = c1; cc <= c2; cc++) {
        if (filled(cc, rr)) return false;
      }
      return true;
    }

    bool colEmpty(int cc) {
      for (var rr = r1; rr <= r2; rr++) {
        if (filled(cc, rr)) return false;
      }
      return true;
    }

    while (r2 > r1 && rowEmpty(r2)) {
      r2--;
    }
    while (r1 < r2 && rowEmpty(r1)) {
      r1++;
    }
    while (c2 > c1 && colEmpty(c2)) {
      c2--;
    }
    while (c1 < c2 && colEmpty(c1)) {
      c1++;
    }
    return (c1: c1, r1: r1, c2: c2, r2: r2);
  }

  MergeRange? mergeAt(int c, int r) {
    for (final m in merges) {
      if (m.contains(c, r)) return m;
    }
    return null;
  }

  String name;
  final Map<int, SheetCell> cells = {};
  final Map<int, double> colWidths = {};
  final Map<int, double> rowHeights = {};

  static int key(int col, int row) => row * maxSheetCols + col;
  static int colOf(int key) => key % maxSheetCols;
  static int rowOf(int key) => key ~/ maxSheetCols;

  int? _maxRow, _maxCol;

  void dirty() {
    _maxRow = null;
    _maxCol = null;
  }

  void _extent() {
    var mr = -1;
    var mc = -1;
    cells.forEach((k, c) {
      if (c.raw.isEmpty) return;
      final r = rowOf(k);
      final cc = colOf(k);
      if (r > mr) mr = r;
      if (cc > mc) mc = cc;
    });
    _maxRow = mr;
    _maxCol = mc;
  }

  /// Letzte benutzte Zeile/Spalte (0-basiert), -1 wenn leer.
  int get maxRow {
    if (_maxRow == null) _extent();
    return _maxRow!;
  }

  int get maxCol {
    if (_maxCol == null) _extent();
    return _maxCol!;
  }

  SheetCell? at(int col, int row) => cells[key(col, row)];
}

/// Eine Tabellen-Datei: mehrere Blätter, Zellen mit Formeln, Formaten.
class Workbook implements EvalHost {
  Workbook() {
    sheets.add(Sheet('Tabelle1'));
  }

  final List<Sheet> sheets = [];

  /// Zuletzt gewähltes Blatt (beim Öffnen vorn).
  int active = 0;
  var _cache = <Map<int, Object?>>[];

  /// Überlaufwerte (Nachbarzellen von Formeln wie TEXTTEILEN), je Blatt: Zellschlüssel -> Wert.
  var _spills = <Map<int, Object?>>[];
  final Set<int> _spillScanned = {};
  final Set<int> _stack = {};
  DateTime Function() clock = DateTime.now;

  /// Zählt bei jeder Änderung hoch (für die Anzeige).
  int rev = 0;

  /// Zwischenwerte der bedingten Formatierung (Statistiken); wird bei jeder Änderung geleert.
  final Map<Object, Object> condCache = {};

  void _changed() {
    condCache.clear();
    _cache = [];
    _spills = [];
    _spillScanned.clear();
    rev++;
  }

  Map<int, Object?> _cacheOf(int si) {
    while (_cache.length < sheets.length) {
      _cache.add(<int, Object?>{});
    }
    return _cache[si];
  }

  // ---- EvalHost

  @override
  int? sheetIndexByName(String name) {
    final low = name.toLowerCase();
    for (var i = 0; i < sheets.length; i++) {
      if (sheets[i].name.toLowerCase() == low) return i;
    }
    return null;
  }

  /// Benannte Bereiche: Name → Bezug mit Blattname (z. B. `Tabelle1!$A$1:$B$5`).
  final Map<String, String> names = {};
  final Map<String, Node?> _nameNodes = {};

  String? _nameKey(String name) {
    final up = name.toUpperCase();
    for (final k in names.keys) {
      if (k.toUpperCase() == up) return k;
    }
    return null;
  }

  @override
  Node? namedNode(String name) {
    final k = _nameKey(name);
    if (k == null) return null;
    return _nameNodes.putIfAbsent(k, () {
      try {
        final n = FormulaParser.parse(names[k]!);
        return n is RefNode || n is RangeNode ? n : null;
      } catch (_) {
        return null;
      }
    });
  }

  static final _nameRe = RegExp(r'^[\p{L}_][\p{L}\p{N}_.]*$', unicode: true);

  /// Gültiger Name? (Kein Zellbezug, kein Wahrheitswert, nicht schon vergeben.)
  /// Excel-Kennwort-Hash für den Blattschutz.
  static String passwordHash(String pw) => Sheet.passwordHash(pw);

  static bool validName(String name) => nameProblem(name) == null;

  /// Begründung, warum [name] kein gültiger Name ist (`null` = gültig).
  static String? nameProblem(String name) {
    if (name.isEmpty) return 'Der Name darf nicht leer sein.';
    if (name.length > 64) return 'Der Name ist zu lang (höchstens 64 Zeichen).';
    if (name.contains(' ')) return 'Keine Leerzeichen erlaubt – nimm einen Unterstrich: Mein_Name.';
    if (RegExp(r'^\d').hasMatch(name)) return 'Der Name muss mit einem Buchstaben oder _ beginnen.';
    if (!_nameRe.hasMatch(name)) return 'Nur Buchstaben, Ziffern, _ und . sind erlaubt.';
    final up = name.toUpperCase();
    if (up == 'WAHR' || up == 'FALSCH' || up == 'TRUE' || up == 'FALSE') return 'Das ist ein Wahrheitswert, kein Name.';
    if (parseCellRef(name) != null) return 'Das sieht wie ein Zellbezug aus (z. B. A1) – nimm einen anderen Namen.';
    if (RegExp(r'^[RC]\d*$', caseSensitive: false).hasMatch(name)) return 'R und C (mit Zahl) sind als Zeilen-/Spaltenbezug reserviert.';
    return null;
  }

  /// Legt einen Namen an oder ersetzt ihn. `ref` muss ein Bezug mit Blattname sein.
  bool setName(String name, String ref) {
    if (!validName(name)) return false;
    try {
      final n = FormulaParser.parse(ref);
      if (n is! RefNode && n is! RangeNode) return false;
    } catch (_) {
      return false;
    }
    final old = _nameKey(name);
    if (old != null) names.remove(old);
    names[name] = ref;
    _nameNodes.clear();
    _changed();
    return true;
  }

  void removeName(String name) {
    final k = _nameKey(name);
    if (k == null) return;
    names.remove(k);
    _nameNodes.clear();
    _changed();
  }

  /// Bezugstext für einen Bereich auf Blatt `si` (absolut, mit Blattname).
  String refText(int si, int c1, int r1, int c2, int r2) {
    final nm = sheets[si].name;
    final q = RegExp(r'^[\p{L}_][\p{L}\p{N}_]*$', unicode: true).hasMatch(nm) ? nm : "'${nm.replaceAll("'", "''")}'";
    String a(int c, int r) => '\$${colNameOf(c)}\$${r + 1}';
    return c1 == c2 && r1 == r2 ? '$q!${a(c1, r1)}' : '$q!${a(c1, r1)}:${a(c2, r2)}';
  }

  @override
  int maxRow(int sheet) {
    var m = sheets[sheet].maxRow;
    _scanSpills(sheet);
    for (final k in _spillOf(sheet).keys) {
      final r = Sheet.rowOf(k);
      if (r > m) m = r;
    }
    return m;
  }

  @override
  int maxCol(int sheet) {
    var m = sheets[sheet].maxCol;
    _scanSpills(sheet);
    for (final k in _spillOf(sheet).keys) {
      final c = Sheet.colOf(k);
      if (c > m) m = c;
    }
    return m;
  }

  @override
  DateTime now() => clock();

  @override
  Object? valueAt(int si, int col, int row) {
    if (si < 0 || si >= sheets.length) return SheetError.ref;
    final cell = sheets[si].cells[Sheet.key(col, row)];
    if (cell == null || cell.raw.isEmpty) return _spillValue(si, col, row);
    final p = cell.parsed;
    if (p.error != null) return p.error;
    final f = p.formula;
    if (f == null) return p.value;
    final k = Sheet.key(col, row);
    final cache = _cacheOf(si);
    if (cache.containsKey(k)) return cache[k];
    final id = (si << 36) | k;
    if (!_stack.add(id)) return SheetError.circular;
    Object? r;
    try {
      r = evalNode(f, EvalCtx(this, si));
      if (r is RangeVal) {
        r = (r.rows == 1 && r.cols == 1) ? valueAt(r.sheet, r.c1, r.r1) : SheetError.value;
      }
      if (r is ArrayVal) r = _registerSpill(si, col, row, r);
      r ??= 0.0;
    } on SheetEx catch (e) {
      r = e.err;
    } catch (_) {
      r = SheetError.formula;
    } finally {
      _stack.remove(id);
    }
    cache[k] = r;
    return r;
  }

  // ---- Überlauf

  Map<int, Object?> _spillOf(int si) {
    while (_spills.length < sheets.length) {
      _spills.add(<int, Object?>{});
    }
    return _spills[si];
  }

  /// Wert einer leeren Zelle, die von einer Formel darüber/daneben befüllt wird (sonst null).
  Object? _spillValue(int si, int col, int row) {
    _scanSpills(si);
    return _spillOf(si)[Sheet.key(col, row)];
  }

  /// Wertet alle Überlauf-Formeln des Blatts einmal aus, damit ihre Nachbarzellen bekannt sind.
  void _scanSpills(int si) {
    if (!_spillScanned.add(si)) return;
    for (final e in sheets[si].cells.entries.toList()) {
      final raw = e.value.raw;
      if (raw.length > 10 && raw.startsWith('=') && _isSpillFormula(raw)) {
        valueAt(si, Sheet.colOf(e.key), Sheet.rowOf(e.key));
      }
    }
  }

  static final _spillRe = RegExp('TEXTSPLIT|TEXTTEILEN', caseSensitive: false);
  static bool _isSpillFormula(String raw) => _spillRe.hasMatch(raw);

  /// Ob die Zelle ein Überlaufwert ist (leere Zelle, die gefüllt angezeigt wird).
  bool isSpill(int si, int col, int row) {
    final cell = sheets[si].cells[Sheet.key(col, row)];
    if (cell != null && cell.raw.isNotEmpty) return false;
    return _spillValue(si, col, row) != null;
  }

  /// Trägt das Ergebnis [a] ab der Zelle ein; blockierte Ziele ergeben #ÜBERLAUF! in der Formelzelle.
  Object? _registerSpill(int si, int col, int row, ArrayVal a) {
    final rows = a.rows.length, cols = a.rows.first.length;
    if (col + cols > maxSheetCols || row + rows > maxSheetRows) return SheetError.spill;
    final map = _spillOf(si);
    for (var r = 0; r < rows; r++) {
      for (var c = 0; c < cols; c++) {
        if (r == 0 && c == 0) continue;
        final k = Sheet.key(col + c, row + r);
        final cell = sheets[si].cells[k];
        if ((cell != null && cell.raw.isNotEmpty) || map.containsKey(k)) return SheetError.spill;
      }
    }
    for (var r = 0; r < rows; r++) {
      for (var c = 0; c < cols; c++) {
        if (r == 0 && c == 0) continue;
        map[Sheet.key(col + c, row + r)] = a.rows[r][c] ?? 0.0;
      }
    }
    return a.rows[0][0];
  }

  // ---- Zugriff

  Object? value(int si, int col, int row) => valueAt(si, col, row);

  NumFmt fmtAt(int si, int col, int row) =>
      sheets[si].at(col, row)?.style.numFmt ?? NumFmt.general;

  String displayAt(int si, int col, int row) {
    final cell = sheets[si].at(col, row);
    if (cell == null || cell.raw.isEmpty) {
      final sp = _spillValue(si, col, row);
      return sp == null ? '' : formatValue(sp, cell?.style.numFmt ?? NumFmt.general);
    }
    return formatValue(valueAt(si, col, row), cell.style.numFmt);
  }

  String rawAt(int si, int col, int row) => sheets[si].at(col, row)?.raw ?? '';

  CellStyle styleAt(int si, int col, int row) =>
      sheets[si].at(col, row)?.style ?? CellStyle.none;

  /// Setzt den Inhalt einer Zelle wie bei der Eingabe (erkennt Prozent,
  /// Währung, Datum und setzt dann das Format, wenn noch keins gewählt ist).
  /// Ob die Zelle durch den Blattschutz gesperrt ist.
  bool isLocked(int si, int col, int row) {
    final sh = sheets[si];
    if (!sh.protected) return false;
    return !(sh.at(col, row)?.style.unlocked ?? false);
  }

  /// Ob im Rechteck mindestens eine gesperrte Zelle liegt.
  bool rangeLocked(int si, int c1, int r1, int c2, int r2) {
    final sh = sheets[si];
    if (!sh.protected) return false;
    if ((c2 - c1 + 1) * (r2 - r1 + 1) > 20000) return true;
    for (var r = r1; r <= r2; r++) {
      for (var c = c1; c <= c2; c++) {
        if (!(sh.at(c, r)?.style.unlocked ?? false)) return true;
      }
    }
    return false;
  }

  void setInput(int si, int col, int row, String text) {
    if (isLocked(si, col, row)) return;
    final sh = sheets[si];
    final k = Sheet.key(col, row);
    var cell = sh.cells[k];
    if (text.isEmpty) {
      if (cell != null) {
        cell.setRaw('');
        if (cell.style.isDefault) sh.cells.remove(k);
      }
    } else {
      cell ??= sh.cells[k] = SheetCell('');
      cell.setRaw(text);
      if (cell.style.fmt == null && !text.startsWith('=')) {
        final lit = parseLiteral(text);
        if (lit.fmt != null) cell.style = cell.style.withFmt(lit.fmt);
      }
      // Zeilenumbruch im Text schaltet den Umbruch der Zelle ein (wie Excel).
      if (text.contains('\n') && !cell.style.wrap) {
        cell.style = cell.style.copyWith(wrap: true);
      }
    }
    sh.dirty();
    _changed();
  }

  /// Wie [setInput], aber ohne Formaterkennung (Import, Einfügen).
  void setRaw(int si, int col, int row, String raw) {
    if (isLocked(si, col, row)) return;
    final sh = sheets[si];
    final k = Sheet.key(col, row);
    var cell = sh.cells[k];
    if (raw.isEmpty) {
      if (cell != null) {
        cell.setRaw('');
        if (cell.style.isDefault) sh.cells.remove(k);
      }
    } else {
      cell ??= sh.cells[k] = SheetCell('');
      cell.setRaw(raw);
    }
    sh.dirty();
    _changed();
  }

  // ------------------------------------------------------- Aufzeichnen

  /// Änderungen werden aufgezeichnet (Inhalte, nicht Formate).
  bool tracking = false;

  void startTracking() {
    tracking = true;
    for (final sh in sheets) {
      sh.trackLog.clear();
      sh.base
        ..clear()
        ..addAll({
          for (final e in sh.cells.entries)
            if (e.value.raw.isNotEmpty) e.key: e.value.raw,
        });
    }
    _changed();
  }

  void stopTracking() {
    tracking = false;
    for (final sh in sheets) {
      sh.base.clear();
      sh.trackLog.clear();
    }
    _changed();
  }

  List<SheetChange> trackedChanges() => [
    if (tracking)
      for (var si = 0; si < sheets.length; si++)
        for (final k in ({...sheets[si].base.keys, ...sheets[si].cells.keys}.toList()..sort()))
          if (sheets[si].changedAt(Sheet.colOf(k), Sheet.rowOf(k)))
            SheetChange(
              si,
              Sheet.colOf(k),
              Sheet.rowOf(k),
              sheets[si].base[k] ?? '',
              sheets[si].cells[k]?.raw ?? '',
            ),
  ];

  void acceptChange(SheetChange c) {
    final sh = sheets[c.sheet];
    final k = Sheet.key(c.col, c.row);
    final now = sh.cells[k]?.raw ?? '';
    if (now.isEmpty) {
      sh.base.remove(k);
    } else {
      sh.base[k] = now;
    }
    _changed();
  }

  /// `false`, wenn die Zelle geschützt ist.
  bool rejectChange(SheetChange c) {
    if (isLocked(c.sheet, c.col, c.row)) return false;
    setRaw(c.sheet, c.col, c.row, c.before);
    return true;
  }

  void setStyle(int si, int col, int row, CellStyle style) {
    if (isLocked(si, col, row)) return;
    final sh = sheets[si];
    final k = Sheet.key(col, row);
    var cell = sh.cells[k];
    if (cell == null) {
      if (style.isDefault) return;
      cell = sh.cells[k] = SheetCell('');
    }
    cell.style = style;
    if (cell.isEmpty) sh.cells.remove(k);
    sh.dirty();
    _changed();
  }

  /// Ändert den Stil aller Zellen im Rechteck.
  void restyle(
    int si,
    int c1,
    int r1,
    int c2,
    int r2,
    CellStyle Function(CellStyle s) f,
  ) {
    for (var r = r1; r <= r2; r++) {
      for (var c = c1; c <= c2; c++) {
        setStyle(si, c, r, f(styleAt(si, c, r)));
      }
    }
  }

  void clearRange(int si, int c1, int r1, int c2, int r2, {bool formats = false}) {
    if (rangeLocked(si, c1, r1, c2, r2)) return;
    final sh = sheets[si];
    final keys = [
      for (final e in sh.cells.entries)
        if (Sheet.colOf(e.key) >= c1 &&
            Sheet.colOf(e.key) <= c2 &&
            Sheet.rowOf(e.key) >= r1 &&
            Sheet.rowOf(e.key) <= r2)
          e.key,
    ];
    for (final k in keys) {
      final c = sh.cells[k]!;
      c.setRaw('');
      if (formats) c.style = CellStyle.none;
      if (c.isEmpty) sh.cells.remove(k);
    }
    sh.dirty();
    _changed();
  }

  // ---- Blätter

  String uniqueSheetName(String base) {
    var name = base;
    var n = 2;
    while (sheetIndexByName(name) != null) {
      name = '$base $n';
      n++;
    }
    return name;
  }

  static String? checkSheetName(String name) {
    final t = name.trim();
    if (t.isEmpty) return 'Der Name darf nicht leer sein.';
    if (t.length > 31) return 'Der Name darf höchstens 31 Zeichen haben.';
    if (RegExp(r'[\[\]:*?/\\]').hasMatch(t)) {
      return 'Der Name darf keine der Zeichen [ ] : * ? / \\ enthalten.';
    }
    return null;
  }

  int addSheet([String? name]) {
    sheets.add(Sheet(uniqueSheetName(name ?? 'Tabelle${sheets.length + 1}')));
    _changed();
    return sheets.length - 1;
  }

  bool removeSheet(int i) {
    if (sheets.length <= 1 || i < 0 || i >= sheets.length) return false;
    final gone = sheets.removeAt(i);
    if (tracking) {
      sheets.first.trackLog.add('Blatt „${gone.name}“ gelöscht');
    }
    _changed();
    return true;
  }

  /// Benennt ein Blatt um und passt Formeln an, die darauf verweisen.
  String? renameSheet(int i, String newName) {
    final err = checkSheetName(newName);
    if (err != null) return err;
    final t = newName.trim();
    final other = sheetIndexByName(t);
    if (other != null && other != i) return 'Es gibt schon ein Blatt mit diesem Namen.';
    final old = sheets[i].name;
    sheets[i].name = t;
    for (final sh in sheets) {
      for (final ch in sh.charts) {
        if (ch.src == old) ch.src = t;
      }
      for (final p in sh.pivots) {
        if (p.source == old) p.source = t;
      }
    }
    final oldLow = old.toLowerCase();
    for (final sh in sheets) {
      for (final c in sh.cells.values) {
        if (!c.raw.startsWith('=')) continue;
        final p = c.parsed.formula;
        if (p == null) continue;
        var changed = false;
        final n = mapRefs(p, (r) {
          if (r.sheet != null && r.sheet!.toLowerCase() == oldLow) {
            changed = true;
            return r.withSheet(t);
          }
          return r;
        });
        if (changed) c.setRaw('=${formulaText(n)}');
      }
      for (final v in sh.validations) {
        if (!v.a.startsWith('=')) continue;
        try {
          final p = FormulaParser.parse(v.a.substring(1));
          var changed = false;
          final n = mapRefs(p, (r) {
            if (r.sheet != null && r.sheet!.toLowerCase() == oldLow) {
              changed = true;
              return r.withSheet(t);
            }
            return r;
          });
          if (changed) v.a = '=${formulaText(n)}';
        } catch (_) {}
      }
    }
    _changed();
    return null;
  }

  /// Fügt [count] Zeilen vor Zeile [at] ein (alle 0-basiert). Gibt `false`
  /// zurück (ohne etwas zu ändern), wenn dabei Inhalt aus dem Blatt fiele.
  bool insertRows(int si, int at, int count) => _restructure(si, true, at, count);

  /// Löscht [count] Zeilen ab Zeile [at]; Bezüge darauf werden zu #BEZUG!.
  bool deleteRows(int si, int at, int count) => _restructure(si, true, at, -count);

  static double _start(Map<int, double> sizes, int index, double fallback) {
    var v = index * fallback;
    for (final e in sizes.entries) {
      if (e.key < index) v += e.value - fallback;
    }
    return v;
  }

  /// Bilder und Diagramme wandern mit eingefügten und gelöschten Zeilen/Spalten.
  void _shiftObjects(Sheet sh, bool rows, int at, int delta) {
    final sizes = rows ? sh.rowHeights : sh.colWidths;
    final fallback = rows ? 30.0 : 96.0;
    final from = _start(sizes, at, fallback);
    final gone = delta < 0 ? _start(sizes, at - delta, fallback) - from : 0.0;
    double move(double p) {
      if (delta > 0) return p >= from ? p + delta * fallback : p;
      return p >= from + gone ? p - gone : (p > from ? from : p);
    }

    for (final i in sh.images) {
      rows ? i.y = move(i.y) : i.x = move(i.x);
    }
    for (final c in sh.charts) {
      rows ? c.y = move(c.y) : c.x = move(c.x);
    }
  }

  /// Fügt im Bereich leere Zellen ein bzw. löscht ihn und rückt nur diesen Streifen nach:
  /// [down] = senkrecht (Zellen nach unten/oben), sonst waagerecht (nach rechts/links).
  /// Gibt `false` zurück, ohne etwas zu ändern, bei Blattschutz, bei verbundenen Zellen,
  /// die nur teilweise im Streifen liegen, oder wenn Inhalt aus dem Blatt fiele.
  /// Diagramme, bedingte Formate und Datenprüfungen bleiben stehen.
  bool shiftCells(int si, int c1, int r1, int c2, int r2, {required bool down, required bool insert}) {
    if (si < 0 || si >= sheets.length || sheets[si].protected) return false;
    final sh = sheets[si];
    final lo = down ? c1 : r1, hi = down ? c2 : r2;
    final at = down ? r1 : c1;
    final count = down ? r2 - r1 + 1 : c2 - c1 + 1;
    final limit = down ? maxSheetRows : maxSheetCols;
    bool inBand(int col, int row) => (down ? col : row) >= lo && (down ? col : row) <= hi;
    for (final m in sh.merges) {
      final a = down ? m.c1 : m.r1, b = down ? m.c2 : m.r2;
      final end = down ? m.r2 : m.c2;
      if (end >= at && b >= lo && a <= hi && (a < lo || b > hi)) return false;
    }
    if (insert) {
      for (final e in sh.cells.entries) {
        final col = Sheet.colOf(e.key), row = Sheet.rowOf(e.key);
        final v = down ? row : col;
        if (e.value.raw.isNotEmpty && inBand(col, row) && v >= at && v + count >= limit) return false;
      }
    }
    int? move(int v) {
      if (v < at) return v;
      if (insert) return v + count >= limit ? null : v + count;
      return v < at + count ? null : v - count;
    }

    Map<int, T> shifted<T>(Map<int, T> from) {
      final out = <int, T>{};
      from.forEach((k, value) {
        final col = Sheet.colOf(k), row = Sheet.rowOf(k);
        if (!inBand(col, row)) {
          out[k] = value;
          return;
        }
        final nv = move(down ? row : col);
        if (nv != null) out[Sheet.key(down ? col : nv, down ? nv : row)] = value;
      });
      return out;
    }

    void replace<T>(Map<int, T> map) {
      final next = shifted(map);
      map
        ..clear()
        ..addAll(next);
    }

    replace(sh.cells);
    replace(sh.links);
    replace(sh.notes);
    replace(sh.base);

    final merges = <MergeRange>[];
    for (final m in sh.merges) {
      final a = down ? m.c1 : m.r1, b = down ? m.c2 : m.r2;
      if (a < lo || b > hi) {
        merges.add(m);
        continue;
      }
      final na = move(down ? m.r1 : m.c1), nb = move(down ? m.r2 : m.c2);
      if (na == null || nb == null) continue;
      merges.add(down ? MergeRange(m.c1, na, m.c2, nb) : MergeRange(na, m.r1, nb, m.r2));
    }
    sh.merges
      ..clear()
      ..addAll(merges);

    RefNode at2(RefNode r, int v) => RefNode(down ? r.col : v, down ? v : r.row, sheet: r.sheet, absCol: r.absCol, absRow: r.absRow);
    Node adjust(Node n, String own) {
      bool here(RefNode r) => (r.sheet ?? own).toLowerCase() == sh.name.toLowerCase();
      Node go(Node n) {
        if (n is RefNode) {
          if (!here(n) || !inBand(n.col, n.row)) return n;
          final nv = move(down ? n.row : n.col);
          return nv == null ? const ErrNode(SheetError.ref) : at2(n, nv);
        }
        if (n is RangeNode) {
          // Nur Bereiche, die ganz im Streifen liegen, wandern (wie bei Excel).
          if (!here(n.a) || !inBand(n.a.col, n.a.row) || !inBand(n.b.col, n.b.row)) return n;
          final a = down ? n.a.row : n.a.col, b = down ? n.b.row : n.b.col;
          int na, nb;
          if (insert) {
            na = a >= at ? a + count : a;
            nb = b >= at ? b + count : b;
          } else {
            na = a < at ? a : (a >= at + count ? a - count : at);
            nb = b < at ? b : (b >= at + count ? b - count : at - 1);
          }
          if (nb < na || nb >= limit) return const ErrNode(SheetError.ref);
          return RangeNode(at2(n.a, na), at2(n.b, nb));
        }
        if (n is ParenNode) return ParenNode(go(n.e));
        if (n is UnaryNode) return UnaryNode(n.op, go(n.e));
        if (n is PercentNode) return PercentNode(go(n.e));
        if (n is BinaryNode) return BinaryNode(n.op, go(n.l), go(n.r));
        if (n is CallNode) return CallNode(n.name, [for (final a in n.args) go(a)]);
        return n;
      }

      return go(n);
    }

    for (final s in sheets) {
      for (final cell in s.cells.values) {
        if (!cell.raw.startsWith('=')) continue;
        final p = cell.parsed.formula;
        if (p == null) continue;
        final before = formulaText(p), after = formulaText(adjust(p, s.name));
        if (before != after) cell.setRaw('=$after');
      }
      s.dirty();
    }
    for (final k in names.keys.toList()) {
      try {
        final p = FormulaParser.parse(names[k]!);
        final before = formulaText(p), after = formulaText(adjust(p, sh.name));
        if (before != after) names[k] = after;
      } on FormulaParseException {
        // unlesbarer Name bleibt, wie er ist
      }
    }
    _changed();
    return true;
  }

  bool insertCols(int si, int at, int count) => _restructure(si, false, at, count);

  bool deleteCols(int si, int at, int count) => _restructure(si, false, at, -count);

  /// Quellbereiche und Ausgabe-Ecken der Pivot-Tabellen mitführen.
  void _shiftPivots(Sheet changed, bool rows, int at, int delta) {
    int shift(int v, {bool end = false}) {
      if (delta > 0) return v < at ? v : v + delta;
      if (v < at) return v;
      if (v >= at - delta) return v + delta;
      return end ? at - 1 : at;
    }

    for (final sh in sheets) {
      for (final p in sh.pivots) {
        if (p.source == changed.name) {
          if (rows) {
            p
              ..r1 = shift(p.r1)
              ..r2 = shift(p.r2, end: true);
          } else {
            p
              ..c1 = shift(p.c1)
              ..c2 = shift(p.c2, end: true);
          }
        }
        if (sh == changed) {
          if (rows) {
            p.row = shift(p.row);
          } else {
            p.col = shift(p.col);
          }
        }
      }
    }
  }

  bool _restructure(int si, bool rows, int at, int delta) {
    if (si >= 0 && si < sheets.length && sheets[si].protected) return false;
    if (si < 0 || si >= sheets.length || at < 0 || delta == 0) return false;
    final sh = sheets[si];
    final limit = rows ? maxSheetRows : maxSheetCols;
    int? mapIdx(int v) {
      if (delta > 0) {
        if (v < at) return v;
        final nv = v + delta;
        return nv >= limit ? null : nv;
      }
      final k = -delta;
      if (v < at) return v;
      if (v >= at + k) return v - k;
      return null;
    }

    if (delta > 0) {
      // Nichts verlieren: Inhalt, der über den Blattrand geschoben würde, verhindert das Einfügen.
      for (final e in sh.cells.entries) {
        if (e.value.raw.isEmpty) continue;
        final v = rows ? Sheet.rowOf(e.key) : Sheet.colOf(e.key);
        if (v >= at && v + delta >= limit) return false;
      }
    }
    _shiftObjects(sh, rows, at, delta);
    _shiftPivots(sh, rows, at, delta);
    if (tracking) {
      final lost = [
        for (final e in sh.cells.entries)
          if (e.value.raw.isNotEmpty &&
              mapIdx(rows ? Sheet.rowOf(e.key) : Sheet.colOf(e.key)) == null)
            e.value.raw,
      ];
      if (delta < 0) {
        final what = rows ? 'Zeile' : 'Spalte';
        final n = -delta;
        sh.trackLog.add(
          '${sh.name}: $n $what${n == 1 ? '' : 'n'} gelöscht'
          '${lost.isEmpty ? '' : ' (Inhalt: ${lost.take(20).join('; ')})'}',
        );
      }
      final shifted = <int, String>{};
      sh.base.forEach((k, raw) {
        final r = Sheet.rowOf(k), c = Sheet.colOf(k);
        final nv = mapIdx(rows ? r : c);
        if (nv != null) {
          shifted[Sheet.key(rows ? c : nv, rows ? nv : r)] = raw;
        }
      });
      sh.base
        ..clear()
        ..addAll(shifted);
    }
    final cells = <int, SheetCell>{};
    sh.cells.forEach((k, cell) {
      final r = Sheet.rowOf(k);
      final c = Sheet.colOf(k);
      final nv = mapIdx(rows ? r : c);
      if (nv == null) return;
      cells[Sheet.key(rows ? c : nv, rows ? nv : r)] = cell;
    });
    sh.cells
      ..clear()
      ..addAll(cells);
    final movedLinks = <int, String>{};
    sh.links.forEach((k, target) {
      final r = Sheet.rowOf(k);
      final c = Sheet.colOf(k);
      final nv = mapIdx(rows ? r : c);
      if (nv == null) return;
      movedLinks[Sheet.key(rows ? c : nv, rows ? nv : r)] = target;
    });
    sh.links
      ..clear()
      ..addAll(movedLinks);
    final movedNotes = <int, SheetNote>{};
    sh.notes.forEach((k, note) {
      final r = Sheet.rowOf(k);
      final c = Sheet.colOf(k);
      final nv = mapIdx(rows ? r : c);
      if (nv == null) return;
      movedNotes[Sheet.key(rows ? c : nv, rows ? nv : r)] = note;
    });
    sh.notes
      ..clear()
      ..addAll(movedNotes);
    final newMerges = <MergeRange>[];
    for (final m in sh.merges) {
      final a = rows ? m.r1 : m.c1;
      final b = rows ? m.r2 : m.c2;
      int na, nb;
      if (delta > 0) {
        na = a >= at ? a + delta : a;
        nb = b >= at ? b + delta : b;
      } else {
        final k = -delta;
        na = a < at ? a : (a >= at + k ? a - k : at);
        nb = b < at ? b : (b >= at + k ? b - k : at - 1);
      }
      if (nb < na || nb >= limit) continue;
      final nm = rows ? MergeRange(m.c1, na, m.c2, nb) : MergeRange(na, m.r1, nb, m.r2);
      if (nm.c1 == nm.c2 && nm.r1 == nm.r2) continue;
      newMerges.add(nm);
    }
    sh.merges
      ..clear()
      ..addAll(newMerges);
    sh.page?.shift(rows, at, delta);
    final brk = rows ? sh.rowBreaks : sh.colBreaks;
    final moved2 = <int>{};
    for (final v in brk) {
      final nv = mapIdx(v);
      if (nv != null) moved2.add(nv);
    }
    brk
      ..clear()
      ..addAll(moved2);
    // Diagramme anderer Blätter, die Zahlen von diesem holen, ziehen mit.
    final keepCharts = <SheetChart>[];
    final foreign = [
      for (final other in sheets)
        if (!identical(other, sh))
          for (final ch in other.charts)
            if (ch.src == sh.name) ch,
    ];
    for (final ch in [...sh.charts, ...foreign]) {
      final own = sh.charts.contains(ch);
      if (ch.src != null && ch.src != sh.name) {
        keepCharts.add(ch);
        continue;
      }
      final label = ch.lc;
      if (label != null && rows == ch.byRows) {
        if (delta > 0) {
          if (label >= at) ch.lc = label + delta;
        } else if (label >= at - delta) {
          ch.lc = label + delta;
        } else if (label >= at) {
          ch.lc = null;
        }
      }
      final a = rows ? ch.r1 : ch.c1;
      final b = rows ? ch.r2 : ch.c2;
      int na, nb;
      if (delta > 0) {
        na = a >= at ? a + delta : a;
        nb = b >= at ? b + delta : b;
      } else {
        final k = -delta;
        na = a < at ? a : (a >= at + k ? a - k : at);
        nb = b < at ? b : (b >= at + k ? b - k : at - 1);
      }
      if (nb < na || nb >= limit) continue;
      if (rows) {
        ch.r1 = na;
        ch.r2 = nb;
      } else {
        ch.c1 = na;
        ch.c2 = nb;
      }
      if (own) keepCharts.add(ch);
    }
    sh.charts
      ..clear()
      ..addAll(keepCharts);
    if (rows) {
      final hr = <int>{};
      for (final v in sh.hiddenRows) {
        final nv = mapIdx(v);
        if (nv != null) hr.add(nv);
      }
      sh.hiddenRows
        ..clear()
        ..addAll(hr);
    }
    for (final k in names.keys.toList()) {
      try {
        final n = FormulaParser.parse(names[k]!);
        var changed = false;
        final nn = restructureFormula(
          n,
          own: sh.name,
          target: sh.name,
          rows: rows,
          at: at,
          delta: delta,
          onChange: () => changed = true,
        );
        if (changed) names[k] = formulaText(nn);
      } catch (_) {}
    }
    _nameNodes.clear();
    final fl = sh.filter;
    if (fl != null) {
      final a = rows ? fl.r1 : fl.c1;
      final b = rows ? fl.r2 : fl.c2;
      int na, nb;
      if (delta > 0) {
        na = a >= at ? a + delta : a;
        nb = b >= at ? b + delta : b;
      } else {
        final k = -delta;
        na = a < at ? a : (a >= at + k ? a - k : at);
        nb = b < at ? b : (b >= at + k ? b - k : at - 1);
      }
      if (nb < na || nb >= limit) {
        sh.filter = null;
      } else if (rows) {
        fl.r1 = na;
        fl.r2 = nb;
      } else {
        // Spaltenwerte der Filter folgen den Spalten
        final nh = <int, Set<String>>{};
        fl.hide.forEach((c, v) {
          final nc = mapIdx(c);
          if (nc != null) nh[nc] = v;
        });
        fl.hide
          ..clear()
          ..addAll(nh);
        fl.c1 = na;
        fl.c2 = nb;
      }
    }
    final keepVal = <DataValidation>[];
    for (final v in sh.validations) {
      final a = rows ? v.r1 : v.c1;
      final b = rows ? v.r2 : v.c2;
      int na, nb;
      if (delta > 0) {
        na = a >= at ? a + delta : a;
        nb = b >= at ? b + delta : b;
      } else {
        final k = -delta;
        na = a < at ? a : (a >= at + k ? a - k : at);
        nb = b < at ? b : (b >= at + k ? b - k : at - 1);
      }
      if (nb < na || nb >= limit) continue;
      if (rows) {
        v.r1 = na;
        v.r2 = nb;
      } else {
        v.c1 = na;
        v.c2 = nb;
      }
      keepVal.add(v);
    }
    sh.validations
      ..clear()
      ..addAll(keepVal);
    for (final other in sheets) {
      for (final v in other.validations) {
        if (!v.a.startsWith('=')) continue;
        try {
          final n = FormulaParser.parse(v.a.substring(1));
          var changed = false;
          final nn = restructureFormula(
            n,
            own: other.name,
            target: sh.name,
            rows: rows,
            at: at,
            delta: delta,
            onChange: () => changed = true,
          );
          if (changed) v.a = '=${formulaText(nn)}';
        } catch (_) {}
      }
    }
    restructureRules(
      sh.condRules,
      own: sh.name,
      target: sh.name,
      rows: rows,
      at: at,
      delta: delta,
      limit: limit,
    );
    final sizes = rows ? sh.rowHeights : sh.colWidths;
    final moved = <int, double>{};
    sizes.forEach((i, w) {
      final nv = mapIdx(i);
      if (nv != null) moved[nv] = w;
    });
    sizes
      ..clear()
      ..addAll(moved);
    // Der gemerkte Stand zieht seine Formeln genauso nach, sonst gälten sie als geändert.
    for (final other in sheets) {
      for (final k in other.base.keys.toList()) {
        final raw = other.base[k]!;
        if (!raw.startsWith('=')) continue;
        try {
          var changed = false;
          final n = restructureFormula(
            FormulaParser.parse(raw.substring(1)),
            own: other.name,
            target: sh.name,
            rows: rows,
            at: at,
            delta: delta,
            onChange: () => changed = true,
          );
          if (changed) other.base[k] = '=${formulaText(n)}';
        } catch (_) {}
      }
    }
    for (final other in sheets) {
      for (final c in other.cells.values) {
        if (!c.raw.startsWith('=')) continue;
        final p = c.parsed.formula;
        if (p == null) continue;
        var changed = false;
        final n = restructureFormula(
          p,
          own: other.name,
          target: sh.name,
          rows: rows,
          at: at,
          delta: delta,
          onChange: () => changed = true,
        );
        if (changed) c.setRaw('=${formulaText(n)}');
      }
      other.dirty();
    }
    _changed();
    return true;
  }

  /// Alle ausgeblendeten Zeilen: von Hand und durch den Filter (zwischengespeichert).
  Set<int> hiddenRowSet(int si) {
    final sh = sheets[si];
    final f = sh.filter;
    if (f == null || !f.active) return sh.hiddenRows;
    final key = ('hid', si);
    final hit = condCache[key];
    if (hit is Set<int>) return hit;
    final out = <int>{...sh.hiddenRows};
    for (var r = f.r1 + 1; r <= f.r2; r++) {
      for (final e in f.hide.entries) {
        if (e.value.isEmpty) continue;
        if (e.value.contains(displayAt(si, e.key, r))) {
          out.add(r);
          break;
        }
      }
    }
    condCache[key] = out;
    return out;
  }

  /// Sortiert die Zeilen `r1..r2` (bei `header` ab `r1 + 1`) nach Spalte `key`.
  /// Zahlen vor Text vor Wahrheitswerten vor Fehlern, Leeres bleibt unten.
  /// Relative Formelbezüge wandern mit der Zeile. `false` bei verbundenen Zellen.
  bool sortRange(int si, int c1, int r1, int c2, int r2, int key, {required bool asc, bool header = true}) {
    final sh = sheets[si];
    final start = header ? r1 + 1 : r1;
    if (key < c1 || key > c2) return false;
    if (rangeLocked(si, c1, start, c2, r2)) return false;
    if (start >= r2) return true;
    if (sh.merges.any((m) => m.overlaps(c1, start, c2, r2))) return false;
    int rank(Object? v) => v == null || v == ''
        ? 5
        : v is double || v is int
        ? 0
        : v is String
        ? 1
        : v is bool
        ? 2
        : 3;
    String fold(String t) => t
        .toLowerCase()
        .replaceAll('ä', 'a')
        .replaceAll('ö', 'o')
        .replaceAll('ü', 'u')
        .replaceAll('ß', 'ss');
    int cmp(Object? a, Object? b) {
      final ra = rank(a), rb = rank(b);
      if (ra != rb) return ra.compareTo(rb);
      if (ra == 0) return (a as num).compareTo(b as num);
      if (ra == 1) return fold(a as String).compareTo(fold(b as String));
      if (ra == 2) return ((a as bool) ? 1 : 0).compareTo((b as bool) ? 1 : 0);
      return 0;
    }

    final rows = [for (var r = start; r <= r2; r++) r];
    final vals = {for (final r in rows) r: valueAt(si, key, r)};
    final order = [...rows]..sort((a, b) {
      final va = vals[a], vb = vals[b];
      final ba = rank(va) == 5, bb = rank(vb) == 5;
      if (ba || bb) return ba == bb ? a.compareTo(b) : (ba ? 1 : -1);
      final c = cmp(va, vb);
      if (c != 0) return asc ? c : -c;
      return a.compareTo(b);
    });
    final snap = <int, List<SheetCell?>>{
      for (final r in rows) r: [for (var c = c1; c <= c2; c++) sh.at(c, r)],
    };
    final raws = <int, List<String>>{
      for (final r in rows) r: [for (var c = c1; c <= c2; c++) sh.at(c, r)?.raw ?? ''],
    };
    final styles = <int, List<CellStyle>>{
      for (final r in rows) r: [for (var c = c1; c <= c2; c++) sh.at(c, r)?.style ?? CellStyle.none],
    };
    if (snap.isEmpty) return true;
    for (var i = 0; i < rows.length; i++) {
      final dst = rows[i];
      final src = order[i];
      for (var c = c1; c <= c2; c++) {
        final raw = raws[src]![c - c1];
        setRaw(si, c, dst, shiftRaw(raw, 0, dst - src));
        setStyle(si, c, dst, styles[src]![c - c1]);
      }
    }
    return true;
  }

  /// Verbindet den Bereich. Nur der Inhalt oben links bleibt; überlappende
  /// Verbindungen werden aufgelöst. `false`, wenn der Bereich nur eine Zelle ist.
  bool merge(int si, int c1, int r1, int c2, int r2) {
    if (c1 == c2 && r1 == r2 || sheets[si].protected) return false;
    final sh = sheets[si];
    sh.merges.removeWhere((m) => m.overlaps(c1, r1, c2, r2));
    for (var r = r1; r <= r2; r++) {
      for (var c = c1; c <= c2; c++) {
        if (c == c1 && r == r1) continue;
        final cell = sh.at(c, r);
        if (cell != null && cell.raw.isNotEmpty) cell.setRaw('');
      }
    }
    sh.merges.add(MergeRange(c1, r1, c2, r2));
    sh.dirty();
    _changed();
    return true;
  }

  /// Hebt alle Verbindungen auf, die den Bereich berühren.
  bool unmerge(int si, int c1, int r1, int c2, int r2) {
    if (sheets[si].protected) return false;
    final sh = sheets[si];
    final n = sh.merges.length;
    sh.merges.removeWhere((m) => m.overlaps(c1, r1, c2, r2));
    if (sh.merges.length == n) return false;
    sh.dirty();
    _changed();
    return true;
  }

  /// Bedingte Formatierung an einer Zelle (null = keine).
  CondFmt? condAt(int si, int col, int row) =>
      sheets[si].condRules.isEmpty ? null : evaluateConditional(this, si, col, row);

  void addCond(int si, CondRule rule) {
    sheets[si].condRules.add(rule);
    _changed();
  }

  void removeCond(int si, int index) {
    if (index < 0 || index >= sheets[si].condRules.length) return;
    sheets[si].condRules.removeAt(index);
    _changed();
  }

  void replaceCond(int si, int index, CondRule rule) {
    if (index < 0 || index >= sheets[si].condRules.length) return;
    sheets[si].condRules[index] = rule;
    _changed();
  }

  /// Schaltet einen manuellen Seitenumbruch vor Zeile/Spalte [index] um. `true`, wenn er jetzt gesetzt ist.
  bool toggleBreak(int si, bool row, int index) {
    final set = row ? sheets[si].rowBreaks : sheets[si].colBreaks;
    final on = !set.remove(index);
    if (on) set.add(index);
    rev++;
    return on;
  }

  /// Ändert die Diagrammliste eines Blatts (hinzufügen, ersetzen, entfernen).
  void addChart(int si, SheetChart ch) {
    sheets[si].charts.add(ch);
    _changed();
  }

  void removeChart(int si, int index) {
    if (index < 0 || index >= sheets[si].charts.length) return;
    sheets[si].charts.removeAt(index);
    _changed();
  }

  /// Nach Verschieben/Ändern eines Diagramms Anzeige und Speicherstand neu anstoßen.
  void chartChanged() {
    condCache.clear();
    rev++;
  }

  void moveSheet(int from, int to) {
    if (from < 0 || from >= sheets.length || to < 0 || to >= sheets.length) return;
    final s = sheets.removeAt(from);
    sheets.insert(to, s);
    _changed();
  }

  void setColWidth(int si, int col, double? w) {
    // Was rechts der Spalte liegt, rückt mit.
    final sheet = sheets[si];
    final edge = _start(sheet.colWidths, col + 1, 96);
    final diff = (w ?? 96.0) - (sheet.colWidths[col] ?? 96.0);
    for (final i in sheet.images) {
      if (i.x >= edge) i.x += diff;
    }
    for (final c in sheet.charts) {
      if (c.x >= edge) c.x += diff;
    }
    if (w == null) {
      sheets[si].colWidths.remove(col);
    } else {
      sheets[si].colWidths[col] = w;
    }
    rev++;
  }

  void setRowHeight(int si, int row, double? h) {
    if (h == null) {
      sheets[si].rowHeights.remove(row);
    } else {
      sheets[si].rowHeights[row] = h;
    }
    rev++;
  }

  /// Verschiebt Formeltext für Kopieren/Ausfüllen. Kein Formeltext: unverändert.
  static String shiftRaw(String raw, int dc, int dr) {
    if (!raw.startsWith('=') || raw.length < 2 || (dc == 0 && dr == 0)) return raw;
    try {
      return '=${formulaText(shiftFormula(FormulaParser.parse(raw.substring(1)), dc, dr))}';
    } catch (_) {
      return raw;
    }
  }

  // ---- Datenüberprüfung

  /// Die Regel, die für die Zelle gilt (die zuletzt angelegte gewinnt).
  DataValidation? validationAt(int si, int col, int row) {
    if (si < 0 || si >= sheets.length) return null;
    final l = sheets[si].validations;
    for (var i = l.length - 1; i >= 0; i--) {
      if (l[i].contains(col, row)) return l[i];
    }
    return null;
  }

  /// Einträge einer Auswahlliste: feste Liste (mit `;`) oder Bezug/Name (`=Bereich`).
  List<String> validationOptions(int si, DataValidation v) {
    final src = v.a.trim();
    if (!src.startsWith('=')) {
      return [for (final t in src.split(';')) if (t.trim().isNotEmpty) t.trim()];
    }
    var ref = src.substring(1).trim();
    final nk = _nameKey(ref);
    if (nk != null) ref = names[nk]!;
    Node n;
    try {
      n = FormulaParser.parse(ref);
    } catch (_) {
      return const [];
    }
    int idx, r1, r2, c1, c2;
    if (n is RangeNode || n is RefNode) {
      final RefNode a = n is RangeNode ? n.a : n as RefNode;
      final RefNode b = n is RangeNode ? n.b : a;
      final i = a.sheet == null ? si : sheetIndexByName(a.sheet!);
      if (i == null) return const [];
      idx = i;
      r1 = math.min(a.row, b.row);
      r2 = math.max(a.row, b.row);
      c1 = math.min(a.col, b.col);
      c2 = math.max(a.col, b.col);
    } else {
      // Dynamische Quellen wie INDIRECT oder VERSCHIEBEN.
      try {
        final v = evalNode(n, EvalCtx(this, si));
        if (v is! RangeVal) return const [];
        idx = v.sheet;
        r1 = v.r1;
        r2 = v.r1 + v.rows - 1;
        c1 = v.c1;
        c2 = v.c1 + v.cols - 1;
      } catch (_) {
        return const [];
      }
    }
    if (idx < 0 || idx >= sheets.length) return const [];
    final out = <String>[];
    final seen = <String>{};
    outer:
    for (var r = r1; r <= r2; r++) {
      for (var c = c1; c <= c2; c++) {
        final t = displayAt(idx, c, r).trim();
        if (t.isEmpty || !seen.add(t.toLowerCase())) continue;
        out.add(t);
        if (out.length >= 500) break outer;
      }
    }
    return out;
  }

  /// Wert einer Grenze, die als Formel angegeben ist (`=B1`, `=HEUTE()`), als Zahl oder `null`.
  double? _boundValue(int si, String f) {
    try {
      var r = evalNode(FormulaParser.parse(f.substring(1)), EvalCtx(this, si));
      if (r is RangeVal) r = (r.rows == 1 && r.cols == 1) ? valueAt(r.sheet, r.c1, r.r1) : null;
      return r is num ? r.toDouble() : null;
    } catch (_) {
      return null;
    }
  }

  /// Prüft eine Eingabe gegen die Regel der Zelle. `null` = erlaubt (oder keine Regel).
  String? validateInput(int si, int col, int row, String text) {
    final v = validationAt(si, col, row);
    if (v == null) return null;
    return v.check(text, () => validationOptions(si, v), eval: (f) => _boundValue(si, f));
  }

  /// Link einer Zelle (`null` = keiner).
  String? linkAt(int si, int col, int row) => sheets[si].links[Sheet.key(col, row)];

  /// Setzt den Link einer Zelle; `null` entfernt ihn.
  void setLink(int si, int col, int row, String? target) {
    final sh = sheets[si];
    final k = Sheet.key(col, row);
    if (target == null || target.isEmpty) {
      if (sh.links.remove(k) == null) return;
    } else {
      sh.links[k] = target;
    }
    sh.dirty();
    _changed();
  }

  /// Kommentar einer Zelle (`null` = keiner).
  SheetNote? noteAt(int si, int col, int row) => sheets[si].notes[Sheet.key(col, row)];

  /// Setzt den Kommentar einer Zelle; leerer Text entfernt ihn.
  void setNote(int si, int col, int row, String text, [String author = '']) {
    final sh = sheets[si];
    final k = Sheet.key(col, row);
    if (text.trim().isEmpty) {
      if (sh.notes.remove(k) == null) return;
    } else {
      sh.notes[k] = SheetNote(text.trimRight(), author);
    }
    sh.dirty();
    _changed();
  }

  /// Legt für den Bereich eine Regel an (`v == null` entfernt sie). Bestehende Regeln
  /// werden im Bereich zurückgeschnitten.
  void setValidation(int si, int c1, int r1, int c2, int r2, DataValidation? v) {
    final l = sheets[si].validations;
    final keep = <DataValidation>[];
    for (final e in l) {
      keep.addAll(e.minus(c1, r1, c2, r2));
    }
    l
      ..clear()
      ..addAll(keep);
    if (v != null) l.add(v.copyAt(c1, r1, c2, r2));
    sheets[si].dirty();
    _changed();
  }

  // ---- Speichern

  String toJsonString({List<Uint8List>? imagePool}) => jsonEncode({
    'v': 1,
    if (names.isNotEmpty) 'nm': names,
    if (active > 0) 'a': active,
    if (tracking) 'tr': 1,
    's': [
      for (final sh in sheets)
        {
          'n': sh.name,
          'c': [
            for (final e in sh.cells.entries)
              if (!e.value.isEmpty)
                [
                  Sheet.colOf(e.key),
                  Sheet.rowOf(e.key),
                  e.value.raw,
                  if (!e.value.style.isDefault) e.value.style.toJson(),
                ],
          ],
          if (sh.base.isNotEmpty)
            'tb': [for (final e in sh.base.entries) [Sheet.colOf(e.key), Sheet.rowOf(e.key), e.value]],
          if (sh.trackLog.isNotEmpty) 'tl': sh.trackLog,
          if (sh.merges.isNotEmpty)
            'm': [for (final m in sh.merges) [m.c1, m.r1, m.c2, m.r2]],
          if (sh.freezeCols > 0 || sh.freezeRows > 0) 'fz': [sh.freezeCols, sh.freezeRows],
          if (sh.hiddenRows.isNotEmpty) 'hr': (sh.hiddenRows.toList()..sort()),
          if (sh.protected) 'pr': 1,
          if (sh.protected && sh.protectHash != null) 'ph': sh.protectHash,
          if (sh.filter != null) 'fl': sh.filter!.toJson(),
          if (sh.links.isNotEmpty)
            'hl': [for (final e in sh.links.entries) [Sheet.colOf(e.key), Sheet.rowOf(e.key), e.value]],
          if (sh.notes.isNotEmpty)
            'nt': [for (final e in sh.notes.entries) [Sheet.colOf(e.key), Sheet.rowOf(e.key), e.value.text, if (e.value.author.isNotEmpty) e.value.author]],
          if (sh.page != null) 'pg': sh.page!.toJson(),
          if (sh.rowBreaks.isNotEmpty) 'rb': (sh.rowBreaks.toList()..sort()),
          if (sh.colBreaks.isNotEmpty) 'cb': (sh.colBreaks.toList()..sort()),
          if (sh.charts.isNotEmpty) 'ch': [for (final c in sh.charts) c.toJson()],
          if (sh.images.isNotEmpty) 'im': [for (final i in sh.images) i.toJson(imagePool)],
          if (sh.pivots.isNotEmpty) 'pv': [for (final p in sh.pivots) p.toJson()],
          if (sh.condRules.isNotEmpty) 'cf': [for (final r in sh.condRules) r.toJson()],
          if (sh.validations.isNotEmpty) 'dv': [for (final v in sh.validations) v.toJson()],
          if (sh.colWidths.isNotEmpty)
            'cw': {for (final e in sh.colWidths.entries) '${e.key}': e.value},
          if (sh.rowHeights.isNotEmpty)
            'rh': {for (final e in sh.rowHeights.entries) '${e.key}': e.value},
        },
    ],
  });

  static Workbook fromJsonString(String source, {List<Uint8List>? imagePool}) {
    final j = jsonDecode(source) as Map<String, dynamic>;
    final wb = Workbook();
    wb.sheets.clear();
    wb.tracking = j['tr'] == 1;
    (j['nm'] as Map?)?.forEach((k, v) {
      if (k is String && v is String && validName(k)) wb.names[k] = v;
    });
    for (final s in (j['s'] as List? ?? const [])) {
      final m = (s as Map).cast<String, dynamic>();
      final sh = Sheet((m['n'] as String?) ?? 'Tabelle${wb.sheets.length + 1}');
      for (final t in (m['tb'] as List? ?? const [])) {
        if (t is List && t.length == 3 && t[0] is num && t[1] is num) {
          sh.base[Sheet.key((t[0] as num).toInt(), (t[1] as num).toInt())] = '${t[2]}';
        }
      }
      sh.trackLog.addAll([for (final t in (m['tl'] as List? ?? const [])) '$t']);
      for (final c in (m['c'] as List? ?? const [])) {
        final l = c as List;
        final col = (l[0] as num).toInt();
        final row = (l[1] as num).toInt();
        if (col < 0 || col >= maxSheetCols || row < 0 || row >= maxSheetRows) continue;
        sh.cells[Sheet.key(col, row)] = SheetCell(
          (l[2] as String?) ?? '',
          l.length > 3 && l[3] is Map
              ? CellStyle.fromJson((l[3] as Map).cast<String, dynamic>())
              : CellStyle.none,
        );
      }
      for (final x in (m['m'] as List? ?? const [])) {
        final l = (x as List).map((e) => (e as num).toInt()).toList();
        if (l.length == 4 &&
            l[0] >= 0 && l[1] >= 0 && l[2] >= l[0] && l[3] >= l[1] &&
            l[2] < maxSheetCols && l[3] < maxSheetRows) {
          sh.merges.add(MergeRange(l[0], l[1], l[2], l[3]));
        }
      }
      final fz = m['fz'];
      if (fz is List && fz.length == 2) {
        sh.freezeCols = (fz[0] as num).toInt().clamp(0, 200);
        sh.freezeRows = (fz[1] as num).toInt().clamp(0, 200);
      }
      for (final x in (m['hr'] as List? ?? const [])) {
        if (x is num && x >= 0) sh.hiddenRows.add(x.toInt());
      }
      sh.protected = m['pr'] == 1;
      sh.protectHash = sh.protected && m['ph'] is String ? m['ph'] as String : null;
      if (m['fl'] is Map) sh.filter = SheetFilter.fromJson((m['fl'] as Map).cast<String, dynamic>());
      for (final x in (m['hl'] as List? ?? const [])) {
        if (x is List && x.length >= 3 && x[0] is num && x[1] is num && x[2] is String && (x[2] as String).isNotEmpty) {
          sh.links[Sheet.key((x[0] as num).toInt(), (x[1] as num).toInt())] = x[2] as String;
        }
      }
      for (final x in (m['nt'] as List? ?? const [])) {
        if (x is List && x.length >= 3 && x[0] is num && x[1] is num && x[2] is String && (x[2] as String).isNotEmpty) {
          sh.notes[Sheet.key((x[0] as num).toInt(), (x[1] as num).toInt())] = SheetNote(x[2] as String, x.length > 3 && x[3] is String ? x[3] as String : '');
        }
      }
      if (m['pg'] is Map) sh.page = SheetPage.fromJson((m['pg'] as Map).cast<String, dynamic>());
      for (final x in (m['rb'] as List? ?? const [])) {
        if (x is num && x >= 0) sh.rowBreaks.add(x.toInt());
      }
      for (final x in (m['cb'] as List? ?? const [])) {
        if (x is num && x >= 0) sh.colBreaks.add(x.toInt());
      }
      for (final x in (m['ch'] as List? ?? const [])) {
        if (x is! Map) continue;
        final ch = SheetChart.fromJson(x.cast<String, dynamic>());
        if (ch != null) sh.charts.add(ch);
      }
      for (final x in (m['im'] as List? ?? const [])) {
        if (x is! Map) continue;
        final image = SheetImage.fromJson(x.cast<String, dynamic>(), imagePool);
        if (image != null) sh.images.add(image);
      }
      for (final x in (m['pv'] as List? ?? const [])) {
        if (x is! Map) continue;
        final p = SheetPivot.fromJson(x.cast<String, dynamic>());
        if (p != null) sh.pivots.add(p);
      }
      for (final x in (m['cf'] as List? ?? const [])) {
        if (x is! Map) continue;
        final rule = CondRule.fromJson(x.cast<String, dynamic>());
        if (rule != null) sh.condRules.add(rule);
      }
      for (final x in (m['dv'] as List? ?? const [])) {
        if (x is! Map) continue;
        final v = DataValidation.fromJson(x.cast<String, dynamic>());
        if (v != null) sh.validations.add(v);
      }
      (m['cw'] as Map?)?.forEach((k, v) => sh.colWidths[int.parse('$k')] = (v as num).toDouble());
      (m['rh'] as Map?)?.forEach((k, v) => sh.rowHeights[int.parse('$k')] = (v as num).toDouble());
      wb.sheets.add(sh);
    }
    if (wb.sheets.isEmpty) wb.sheets.add(Sheet('Tabelle1'));
    final a = (j['a'] as num?)?.toInt() ?? 0;
    wb.active = a >= 0 && a < wb.sheets.length ? a : 0;
    return wb;
  }
}
