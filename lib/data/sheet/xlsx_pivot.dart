/// Pivot-Tabellen als Excel-Teile schreiben. Excel baut den Zwischenspeicher beim Öffnen
/// neu auf (`refreshOnLoad`); die Ergebniswerte stehen ohnehin in den Zellen.
library;

import 'package:saber/data/sheet/sheet_formula.dart';
import 'package:saber/data/sheet/sheet_model.dart';
import 'package:saber/data/sheet/sheet_pivot.dart';

const _head = '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>\n';
const _main = 'http://schemas.openxmlformats.org/spreadsheetml/2006/main';
const _rel = 'http://schemas.openxmlformats.org/officeDocument/2006/relationships';

String _esc(String s) => s.replaceAll('&', '&amp;').replaceAll('<', '&lt;').replaceAll('>', '&gt;').replaceAll('"', '&quot;');

/// Alle schreibbaren Pivot-Tabellen: (Blatt der Ausgabe, Tabelle).
List<(int, SheetPivot)> exportPivots(Workbook wb) => [
  for (var i = 0; i < wb.sheets.length; i++)
    for (final p in wb.sheets[i].pivots)
      if (p.valid && p.outW > 0 && wb.sheetIndexByName(p.source) != null) (i, p),
];

/// Die verschiedenen Werte eines Feldes in Anzeigereihenfolge.
List<Object?> _items(List<List<Object?>> records, int field) {
  final seen = <String, Object?>{};
  for (final r in records) {
    final v = r[field];
    seen.putIfAbsent(v is num ? 'n${v.toDouble()}' : 's${'${v ?? ''}'.toLowerCase()}', () => v);
  }
  return seen.values.toList()..sort(pivotCompare);
}

String _number(num v) => v == v.roundToDouble() && v.abs() < 1e15 ? '${v.toInt()}' : '$v';

String pivotCacheXml(Workbook wb, SheetPivot p) {
  final names = pivotFieldNames(wb, p.source, p.c1, p.r1, p.c2);
  final records = pivotRecords(wb, p);
  final axis = {...p.rows, ?p.column};
  final fields = StringBuffer();
  for (var f = 0; f < p.fields; f++) {
    final items = _items(records, f);
    final blank = items.any((v) => v == null || v == '');
    final numbers = [for (final v in items) if (v is num) v];
    final strings = items.any((v) => v != null && v != '' && v is! num);
    final attrs = StringBuffer();
    if (numbers.isNotEmpty) {
      if (!strings) attrs.write(' containsSemiMixedTypes="${blank ? 1 : 0}" containsString="0"');
      attrs.write(
        ' containsNumber="1" minValue="${_number(numbers.reduce((a, b) => a < b ? a : b))}" maxValue="${_number(numbers.reduce((a, b) => a > b ? a : b))}"',
      );
    }
    if (blank) attrs.write(' containsBlank="1"');
    final list = !axis.contains(f)
        ? ''
        : [
            for (final v in items)
              v == null || v == '' ? '<m/>' : (v is num ? '<n v="${_number(v)}"/>' : '<s v="${_esc('$v')}"/>'),
          ].join();
    fields.write(
      '<cacheField name="${_esc(names[f])}" numFmtId="0"><sharedItems$attrs${list.isEmpty ? '/>' : ' count="${items.length}">$list</sharedItems>'}</cacheField>',
    );
  }
  return '$_head<pivotCacheDefinition xmlns="$_main" xmlns:r="$_rel" saveData="0" refreshOnLoad="1">'
      '<cacheSource type="worksheet"><worksheetSource ref="${cellName(p.c1, p.r1)}:${cellName(p.c2, p.r2)}" sheet="${_esc(p.source)}"/></cacheSource>'
      '<cacheFields count="${p.fields}">$fields</cacheFields></pivotCacheDefinition>';
}

String pivotTableXml(Workbook wb, SheetPivot p, int no) {
  final names = pivotFieldNames(wb, p.source, p.c1, p.r1, p.c2);
  final records = pivotRecords(wb, p);
  final fields = StringBuffer();
  for (var f = 0; f < p.fields; f++) {
    final axis = p.rows.contains(f) ? 'axisRow' : (p.column == f ? 'axisCol' : null);
    final data = p.values.any((v) => v.field == f) ? ' dataField="1"' : '';
    if (axis == null) {
      fields.write('<pivotField$data compact="0" outline="0" showAll="0"/>');
    } else {
      final n = _items(records, f).length;
      fields.write(
        '<pivotField axis="$axis"$data compact="0" outline="0" showAll="0" defaultSubtotal="0"><items count="$n">${[for (var i = 0; i < n; i++) '<item x="$i"/>'].join()}</items></pivotField>',
      );
    }
  }
  final cols = [?p.column, if (p.values.length > 1) -2];
  return '$_head<pivotTableDefinition xmlns="$_main" name="Pivot$no" cacheId="$no" dataCaption="Werte" compact="0" compactData="0" outline="0" outlineData="0">'
      '<location ref="${cellName(p.col, p.row)}:${cellName(p.col + p.outW - 1, p.row + p.outH - 1)}" firstHeaderRow="1" firstDataRow="${p.column != null && p.values.length == 1 ? 2 : 1}" firstDataCol="${p.rows.length}"/>'
      '<pivotFields count="${p.fields}">$fields</pivotFields>'
      '<rowFields count="${p.rows.length}">${[for (final f in p.rows) '<field x="$f"/>'].join()}</rowFields>'
      '${cols.isEmpty ? '' : '<colFields count="${cols.length}">${[for (final f in cols) '<field x="$f"/>'].join()}</colFields>'}'
      '<dataFields count="${p.values.length}">${[for (final v in p.values) '<dataField name="${_esc('${pivotAggs[v.agg]} von ${names[v.field]}')}" fld="${v.field}" subtotal="${v.agg}" baseField="0" baseItem="0"/>'].join()}</dataFields>'
      '<pivotTableStyleInfo name="PivotStyleLight16" showRowHeaders="1" showColHeaders="1"/></pivotTableDefinition>';
}

String pivotTableRels(int no) =>
    '$_head<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">'
    '<Relationship Id="rId1" Type="$_rel/pivotCacheDefinition" Target="../pivotCache/pivotCacheDefinition$no.xml"/></Relationships>';
