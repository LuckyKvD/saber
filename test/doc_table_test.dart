import 'dart:convert';
import 'dart:typed_data';
import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:flutter_quill/flutter_quill.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:saber/data/doc_export.dart';
import 'package:saber/data/doc_layout.dart';
import 'package:saber/data/documents.dart';
import 'package:saber/pages/document/paged_editor.dart';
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

FederDoc _objDoc({int rows = 3, int cols = 2}) {
  final img = DocImage(
    data: Uint8List(0),
    ext: 'png',
    wPt: 300,
    hPt: 10,
    mode: 'wrap',
    hrel: 'margin',
    vrel: 'para',
    rows: [
      for (var r = 0; r < rows; r++)
        DocTableRow(
          table: 'o',
          widths: List.filled(cols, 1.0 / cols),
          cells: [for (var c = 0; c < cols; c++) _cell('Z $r/$c')],
          header: r == 0,
        ),
    ],
  );
  return FederDoc(
    delta: [
      {
        'insert': {docImageEmbed: 'o'},
      },
      {'insert': '${'Wort ' * 150}\n'},
    ],
    images: {'o': img},
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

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

  testWidgets('direkt in die Zelle schreiben und Spaltenrand ziehen', (tester) async {
    tester.view.physicalSize = const Size(800, 1100);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    final doc = FederDoc(delta: _tableDelta(2, 3));
    final controller = QuillController(
      document: Document.fromJson(doc.delta),
      selection: const TextSelection.collapsed(offset: 0),
    );
    final cellCtl = ValueNotifier<QuillController?>(null);
    DocLayout? layout;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Align(
            alignment: Alignment.topLeft,
            child: SizedBox(
              width: 800,
              height: 1100,
              child: PagedEditor(
                controller: controller,
                doc: doc,
                cellController: cellCtl,
                onLayout: (l) => layout = l,
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    final k = 784 / DocLayout.pageW;
    Offset view(Offset pt) => Offset(8 + pt.dx * k, 8 + pt.dy * k);

    final off = layout!.starts[1]; // erste Tabellenzeile
    final cell = layout!.tableCell(off, 1)!;
    await tester.tapAt(view(cell.rect.center));
    await tester.pump(const Duration(milliseconds: 300));
    expect(cellCtl.value, isNotNull, reason: 'Zelle ist in Bearbeitung');

    cellCtl.value!.replaceText(0, 0, 'Hallo ', null);
    await tester.pump(const Duration(milliseconds: 400));
    final row = rowAtOffset(controller.document.toDelta().toJson(), off)!;
    expect(row.cells[1].map((o) => (o as Map)['insert']).join(), contains('Hallo'));

    // Spaltenrand zwischen Spalte 0 und 1 nach rechts ziehen
    final before = layout!.tableCell(off, 0)!.rect.width;
    final edge = layout!.tableCell(off, 0)!.rect.right;
    await tester.dragFrom(view(Offset(edge, cell.rect.center.dy)), const Offset(60, 0));
    await tester.pump(const Duration(milliseconds: 400));
    expect(layout!.tableCell(off, 0)!.rect.width, greaterThan(before + 20));
    // gilt für alle Zeilen der Tabelle
    final second = layout!.tableCell(layout!.starts[2], 0)!;
    expect(second.rect.width, closeTo(layout!.tableCell(off, 0)!.rect.width, 0.5));

    // Zeilenhöhe per Ziehen am unteren Rand
    final h1 = layout!.tableCell(off, 1)!.rect;
    await tester.dragFrom(view(Offset(h1.center.dx, h1.bottom)), const Offset(0, 40));
    await tester.pump(const Duration(milliseconds: 400));
    expect(layout!.tableCell(off, 1)!.rect.height, greaterThan(h1.height + 20));

    // Tippen außerhalb beendet die Bearbeitung
    await tester.tapAt(view(const Offset(120, 60)));
    await tester.pump(const Duration(milliseconds: 300));
    expect(cellCtl.value, isNull);
  });

  test('Tabellen-Objekt: Höhe aus Inhalt, Trefferprüfung, Speichern, Word, Umfluss', () {
    final doc = _objDoc();
    final lay = DocLayout.build(doc);
    final m = doc.images['o']!;
    expect(m.isTable, isTrue);
    expect(m.hPt, closeTo(DocLayout.objTable(m).height, 0.01));
    expect(m.hPt, greaterThan(40));
    final placed = lay.pages.first.free.single;
    expect(placed.rect.width, closeTo(300, 0.01));
    final hit = lay.objTableAt(0, placed.rect.center);
    expect(hit, isNotNull);
    expect(hit!.id, 'o');
    final c = lay.objCell('o', 1, 1)!;
    expect(c.rows, 3);
    expect(c.rect.width, closeTo(150, 0.5));
    // Text läuft um die Tabelle herum: der erste Absatz ist zeilenweise gesetzt
    expect(lay.paras.first.flow, isNotNull);
    // Speichern und Laden
    final back = FederDoc.fromJsonString(doc.toJsonString());
    expect(back.images['o']!.rows, hasLength(3));
    expect(back.images['o']!.rows![0].header, isTrue);
    // Word: schwebende Tabelle
    final xml = utf8.decode(DocxExport.parts(doc)['word/document.xml']!);
    expect(xml, contains('<w:tblpPr'));
    expect('<w:tr>'.allMatches(xml), hasLength(3));
  });

  test('Tabellen-Objekt: Zeilen und Spalten ändern', () {
    final m = _objDoc().images['o']!;
    expect(applyObjTableAction(m, 1, 0, TableAction.rowBelow), isFalse);
    expect(m.rows, hasLength(4));
    applyObjTableAction(m, 0, 1, TableAction.colRight);
    expect(m.rows!.every((r) => r.cells.length == 3), isTrue);
    applyObjTableAction(m, 0, 0, TableAction.colDelete);
    expect(m.rows!.every((r) => r.cells.length == 2), isTrue);
    applyObjTableAction(m, 2, 0, TableAction.rowDelete);
    expect(m.rows, hasLength(3));
    expect(applyObjTableAction(m, 0, 0, TableAction.tableDelete), isTrue);
  });

  testWidgets('Tabellen-Objekt: in Zelle schreiben und Spalte ziehen', (tester) async {
    tester.view.physicalSize = const Size(800, 1100);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    final doc = _objDoc();
    final controller = QuillController(
      document: Document.fromJson(doc.delta),
      selection: const TextSelection.collapsed(offset: 0),
    );
    final cellCtl = ValueNotifier<QuillController?>(null);
    DocLayout? layout;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Align(
            alignment: Alignment.topLeft,
            child: SizedBox(
              width: 800,
              height: 1100,
              child: PagedEditor(
                controller: controller,
                doc: doc,
                cellController: cellCtl,
                onLayout: (l) => layout = l,
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    final k = 784 / DocLayout.pageW;
    Offset view(Offset pt) => Offset(8 + pt.dx * k, 8 + pt.dy * k);

    final cell = layout!.objCell('o', 1, 1)!;
    await tester.tapAt(view(cell.rect.center));
    await tester.pump(const Duration(milliseconds: 300));
    expect(cellCtl.value, isNotNull);
    cellCtl.value!.replaceText(0, 0, 'Hallo ', null);
    await tester.pump(const Duration(milliseconds: 400));
    final text = doc.images['o']!.rows![1].cells[1].map((o) => (o as Map)['insert']).join();
    expect(text, contains('Hallo'));

    final edge = layout!.objCell('o', 1, 0)!.rect;
    expect(cellCtl.value, isNotNull, reason: 'Zelle noch aktiv vor dem Ziehen');
    final g = await tester.startGesture(view(Offset(edge.right, edge.center.dy)));
    for (var i = 0; i < 6; i++) {
      await g.moveBy(const Offset(10, 0));
      await tester.pump(const Duration(milliseconds: 16));
    }
    await g.up();
    await tester.pump(const Duration(milliseconds: 400));
    final ws = [for (final r in doc.images['o']!.rows!) r.widths[0]];
    debugPrint('DIAG Spaltenbreiten nach Ziehen: $ws, Rand=$edge');
    expect(ws[0], greaterThan(0.55), reason: 'Breiten: $ws');
    expect(ws[2], greaterThan(0.55));
  });

  test('Tabellen-Objekt über einem Absatz von der Vorseite: Anker wandert an den Absatzanfang', () {
    final img = DocImage(
      data: Uint8List(0),
      ext: 'png',
      wPt: 300,
      hPt: 10,
      mode: 'wrap',
      hrel: 'margin',
      vrel: 'para',
      y: -DocLayout.pageH,
      rows: [
        DocTableRow(table: 'o', widths: [0.5, 0.5], cells: [_cell('a'), _cell('b')]),
      ],
    );
    final doc = FederDoc(
      delta: [
        {'insert': '${'Wort ' * 1000}\n'},
        {
          'insert': {docImageEmbed: 'o'},
        },
        {'insert': 'Ende\n'},
      ],
      images: {'o': img},
    );
    final lay = DocLayout.build(doc);
    final at = lay.starts[1];
    final r = lay.reanchorFor(at);
    expect(r, isNotNull, reason: 'Anker muss wandern');
    expect(r!.offset, lay.starts[0]);
    expect(r.y, greaterThan(DocLayout.pageH * 0.5));
  });

  testWidgets('Tabellen-Objekt: lang drücken und ziehen verschiebt die Tabelle', (tester) async {
    tester.view.physicalSize = const Size(800, 1100);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    final doc = _objDoc();
    final controller = QuillController(
      document: Document.fromJson(doc.delta),
      selection: const TextSelection.collapsed(offset: 0),
    );
    DocLayout? layout;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Align(
            alignment: Alignment.topLeft,
            child: SizedBox(
              width: 800,
              height: 1100,
              child: PagedEditor(controller: controller, doc: doc, onLayout: (l) => layout = l),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    final k = 784 / DocLayout.pageW;
    final cell = layout!.objCell('o', 1, 1)!;
    final start = Offset(8 + cell.rect.center.dx * k, 8 + cell.rect.center.dy * k);
    final x0 = doc.images['o']!.x;
    final g = await tester.startGesture(start);
    await tester.pump(const Duration(milliseconds: 700));
    for (var i = 0; i < 6; i++) {
      await g.moveBy(const Offset(10, 0));
      await tester.pump(const Duration(milliseconds: 16));
    }
    await g.up();
    await tester.pump(const Duration(milliseconds: 400));
    expect(doc.images['o']!.x, greaterThan(x0 + 20), reason: 'x vorher $x0, nachher ${doc.images['o']!.x}');
  });

  test('Tabellen-Objekt im leeren Dokument: danach folgt ein Absatz zum Weiterschreiben', () {
    final doc = FederDoc(delta: [
      {'insert': '\n'},
    ]);
    final c = QuillController(document: Document.fromJson(doc.delta), selection: const TextSelection.collapsed(offset: 0));
    insertTableObject(c, doc, 2, 2);
    final plain = c.document.toPlainText();
    expect(plain.length, greaterThanOrEqualTo(3));
    expect(plain.endsWith('\n\n'), isTrue, reason: 'Absatz nach dem Anker: ${plain.codeUnits}');
    expect(c.selection.baseOffset, 2);
  });

  test('Flache Tabelle im leeren Dokument: Absatz dahinter, Cursor dort', () {
    final c = QuillController.basic();
    insertTable(c, 2, 2);
    final plain = c.document.toPlainText();
    expect(plain.endsWith('\n'), isTrue);
    expect(c.selection.baseOffset, 4);
  });
}
