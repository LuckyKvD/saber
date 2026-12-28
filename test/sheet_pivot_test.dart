import 'dart:convert';

import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:saber/data/odf/ods_io.dart';
import 'package:saber/data/sheet/sheet_model.dart';
import 'package:saber/data/sheet/sheet_pivot.dart';
import 'package:saber/data/sheet/xlsx_io.dart';

Workbook _sample() {
  final wb = Workbook();
  final data = [
    ['Ort', 'Jahr', 'Menge'],
    ['Nord', '2025', '10'],
    ['Süd', '2025', '5,5'],
    ['Nord', '2026', '7'],
    ['Nord', '2025', '3'],
  ];
  for (var r = 0; r < data.length; r++) {
    for (var c = 0; c < 3; c++) {
      wb.setRaw(0, c, r, data[r][c]);
    }
  }
  wb.addSheet('Pivot');
  return wb;
}

SheetPivot _pivot(Workbook wb, {int? column, List<PivotValue>? values}) => SheetPivot(
  source: wb.sheets[0].name,
  c1: 0,
  r1: 0,
  c2: 2,
  r2: 4,
  col: 0,
  row: 0,
  rows: [0],
  column: column,
  values: values ?? [PivotValue(2)],
);

List<List<String>> _shown(Workbook wb) {
  final p = wb.sheets[1].pivots.single;
  return [
    for (var r = p.row; r < p.row + p.outH; r++) [for (var c = p.col; c < p.col + p.outW; c++) wb.displayAt(1, c, r)],
  ];
}

void main() {
  test('dump', () {
    final wb = _sample();
    wb.putPivot(1, _pivot(wb, column: 1));
    for (final (name, bytes) in [('pv.xlsx', XlsxExport.build(wb)), ('pv.ods', OdsExport.build(wb))]) {
      final b = base64Encode(bytes);
      for (var i = 0; i < b.length; i += 4000) {
        // ignore: avoid_print
        print('DUMP $name ${b.substring(i, i + 4000 > b.length ? b.length : i + 4000)}');
      }
    }
  });

  test('Summen mit Spaltenfeld und Gesamtergebnis', () {
    final wb = _sample();
    expect(wb.putPivot(1, _pivot(wb, column: 1)), isNull);
    expect(_shown(wb), [
      ['Ort', '2025', '2026', 'Gesamtergebnis'],
      ['Nord', '13', '7', '20'],
      ['Süd', '5,5', '', '5,5'],
      ['Gesamtergebnis', '18,5', '7', '25,5'],
    ]);
  });

  test('Aktualisieren, ändern und entfernen', () {
    final wb = _sample();
    wb.putPivot(1, _pivot(wb));
    wb.setRaw(0, 2, 1, '20');
    final old = wb.sheets[1].pivots.single;
    expect(wb.putPivot(1, old.copy(), old: old), isNull);
    expect(wb.displayAt(1, 1, 1), '30');
    final now = wb.sheets[1].pivots.single;
    expect(wb.putPivot(1, _pivot(wb, values: [PivotValue(2, 'count'), PivotValue(2, 'max')]), old: now), isNull);
    expect(_shown(wb).first, ['Ort', 'Anzahl von Menge', 'Maximum von Menge']);
    expect(wb.removePivot(1, wb.sheets[1].pivots.single), isTrue);
    expect(wb.displayAt(1, 0, 0), '');
  });

  test('Belegte Zellen werden nicht überschrieben', () {
    final wb = _sample();
    wb.setRaw(1, 1, 2, 'wichtig');
    expect(wb.putPivot(1, _pivot(wb)), contains('B3'));
    expect(wb.sheets[1].pivots, isEmpty);
    expect(wb.putPivot(0, _pivot(wb)), isNotNull);
  });

  for (final (name, trip) in [
    ('Feder', (Workbook w) => Workbook.fromJsonString(w.toJsonString())),
    ('Excel', (Workbook w) => XlsxImport.parse(XlsxExport.build(w)).workbook),
    ('OpenDocument', (Workbook w) => OdsImport.parse(OdsExport.build(w)).workbook),
  ]) {
    test('Rundreise $name', () {
      final wb = _sample();
      wb.putPivot(1, _pivot(wb, column: 1, values: [PivotValue(2), PivotValue(2, 'average')]));
      final back = trip(wb);
      final p = back.sheets[1].pivots.single;
      expect([p.source, p.c1, p.r1, p.c2, p.r2], [wb.sheets[0].name, 0, 0, 2, 4]);
      expect([p.rows, p.column, for (final v in p.values) '${v.field}${v.agg}'], [
        [0],
        1,
        '2sum',
        '2average',
      ]);
      final old = wb.sheets[1].pivots.single;
      expect([p.col, p.row, p.outW, p.outH], [old.col, old.row, old.outW, old.outH]);
      expect(back.putPivot(1, p.copy(), old: p), isNull);
    });
  }

  test('Excel-Teile vorhanden', () {
    final wb = _sample();
    wb.putPivot(1, _pivot(wb));
    final names = [for (final f in ZipDecoder().decodeBytes(XlsxExport.build(wb))) f.name];
    expect(
      names,
      containsAll(['xl/pivotTables/pivotTable1.xml', 'xl/pivotTables/_rels/pivotTable1.xml.rels', 'xl/pivotCache/pivotCacheDefinition1.xml']),
    );
  });
}
