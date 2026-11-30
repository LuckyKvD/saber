import 'dart:math' as math;

import 'package:saber/data/documents.dart';
import 'package:saber/data/sheet/sheet_formula.dart';
import 'package:saber/data/sheet/sheet_model.dart';

typedef SheetBox = ({int c1, int r1, int c2, int r2});

/// Liest „A1:C6“ oder „B2“ (auch Kleinschreibung, `$`). `null` bei Fehlern.
SheetBox? parseSheetBox(String text) {
  final parts = text.trim().replaceAll(r'$', '').split(':');
  if (parts.isEmpty || parts.length > 2 || parts.first.isEmpty) return null;
  final a = parseCellRef(parts.first.trim().toUpperCase());
  final b = parts.length == 2 ? parseCellRef(parts.last.trim().toUpperCase()) : a;
  if (a == null || b == null) return null;
  return (
    c1: math.min(a.col, b.col),
    r1: math.min(a.row, b.row),
    c2: math.max(a.col, b.col),
    r2: math.max(a.row, b.row),
  );
}

/// Genutzter Bereich des Blatts (leer → A1).
SheetBox usedBox(Workbook wb, int si) {
  final sh = wb.sheets[si];
  var c2 = 0, r2 = 0;
  for (final k in sh.cells.keys) {
    final c = Sheet.colOf(k), r = k ~/ maxSheetCols;
    if (sh.cells[k]!.isEmpty) continue;
    c2 = math.max(c2, c);
    r2 = math.max(r2, r);
  }
  return (c1: 0, r1: 0, c2: c2, r2: r2);
}

const maxDocTableCols = 12;
const maxDocTableRows = 300;

/// Wandelt einen Tabellenbereich in Zeilen einer Dokumenttabelle um
/// (Momentaufnahme der angezeigten Werte; ausgeblendete Zeilen entfallen,
/// Zahlen rechtsbündig, Fett aus dem Zellformat, Kopfzeile fett).
List<DocTableRow> sheetBoxToRows(Workbook wb, int si, SheetBox b, {required String tableId, bool header = true, Map<String, dynamic>? src}) {
  final hidden = wb.hiddenRowSet(si);
  final cols = b.c2 - b.c1 + 1;
  final texts = <List<String>>[];
  final nums = <List<bool>>[];
  final bolds = <List<bool>>[];
  for (var r = b.r1; r <= b.r2; r++) {
    if (hidden.contains(r)) continue;
    final t = <String>[], n = <bool>[], bo = <bool>[];
    for (var c = b.c1; c <= b.c2; c++) {
      t.add(wb.displayAt(si, c, r));
      final v = wb.valueAt(si, c, r);
      n.add(v is num);
      bo.add(wb.styleAt(si, c, r).bold);
    }
    texts.add(t);
    nums.add(n);
    bolds.add(bo);
  }
  final weights = [
    for (var c = 0; c < cols; c++)
      math.min(40, math.max(4, [for (final row in texts) row[c].length].fold<int>(0, math.max))).toDouble(),
  ];
  final sum = weights.fold<double>(0, (a, b) => a + b);
  final widths = [for (final w in weights) math.max(0.06, w / sum)];
  final wsum = widths.fold<double>(0, (a, b) => a + b);
  final norm = [for (final w in widths) w / wsum];
  return [
    for (var i = 0; i < texts.length; i++)
      DocTableRow(
        table: tableId,
        widths: norm,
        header: header && i == 0,
        src: src,
        cells: [
          for (var c = 0; c < cols; c++)
            texts[i][c].isEmpty
                ? <dynamic>[]
                : <dynamic>[
                    {
                      'insert': texts[i][c],
                      if ((header && i == 0) || bolds[i][c]) 'attributes': {'bold': true},
                    },
                    {
                      'insert': '\n',
                      if (nums[i][c]) 'attributes': {'align': 'right'},
                    },
                  ],
        ],
      ),
  ];
}
