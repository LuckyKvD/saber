/// Pivot-Tabellen: Daten eines Bereichs nach Feldern gruppiert zusammenfassen.
///
/// Das Ergebnis steht als feste Werte im Blatt; „Aktualisieren“ rechnet es neu.
library;

import 'package:saber/data/sheet/sheet_format.dart';
import 'package:saber/data/sheet/sheet_formula.dart';
import 'package:saber/data/sheet/sheet_model.dart';

/// Zusammenfassungen (Namen wie in Excel und OpenDocument) mit deutscher Anzeige.
const pivotAggs = {'sum': 'Summe', 'count': 'Anzahl', 'average': 'Mittelwert', 'min': 'Minimum', 'max': 'Maximum'};

class PivotValue {
  PivotValue(this.field, [this.agg = 'sum']);

  /// Spalte im Quellbereich (0 = erste).
  int field;
  String agg;
}

class SheetPivot {
  SheetPivot({
    required this.source,
    required this.c1,
    required this.r1,
    required this.c2,
    required this.r2,
    required this.col,
    required this.row,
    required this.rows,
    this.column,
    required this.values,
    this.outW = 0,
    this.outH = 0,
  });

  /// Blattname und Bereich der Quelldaten (erste Zeile = Überschriften).
  String source;
  int c1, r1, c2, r2;

  /// Linke obere Ecke der Ausgabe und ihre Größe.
  int col, row, outW, outH;

  /// Zeilenfelder, optionales Spaltenfeld, Werte.
  List<int> rows;
  int? column;
  List<PivotValue> values;

  int get fields => c2 - c1 + 1;

  bool covers(int c, int r) => c >= col && c < col + outW && r >= row && r < row + outH;

  bool get valid =>
      fields > 0 &&
      r2 > r1 &&
      rows.isNotEmpty &&
      values.isNotEmpty &&
      [...rows, ?column, for (final v in values) v.field].every((f) => f >= 0 && f < fields) &&
      values.every((v) => pivotAggs.containsKey(v.agg));

  SheetPivot copy() => SheetPivot.fromJson(toJson())!;

  Map<String, dynamic> toJson() => {
    's': source,
    'r': [c1, r1, c2, r2],
    'o': [col, row, outW, outH],
    'rf': rows,
    'cf': ?column,
    'v': [for (final v in values) [v.field, v.agg]],
  };

  static SheetPivot? fromJson(Map<String, dynamic> j) {
    try {
      final r = (j['r'] as List).cast<num>(), o = (j['o'] as List).cast<num>();
      final p = SheetPivot(
        source: j['s'] as String,
        c1: r[0].toInt(),
        r1: r[1].toInt(),
        c2: r[2].toInt(),
        r2: r[3].toInt(),
        col: o[0].toInt(),
        row: o[1].toInt(),
        outW: o[2].toInt(),
        outH: o[3].toInt(),
        rows: [for (final x in j['rf'] as List) (x as num).toInt()],
        column: (j['cf'] as num?)?.toInt(),
        values: [for (final x in j['v'] as List) PivotValue(((x as List)[0] as num).toInt(), x[1] as String)],
      );
      return p.valid ? p : null;
    } catch (_) {
      return null;
    }
  }
}

/// Eine Zelle des Ergebnisses.
typedef PivotCell = ({Object? value, NumFmt? fmt, bool bold});

/// Überschriften der Quelle; leere heißen wie die Spalte.
List<String> pivotFieldNames(Workbook wb, String source, int c1, int r1, int c2) {
  final si = wb.sheetIndexByName(source);
  final out = <String>[];
  for (var c = c1; c <= c2; c++) {
    var name = si == null ? '' : wb.displayAt(si, c, r1).trim();
    if (name.isEmpty) name = 'Spalte ${colNameOf(c)}';
    var unique = name;
    for (var i = 2; out.contains(unique); i++) {
      unique = '$name$i';
    }
    out.add(unique);
  }
  return out;
}

/// Sortierung wie in Excel: Zahlen, dann Texte, dann Leeres.
int pivotCompare(Object? a, Object? b) {
  int rank(Object? v) => v is num ? 0 : (v == null || v == '' ? 3 : (v is bool ? 2 : 1));
  final d = rank(a) - rank(b);
  if (d != 0) return d;
  if (a is num && b is num) return a.compareTo(b);
  return '$a'.toLowerCase().compareTo('$b'.toLowerCase());
}

String _key(Object? v) => v is num ? 'n${v.toDouble()}' : (v == null || v == '' ? '' : 's${'$v'.toLowerCase()}');

/// Die Datensätze der Quelle (leere Zeilen ausgelassen).
List<List<Object?>> pivotRecords(Workbook wb, SheetPivot p) {
  final si = wb.sheetIndexByName(p.source);
  if (si == null) return const [];
  final last = p.r2 < wb.sheets[si].maxRow ? p.r2 : wb.sheets[si].maxRow;
  return [
    for (var r = p.r1 + 1; r <= last; r++)
      if ([for (var c = p.c1; c <= p.c2; c++) wb.valueAt(si, c, r)] case final rec when rec.any((v) => v != null && v != '')) rec,
  ];
}

Object? _aggregate(String agg, Iterable<List<Object?>> records, int field) {
  if (agg == 'count') return records.where((r) => r[field] != null && r[field] != '').length.toDouble();
  final n = [
    for (final r in records)
      if (r[field] case final num v) v.toDouble(),
  ];
  if (n.isEmpty) return null;
  return switch (agg) {
    'average' => n.reduce((a, b) => a + b) / n.length,
    'min' => n.reduce((a, b) => a < b ? a : b),
    'max' => n.reduce((a, b) => a > b ? a : b),
    _ => n.reduce((a, b) => a + b),
  };
}

/// Das Ergebnis als Raster: Kopfzeile, Gruppen, Gesamtergebnis.
List<List<PivotCell>> pivotGrid(Workbook wb, SheetPivot p) {
  final si = wb.sheetIndexByName(p.source);
  if (si == null || !p.valid) return const [];
  final names = pivotFieldNames(wb, p.source, p.c1, p.r1, p.c2);
  final records = pivotRecords(wb, p);
  NumFmt? fmtOf(int f) => wb.sheets[si].at(p.c1 + f, p.r1 + 1)?.style.fmt;
  PivotCell text(String s, {bool bold = false}) => (value: s, fmt: null, bold: bold);
  PivotCell label(Object? v, int f) => (value: v == null || v == '' ? '(Leer)' : v, fmt: v is num ? fmtOf(f) : null, bold: false);
  String shown(Object? v, int f) => v == null || v == '' ? '(Leer)' : (v is num ? formatValue(v, (wb.sheets[si].at(p.c1 + f, p.r1 + 1)?.style ?? CellStyle.none).numFmt) : '$v');
  String valueName(PivotValue v) => '${pivotAggs[v.agg]} von ${names[v.field]}';

  final groups = <String, List<List<Object?>>>{};
  for (final r in records) {
    (groups[[for (final f in p.rows) _key(r[f])].join('\u0001')] ??= []).add(r);
  }
  final ordered = groups.values.toList()
    ..sort((a, b) {
      for (final f in p.rows) {
        final d = pivotCompare(a.first[f], b.first[f]);
        if (d != 0) return d;
      }
      return 0;
    });
  final columns = <String, Object?>{};
  if (p.column case final cf?) {
    for (final r in records) {
      columns.putIfAbsent(_key(r[cf]), () => r[cf]);
    }
  }
  final colKeys = columns.keys.toList()..sort((a, b) => pivotCompare(columns[a], columns[b]));

  List<PivotCell> figures(List<List<Object?>> recs, {bool bold = false}) {
    PivotCell cell(Iterable<List<Object?>> part, PivotValue v) =>
        (value: _aggregate(v.agg, part, v.field), fmt: v.agg == 'count' ? null : fmtOf(v.field), bold: bold);
    return [
      for (final k in colKeys)
        for (final v in p.values)
          if (recs.where((r) => _key(r[p.column!]) == k) case final part)
            part.isEmpty ? (value: null, fmt: null, bold: bold) : cell(part, v),
      for (final v in p.values) cell(recs, v),
    ];
  }

  final width = p.rows.length + (colKeys.length + 1) * p.values.length;
  return [
    // Kopfzeile wie in Excel und Calc: Wertname links, Name des Spaltenfelds darüber.
    if (p.column case final cf? when p.values.length == 1)
      [
        for (var i = 0; i < width; i++)
          text(i == 0 ? valueName(p.values.first) : (i == p.rows.length ? names[cf] : ''), bold: true),
      ],
    [
      for (final f in p.rows) text(names[f], bold: true),
      for (final k in colKeys)
        for (final v in p.values)
          text(p.values.length == 1 ? shown(columns[k], p.column!) : '${shown(columns[k], p.column!)} – ${valueName(v)}', bold: true),
      for (final v in p.values)
        text(p.column == null ? valueName(v) : (p.values.length == 1 ? 'Gesamtergebnis' : 'Gesamt – ${valueName(v)}'), bold: true),
    ],
    for (final g in ordered) [for (final f in p.rows) label(g.first[f], f), ...figures(g)],
    [
      for (var i = 0; i < p.rows.length; i++) text(i == 0 ? 'Gesamtergebnis' : '', bold: true),
      ...figures(records, bold: true),
    ],
  ];
}

String _raw(Object? v) {
  if (v == null) return '';
  if (v is bool) return v ? 'WAHR' : 'FALSCH';
  if (v is num) return rawNumber(v.toDouble());
  final s = '$v';
  if (s.isEmpty) return '';
  return s.startsWith('=') || s.startsWith("'") || parseLiteral(s).value != s ? "'$s" : s;
}

extension PivotOps on Workbook {
  /// Die Pivot-Tabelle auf Blatt [si], in deren Ausgabe die Zelle liegt.
  SheetPivot? pivotAt(int si, int col, int row) {
    for (final p in sheets[si].pivots) {
      if (p.covers(col, row)) return p;
    }
    return null;
  }

  /// Berechnet [next] und schreibt es auf Blatt [si]; ersetzt [old]. Liefert eine Meldung,
  /// wenn das nicht geht (dann bleibt alles, wie es ist).
  String? putPivot(int si, SheetPivot next, {SheetPivot? old}) {
    final sh = sheets[si];
    if (sh.protected) return 'Das Blatt ist geschützt.';
    final grid = pivotGrid(this, next);
    if (grid.isEmpty) return 'Die Quelldaten fehlen oder die Felder passen nicht.';
    final w = grid.first.length, h = grid.length;
    if (next.col + w > maxSheetCols || next.row + h > maxSheetRows) return 'Das Ergebnis passt nicht auf das Blatt.';
    for (var r = next.row; r < next.row + h; r++) {
      for (var c = next.col; c < next.col + w; c++) {
        if (old != null && old.covers(c, r)) continue;
        if ((sh.at(c, r)?.raw ?? '').isNotEmpty) return 'Kein Platz: ${cellName(c, r)} ist belegt.';
        if (next.source == sh.name && c >= next.c1 && c <= next.c2 && r >= next.r1 && r <= next.r2) {
          return 'Das Ergebnis würde die Quelldaten überschreiben.';
        }
      }
    }
    if (old != null) _clearPivot(si, old);
    for (var r = 0; r < h; r++) {
      for (var c = 0; c < w; c++) {
        final cell = grid[r][c];
        setRaw(si, next.col + c, next.row + r, _raw(cell.value));
        var style = sh.at(next.col + c, next.row + r)?.style ?? CellStyle.none;
        style = style.copyWith(bold: cell.bold).withFmt(cell.fmt);
        setStyle(si, next.col + c, next.row + r, style);
      }
    }
    next
      ..outW = w
      ..outH = h;
    final at = old == null ? -1 : sh.pivots.indexOf(old);
    at < 0 ? sh.pivots.add(next) : sh.pivots[at] = next;
    return null;
  }

  void _clearPivot(int si, SheetPivot p) {
    for (var r = p.row; r < p.row + p.outH; r++) {
      for (var c = p.col; c < p.col + p.outW; c++) {
        setRaw(si, c, r, '');
        final cell = sheets[si].at(c, r);
        if (cell != null) setStyle(si, c, r, CellStyle.none);
      }
    }
  }

  /// Pivot-Tabelle samt Ausgabe entfernen.
  bool removePivot(int si, SheetPivot p) {
    if (sheets[si].protected || !sheets[si].pivots.contains(p)) return false;
    _clearPivot(si, p);
    sheets[si].pivots.remove(p);
    return true;
  }
}
