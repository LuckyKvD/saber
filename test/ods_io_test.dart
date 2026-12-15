import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:saber/data/odf/odf_common.dart';
import 'package:saber/data/odf/ods_io.dart';
import 'package:saber/data/sheet/sheet_format.dart';
import 'package:saber/data/sheet/sheet_model.dart';

Workbook _roundtrip(Workbook wb) => OdsImport.parse(OdsExport.build(wb)).workbook;

void main() {
  group('Formelumwandlung', () {
    test('nach ODF', () {
      expect(toOdfFormula('SUM(A1:B2,C3)'), 'of:=SUM([.A1:.B2];[.C3])');
      expect(toOdfFormula('LOG10(A1)'), 'of:=LOG10([.A1])');
      expect(toOdfFormula(r'IF(A1>0,"a,b",$B$2)'), r'of:=IF([.A1]>0;"a,b";[.$B$2])');
      expect(toOdfFormula("'Mein Blatt'!A1+Tab2!B2:C3"), r"of:=[$'Mein Blatt'.A1]+[$Tab2.B2:.C3]");
    });

    test('aus ODF', () {
      expect(fromOdfFormula('of:=SUM([.A1:.B2];[.C3])'), 'SUM(A1:B2,C3)');
      expect(fromOdfFormula(r"of:=[$'Mein Blatt'.A1]*2"), "'Mein Blatt'!A1*2");
      expect(fromOdfFormula(r'of:=[$Tab2.B2:.C3]'), 'Tab2!B2:C3');
      expect(fromOdfFormula('of:=IF([.A1]>0;"a;b";1)'), 'IF(A1>0,"a;b",1)');
      expect(fromOdfFormula('oooc:=SUM([.A1])'), isNull);
      expect(fromOdfFormula('of:[.A1]'), isNull);
    });
  });

  test('Werte, Formeln, Formate, Verbund und Spaltenbreite überstehen den Rundlauf', () {
    final wb = Workbook();
    final s1 = wb.sheets.first;
    s1.cells[Sheet.key(0, 0)] = SheetCell('2');
    s1.cells[Sheet.key(1, 0)] = SheetCell('3,5');
    s1.cells[Sheet.key(2, 0)] = SheetCell('=A1+B1');
    s1.cells[Sheet.key(0, 1)] = SheetCell('Hallo Welt');
    s1.cells[Sheet.key(1, 1)] = SheetCell('0,25', const CellStyle(fmt: NumFmt(FmtKind.percent, decimals: 0), bold: true, fill: 0xFFFFFF00));
    s1.cells[Sheet.key(2, 1)] = SheetCell('=SUMME(A1:B1)');
    s1.cells[Sheet.key(0, 2)] = SheetCell('WAHR');
    s1.cells[Sheet.key(1, 2)] = SheetCell('1234,5', const CellStyle(fmt: NumFmt(FmtKind.currency, decimals: 2)));
    s1.cells[Sheet.key(2, 2)] = SheetCell('=Tabelle2!A1*2');
    s1.merges.add(const MergeRange(0, 4, 2, 4));
    s1.cells[Sheet.key(0, 4)] = SheetCell('Titel', const CellStyle(align: 2));
    s1.colWidths[1] = 180;
    s1.rowHeights[1] = 40;
    final s2 = Sheet('Tabelle2');
    s2.cells[Sheet.key(0, 0)] = SheetCell('21');
    wb.sheets.add(s2);

    final back = _roundtrip(wb);
    expect(back.sheets.map((s) => s.name), ['Tabelle1', 'Tabelle2']);
    final b1 = back.sheets.first;
    expect(b1.at(0, 0)!.raw, '2');
    expect(b1.at(1, 0)!.raw, '3,5');
    expect(b1.at(2, 0)!.raw, '=A1+B1');
    expect(b1.at(0, 1)!.raw, 'Hallo Welt');
    expect(b1.at(2, 1)!.raw, '=SUMME(A1:B1)');
    expect(b1.at(0, 2)!.raw, 'WAHR');
    expect(b1.at(2, 2)!.raw, '=Tabelle2!A1*2');
    expect(back.valueAt(0, 2, 0), 5.5);
    expect(back.valueAt(0, 2, 1), 5.5);
    expect(back.valueAt(0, 2, 2), 42.0);

    final pct = b1.at(1, 1)!;
    expect(pct.raw, '0,25');
    expect(pct.style.fmt!.kind, FmtKind.percent);
    expect(pct.style.fmt!.decimals, 0);
    expect(pct.style.bold, isTrue);
    expect(pct.style.fill, 0xFFFFFF00);
    expect(b1.at(1, 2)!.style.fmt!.kind, FmtKind.currency);
    expect(back.displayAt(0, 1, 1), '25%');

    expect(b1.merges, [const MergeRange(0, 4, 2, 4)]);
    expect(b1.at(0, 4)!.raw, 'Titel');
    expect(b1.at(0, 4)!.style.align, 2);
    expect(b1.colWidths[1]!, closeTo(180, 1));
    expect(b1.rowHeights[1]!, closeTo(40, 1));
  });

  test('Datum, Text mit Zeilenumbruch, Text der wie eine Zahl aussieht', () {
    final wb = Workbook();
    final s = wb.sheets.first;
    s.cells[Sheet.key(0, 0)] = SheetCell(rawNumber(dateToSerial(DateTime(2026, 12, 15))), const CellStyle(fmt: NumFmt(FmtKind.date)));
    s.cells[Sheet.key(1, 0)] = SheetCell('zwei\nZeilen');
    s.cells[Sheet.key(2, 0)] = SheetCell("'007");
    final back = _roundtrip(wb).sheets.first;
    expect(back.at(0, 0)!.raw, rawNumber(dateToSerial(DateTime(2026, 12, 15))));
    expect(back.at(0, 0)!.style.fmt!.kind, FmtKind.date);
    expect(back.at(1, 0)!.raw, 'zwei\nZeilen');
    expect(back.at(2, 0)!.raw, "'007");
  });

  test('Leere Tabelle und Lücken', () {
    final empty = _roundtrip(Workbook());
    expect(empty.sheets, hasLength(1));
    final wb = Workbook();
    wb.sheets.first.cells[Sheet.key(5, 20)] = SheetCell('weit weg');
    final back = _roundtrip(wb).sheets.first;
    expect(back.at(5, 20)!.raw, 'weit weg');
    expect(back.cells.length, 1);
  });

  test('Fremde ODS: Werttypen, Wiederholungen, Formeln, Verbund', () {
    const content = '''<?xml version="1.0" encoding="UTF-8"?>
<office:document-content $odfNs xmlns:calcext="urn:org:documentfoundation:names:experimental:calc:xmlns:calcext:1.0" office:version="1.2">
<office:automatic-styles>
<style:style style:name="co1" style:family="table-column"><style:table-column-properties style:column-width="2.54cm"/></style:style>
<number:percentage-style style:name="N11"><number:number number:decimal-places="1"/><number:text>%</number:text></number:percentage-style>
<style:style style:name="ce1" style:family="table-cell" style:parent-style-name="Default" style:data-style-name="N11"><style:text-properties fo:font-weight="bold"/></style:style>
</office:automatic-styles>
<office:body><office:spreadsheet>
<table:table table:name="Daten">
<table:table-column table:style-name="co1" table:number-columns-repeated="2"/>
<table:table-row>
<table:table-cell office:value-type="float" office:value="10"><text:p>10</text:p></table:table-cell>
<table:table-cell office:value-type="float" office:value="32.5"><text:p>32,5</text:p></table:table-cell>
<table:table-cell table:formula="of:=SUM([.A1:.B1])" office:value-type="float" office:value="42.5"><text:p>42,5</text:p></table:table-cell>
</table:table-row>
<table:table-row table:number-rows-repeated="1000"><table:table-cell table:number-columns-repeated="1024"/></table:table-row>
<table:table-row>
<table:table-cell office:value-type="percentage" office:value="0.125" table:style-name="ce1"><text:p>12,5%</text:p></table:table-cell>
<table:table-cell office:value-type="date" office:date-value="2026-12-15"><text:p>15.12.2026</text:p></table:table-cell>
<table:table-cell office:value-type="boolean" office:boolean-value="true"><text:p>TRUE</text:p></table:table-cell>
</table:table-row>
<table:table-row>
<table:table-cell office:value-type="string" table:number-columns-spanned="2" table:number-rows-spanned="1"><text:p>Ein</text:p><text:p>Text</text:p></table:table-cell>
<table:covered-table-cell/>
<table:table-cell table:formula="of:=[.A1]*[.XYZ99]" office:value-type="float" office:value="7"/>
</table:table-row>
</table:table>
</office:spreadsheet></office:body></office:document-content>''';
    final res = OdsImport.parse(OdfPackage.build(odsMime, {'content.xml': utf8.encode(content)}));
    final sh = res.workbook.sheets.single;
    expect(sh.name, 'Daten');
    expect(sh.at(0, 0)!.raw, '10');
    expect(sh.at(1, 0)!.raw, '32,5');
    expect(sh.at(2, 0)!.raw, '=SUMME(A1:B1)');
    expect(sh.colWidths[0]!, closeTo(144, 1)); // 2,54 cm = 96 Pixel = 144 Feder-Punkte
    final pct = sh.at(0, 1001)!;
    expect(pct.raw, '0,125');
    expect(pct.style.fmt!.kind, FmtKind.percent);
    expect(pct.style.fmt!.decimals, 1);
    expect(pct.style.bold, isTrue);
    expect(sh.at(1, 1001)!.raw, rawNumber(dateToSerial(DateTime(2026, 12, 15))));
    expect(sh.at(2, 1001)!.raw, 'WAHR');
    expect(sh.at(0, 1002)!.raw, 'Ein\nText');
    expect(sh.merges, [const MergeRange(0, 1002, 1, 1002)]);
    // Bezug außerhalb der Spalten ist als Formel lesbar oder fällt auf den Wert zurück – nie ein Absturz
    expect(sh.at(2, 1002)!.raw, isNotEmpty);
    expect(sh.cells.length, lessThan(20));
  });

  test('Ungültige und falsche Dateien', () {
    expect(() => OdsImport.parse(Uint8List.fromList([1, 2, 3])), throwsA(isA<OdfException>()));
    final odt = OdfPackage.build('application/vnd.oasis.opendocument.text', {'content.xml': utf8.encode('<a/>')});
    expect(() => OdsImport.parse(odt), throwsA(isA<OdfException>()));
  });
}
