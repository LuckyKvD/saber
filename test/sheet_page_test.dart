import 'dart:convert';

import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:saber/data/odf/ods_io.dart';
import 'package:saber/data/sheet/sheet_model.dart';
import 'package:saber/data/sheet/sheet_page.dart';
import 'package:saber/data/sheet/xlsx_io.dart';

Workbook _sample() {
  final wb = Workbook();
  for (var r = 0; r < 6; r++) {
    wb.setRaw(0, 0, r, 'Zeile $r');
  }
  wb.sheets.first.page = SheetPage(
    paper: 'A3',
    landscape: true,
    left: 36,
    right: 36,
    top: 72,
    bottom: 72,
    headerDist: 18,
    footerDist: 18,
    fit: true,
    fitW: 1,
    fitH: 0,
    header: 'Liste|{Blatt}|{Datum}',
    footer: 'Seite {Seite} von {Seiten}',
    gridlines: true,
    centerH: true,
    area: const MergeRange(0, 0, 2, 5),
    repeatRows: (0, 1),
  );
  return wb;
}

void _expect(Workbook wb) {
  final p = wb.sheets.first.page!;
  expect(p.paper, 'A3');
  expect(p.landscape, isTrue);
  expect(p.left, closeTo(36, 0.5));
  expect(p.top, closeTo(72, 0.5));
  expect(p.headerDist, closeTo(18, 0.5));
  expect((p.fit, p.fitW, p.fitH), (true, 1, 0));
  expect(p.header, 'Liste|{Blatt}|{Datum}');
  expect(p.footer, 'Seite {Seite} von {Seiten}');
  expect((p.gridlines, p.centerH, p.centerV), (true, true, false));
  expect((p.area!.c1, p.area!.r1, p.area!.c2, p.area!.r2), (0, 0, 2, 5));
  expect(p.repeatRows, (0, 1));
}

void main() {
  test('Seitenlayout übersteht Feder-Format, Excel und ODS', () {
    _expect(Workbook.fromJsonString(_sample().toJsonString()));
    _expect(XlsxImport.parse(XlsxExport.build(_sample())).workbook);
    _expect(OdsImport.parse(OdsExport.build(_sample())).workbook);
  });

  test('Excel-Datei: Teile in der richtigen Reihenfolge', () {
    final zip = ZipDecoder().decodeBytes(XlsxExport.build(_sample()));
    final sheet = utf8.decode(zip.findFile('xl/worksheets/sheet1.xml')!.content as List<int>);
    final order = ['<sheetPr>', '<sheetData', '<printOptions', '<pageMargins', '<pageSetup ', '<headerFooter>'].map(sheet.indexOf).toList();
    expect(order.every((i) => i >= 0), isTrue);
    expect([...order]..sort(), order);
  });

  test('Excel-Kopfzeilen mit Schriftangaben', () {
    expect(SheetPage.fromExcelText('&L&"Arial,Fett"&12Titel&C&A&R&P/&N'), 'Titel|{Blatt}|{Seite}/{Seiten}');
    expect(SheetPage.fromExcelText('&CA&&B'), 'A&B');
  });

  test('Ohne Layout bleibt ein Blatt ohne Layout; Einfügen verschiebt Druckbereich', () {
    final plain = Workbook()..setRaw(0, 0, 0, 'x');
    expect(XlsxImport.parse(XlsxExport.build(plain)).workbook.sheets.first.page, isNull);
    expect(OdsImport.parse(OdsExport.build(plain)).workbook.sheets.first.page, isNull);
    final wb = _sample()..insertRows(0, 0, 2);
    expect(wb.sheets.first.page!.area!.r1, 2);
    expect(wb.sheets.first.page!.repeatRows, (2, 3));
  });
}
