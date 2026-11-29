import 'dart:convert';
import 'dart:ui';

import 'package:flutter_quill/flutter_quill.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:saber/data/doc_export.dart';
import 'package:saber/data/doc_layout.dart';
import 'package:saber/data/documents.dart';
import 'package:saber/pages/document/table_edit.dart';

List<dynamic> _cell(String t) => [
  {'insert': '$t\n'},
];

List<dynamic> _tableDelta(int rows, int cols, {String text = 'Zelle'}) {
  final out = <dynamic>[
    {'insert': 'Vor der Tabelle\n'},
  ];
  for (var r = 0; r < rows; r++) {
    final row = DocTableRow(
      table: 't1',
      widths: List.filled(cols, 1.0 / cols),
      cells: [for (var c = 0; c < cols; c++) _cell('$text $r/$c')],
      header: r == 0,
    );
    out.add({
      'insert': {docRowEmbed: row.encode()},
    });
    out.add({'insert': '\n'});
  }
  out.add({'insert': 'Nach der Tabelle\n'});
  return out;
}

void main() {
  test('Tabellenzeilen werden als eigene Absätze gesetzt, ohne Abstand dazwischen', () {
    final lay = DocLayout.build(FederDoc(delta: _tableDelta(3, 3)));
    final rows = [for (final p in lay.paras) if (p.table != null) p];
    expect(rows, hasLength(3));
    for (final r in rows) {
      expect(r.table!.cells, hasLength(3));
      expect(r.table!.height, greaterThanOrEqualTo(18));
    }
    final parts = lay.pages.first.parts;
    // parts[0] = Text davor, 1..3 = Zeilen
    final a = parts[1], b = parts[2];
    expect(b.y - (a.y + a.height), closeTo(0, 0.01));
    // Text danach hat wieder den normalen Absatzabstand
    final last = parts[3], after = parts[4];
    expect(after.y - (last.y + last.height), closeTo(DocLayout.spaceAfter, 0.01));
  });

  test('lange Tabelle bricht zeilenweise um, keine Zeile wird zerrissen', () {
    final lay = DocLayout.build(FederDoc(delta: _tableDelta(120, 4)));
    expect(lay.pages.length, greaterThan(1));
    for (final pg in lay.pages) {
      for (final part in pg.parts) {
        if (lay.paras[part.para].table == null) continue;
        expect(part.firstLine, 0);
        expect(part.endLine, 1);
      }
    }
  });

  test('Zellen mit viel Text machen die Zeile höher, Spalten teilen die Breite', () {
    final short = DocLayout.build(FederDoc(delta: _tableDelta(1, 2, text: 'a')));
    final longText = 'sehr langer Text ' * 30;
    final long = DocLayout.build(FederDoc(delta: _tableDelta(1, 2, text: longText)));
    final hs = short.paras.firstWhere((p) => p.table != null).table!.height;
    final hl = long.paras.firstWhere((p) => p.table != null).table!.height;
    expect(hl, greaterThan(hs * 3));
    final t = short.paras.firstWhere((p) => p.table != null).table!;
    expect(t.cells[0].rect.width, closeTo(t.cells[1].rect.width, 0.01));
    expect(t.cells[1].rect.right, closeTo(short.contentW, 0.5));
  });

  test('Antippen findet Zeile und Spalte', () {
    final lay = DocLayout.build(FederDoc(delta: _tableDelta(2, 3)));
    final part = lay.pages.first.parts[2]; // zweite Zeile
    final x0 = lay.left;
    final w = lay.contentW;
    final hit = lay.tableAt(0, Offset(x0 + w * 0.8, part.y + 5));
    expect(hit, isNotNull);
    expect(hit!.col, 2);
    expect(hit.offset, lay.starts[part.para]);
    expect(lay.tableAt(0, Offset(x0 + 10, part.y - 40)), isNull);
  });

  test('Word-Export: <w:tbl> mit Zeilen, Spalten und Kopfzeile', () {
    final parts = DocxExport.parts(FederDoc(delta: _tableDelta(3, 2)));
    final xml = utf8.decode(parts['word/document.xml']!);
    expect('<w:tbl>'.allMatches(xml), hasLength(1));
    expect('<w:tr>'.allMatches(xml), hasLength(3));
    expect('<w:gridCol '.allMatches(xml), hasLength(2));
    expect(xml, contains('<w:tblHeader/>'));
    expect(xml, contains('Zelle 1/1'));
    expect(xml, contains('Nach der Tabelle'));
  });

  test('Tabelle einfügen und bearbeiten (Zeilen/Spalten)', () {
    final c = QuillController.basic();
    insertTable(c, 2, 3);
    List<TableRowAt> rows() {
      final d = c.document.toDelta().toJson();
      final first = rowAtOffset(d, 0);
      return first == null ? [] : tableRowsOf(d, first.table);
    }

    expect(rows(), hasLength(2));
    expect(rows().first.row.header, isTrue);
    expect(rows().first.row.cells, hasLength(3));
    // Spalte rechts von Spalte 1 einfügen: alle Zeilen haben 4 Zellen
    applyTableAction(c, 0, 1, TableAction.colRight);
    expect(rows().every((r) => r.row.cells.length == 4), isTrue);
    final sum = rows().first.row.widths.fold<double>(0, (a, b) => a + b);
    expect(sum, closeTo(1, 0.001));
    // Zeile unterhalb
    applyTableAction(c, 0, 0, TableAction.rowBelow);
    expect(rows(), hasLength(3));
    // Spalte löschen
    applyTableAction(c, 0, 0, TableAction.colDelete);
    expect(rows().every((r) => r.row.cells.length == 3), isTrue);
    // Zeile löschen
    applyTableAction(c, 0, 0, TableAction.rowDelete);
    expect(rows(), hasLength(2));
    // ganze Tabelle weg
    applyTableAction(c, 0, 0, TableAction.tableDelete);
    expect(rowAtOffset(c.document.toDelta().toJson(), 0), isNull);
  });
}
