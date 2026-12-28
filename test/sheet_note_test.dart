import 'dart:convert';

import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:saber/data/odf/ods_io.dart';
import 'package:saber/data/sheet/sheet_model.dart';
import 'package:saber/data/sheet/xlsx_io.dart';

Workbook _sample() {
  final wb = Workbook();
  wb.setRaw(0, 0, 0, 'Posten');
  wb.setRaw(0, 0, 1, '12');
  wb.setNote(0, 0, 1, 'Bitte prüfen\nzweite Zeile', 'Redaktion');
  wb.setNote(0, 2, 4, 'Leere Zelle mit <Kommentar>');
  return wb;
}

void _expect(Workbook wb) {
  final n = wb.noteAt(0, 0, 1)!;
  expect(n.text, 'Bitte prüfen\nzweite Zeile');
  expect(n.author, 'Redaktion');
  expect(wb.noteAt(0, 2, 4)?.text, 'Leere Zelle mit <Kommentar>');
  expect(wb.sheets.first.at(0, 1)?.raw, '12', reason: 'Der Kommentar gehört nicht zum Zellinhalt');
}


void _dump(String name, List<int> bytes) {
  final b = base64Encode(bytes);
  for (var i = 0; i < b.length; i += 4000) {
    // ignore: avoid_print
    print('DUMP $name ${b.substring(i, i + 4000 > b.length ? b.length : i + 4000)}');
  }
}

void main() {
  test('dump', () {
    _dump('xlsx', XlsxExport.build(_sample()));
    _dump('ods', OdsExport.build(_sample()));
  });

  test('Kommentare überstehen Feder-Format, Excel und ODS', () {
    _expect(Workbook.fromJsonString(_sample().toJsonString()));
    _expect(XlsxImport.parse(XlsxExport.build(_sample())).workbook);
    _expect(OdsImport.parse(OdsExport.build(_sample())).workbook);
  });

  test('Excel-Datei enthält die Teile, die Excel zum Anzeigen braucht', () {
    final zip = ZipDecoder().decodeBytes(XlsxExport.build(_sample()));
    String part(String n) => utf8.decode(zip.findFile(n)!.content as List<int>);
    expect(part('xl/comments1.xml'), contains('<comment ref="A2"'));
    expect(part('xl/drawings/vmlDrawing1.vml'), contains('<x:Row>1</x:Row>'));
    expect(part('xl/worksheets/sheet1.xml'), contains('<legacyDrawing r:id="rIdVml"/>'));
    expect(part('[Content_Types].xml'), contains('/xl/comments1.xml'));
  });

  test('Kommentare wandern beim Einfügen von Zeilen mit und lassen sich entfernen', () {
    final wb = _sample();
    wb.insertRows(0, 0, 2);
    expect(wb.noteAt(0, 0, 3)?.author, 'Redaktion');
    expect(wb.noteAt(0, 0, 1), isNull);
    wb.setNote(0, 0, 3, '  ');
    expect(wb.noteAt(0, 0, 3), isNull);
  });
}
