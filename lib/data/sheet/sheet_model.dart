import 'dart:convert';

import 'package:saber/data/sheet/sheet_format.dart';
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
  });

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
      font == null;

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
      other.fmt == fmt;

  @override
  int get hashCode =>
      Object.hash(align, fill, color, bold, italic, wrap, underline, strike, size, font, fmt);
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

class Sheet {
  Sheet(this.name);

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
  var _cache = <Map<int, Object?>>[];
  final Set<int> _stack = {};
  DateTime Function() clock = DateTime.now;

  /// Zählt bei jeder Änderung hoch (für die Anzeige).
  int rev = 0;

  void _changed() {
    _cache = [];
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

  @override
  int maxRow(int sheet) => sheets[sheet].maxRow;

  @override
  int maxCol(int sheet) => sheets[sheet].maxCol;

  @override
  DateTime now() => clock();

  @override
  Object? valueAt(int si, int col, int row) {
    if (si < 0 || si >= sheets.length) return SheetError.ref;
    final cell = sheets[si].cells[Sheet.key(col, row)];
    if (cell == null) return null;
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

  // ---- Zugriff

  Object? value(int si, int col, int row) => valueAt(si, col, row);

  NumFmt fmtAt(int si, int col, int row) =>
      sheets[si].at(col, row)?.style.numFmt ?? NumFmt.general;

  String displayAt(int si, int col, int row) {
    final cell = sheets[si].at(col, row);
    if (cell == null) return '';
    return formatValue(valueAt(si, col, row), cell.style.numFmt);
  }

  String rawAt(int si, int col, int row) => sheets[si].at(col, row)?.raw ?? '';

  CellStyle styleAt(int si, int col, int row) =>
      sheets[si].at(col, row)?.style ?? CellStyle.none;

  /// Setzt den Inhalt einer Zelle wie bei der Eingabe (erkennt Prozent,
  /// Währung, Datum und setzt dann das Format, wenn noch keins gewählt ist).
  void setInput(int si, int col, int row, String text) {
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

  void setStyle(int si, int col, int row, CellStyle style) {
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
    sheets.removeAt(i);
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
    }
    _changed();
    return null;
  }

  /// Fügt [count] Zeilen vor Zeile [at] ein (alle 0-basiert). Gibt `false`
  /// zurück (ohne etwas zu ändern), wenn dabei Inhalt aus dem Blatt fiele.
  bool insertRows(int si, int at, int count) => _restructure(si, true, at, count);

  /// Löscht [count] Zeilen ab Zeile [at]; Bezüge darauf werden zu #BEZUG!.
  bool deleteRows(int si, int at, int count) => _restructure(si, true, at, -count);

  bool insertCols(int si, int at, int count) => _restructure(si, false, at, count);

  bool deleteCols(int si, int at, int count) => _restructure(si, false, at, -count);

  bool _restructure(int si, bool rows, int at, int delta) {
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
    final sizes = rows ? sh.rowHeights : sh.colWidths;
    final moved = <int, double>{};
    sizes.forEach((i, w) {
      final nv = mapIdx(i);
      if (nv != null) moved[nv] = w;
    });
    sizes
      ..clear()
      ..addAll(moved);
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

  void moveSheet(int from, int to) {
    if (from < 0 || from >= sheets.length || to < 0 || to >= sheets.length) return;
    final s = sheets.removeAt(from);
    sheets.insert(to, s);
    _changed();
  }

  void setColWidth(int si, int col, double? w) {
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

  // ---- Speichern

  String toJsonString() => jsonEncode({
    'v': 1,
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
          if (sh.colWidths.isNotEmpty)
            'cw': {for (final e in sh.colWidths.entries) '${e.key}': e.value},
          if (sh.rowHeights.isNotEmpty)
            'rh': {for (final e in sh.rowHeights.entries) '${e.key}': e.value},
        },
    ],
  });

  static Workbook fromJsonString(String source) {
    final j = jsonDecode(source) as Map<String, dynamic>;
    final wb = Workbook();
    wb.sheets.clear();
    for (final s in (j['s'] as List? ?? const [])) {
      final m = (s as Map).cast<String, dynamic>();
      final sh = Sheet((m['n'] as String?) ?? 'Tabelle${wb.sheets.length + 1}');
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
      (m['cw'] as Map?)?.forEach((k, v) => sh.colWidths[int.parse('$k')] = (v as num).toDouble());
      (m['rh'] as Map?)?.forEach((k, v) => sh.rowHeights[int.parse('$k')] = (v as num).toDouble());
      wb.sheets.add(sh);
    }
    if (wb.sheets.isEmpty) wb.sheets.add(Sheet('Tabelle1'));
    return wb;
  }
}
