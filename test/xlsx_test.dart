import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:saber/data/odf/ods_io.dart';
import 'package:saber/data/sheet/sheet_chart.dart';
import 'package:saber/data/sheet/sheet_cond.dart';
import 'package:saber/data/sheet/sheet_format.dart';
import 'package:saber/data/sheet/sheet_image.dart';
import 'package:saber/data/sheet/sheet_formula.dart';
import 'package:saber/data/sheet/sheet_model.dart';
import 'package:saber/data/sheet/xlsx_io.dart';

Uint8List zip(Map<String, String> files) {
  final a = Archive();
  files.forEach((name, content) {
    final b = utf8.encode(content);
    a.addFile(ArchiveFile(name, b.length, b));
  });
  return Uint8List.fromList(ZipEncoder().encode(a));
}

String d(Workbook w, int si, String ref) {
  final r = parseCellRef(ref)!;
  return w.displayAt(si, r.col, r.row);
}

void main() {
  chartTests();
  test('Export und Import ergeben dieselbe Tabelle', () {
    final w = Workbook();
    w.clock = () => DateTime(2026, 11, 29);
    w.setInput(0, 0, 0, 'Posten & "Preis" <netto>');
    w.setInput(0, 1, 0, '1234,5');
    w.setInput(0, 1, 1, '12 €');
    w.setInput(0, 1, 2, '=SUMME(B1:B2)');
    w.setInput(0, 2, 0, '15%');
    w.setInput(0, 3, 0, '29.11.2026');
    w.setInput(0, 4, 0, 'WAHR');
    w.setInput(0, 0, 1, '=WENN(B1>100;"groß";"klein")');
    w.setInput(0, 0, 2, '=1/0');
    w.setInput(0, 0, 3, "'123");
    final s2 = w.addSheet('Zwei Blatt');
    w.setInput(s2, 0, 0, "=Tabelle1!B1*2");
    w.setInput(0, 5, 0, "='Zwei Blatt'!A1+1");
    w.setStyle(0, 1, 0, const CellStyle(align: 3, fill: 0xFFFFEE00, color: 0xFF0000FF, bold: true, italic: true));
    w.restyle(0, 1, 0, 1, 0, (s) => s.withFmt(const NumFmt(FmtKind.currency, currency: 'GBP')));
    w.setColWidth(0, 0, 180);
    w.setRowHeight(0, 1, 44);

    final bytes = XlsxExport.build(w);
    final r = XlsxImport.parse(bytes);
    final x = r.workbook;
    x.clock = w.clock;
    expect(r.notes, isEmpty);
    expect(x.sheets.map((s) => s.name), ['Tabelle1', 'Zwei Blatt']);
    for (final ref in ['A1', 'B1', 'B2', 'B3', 'C1', 'D1', 'E1', 'A2', 'A3', 'A4', 'F1']) {
      expect(d(x, 0, ref), d(w, 0, ref), reason: ref);
    }
    expect(d(x, 1, 'A1'), d(w, 1, 'A1'));
    expect(x.rawAt(0, 1, 2), '=SUMME(B1:B2)');
    expect(x.rawAt(0, 5, 0), "='Zwei Blatt'!A1+1");
    expect(x.styleAt(0, 1, 0), w.styleAt(0, 1, 0));
    expect(x.sheets[0].colWidths[0], closeTo(180, 1.5));
    expect(x.sheets[0].rowHeights[1], closeTo(44, 1.5));
    expect(d(x, 0, 'A4'), '123');
    expect(x.valueAt(0, 0, 3), '123');
  });

  test('Excel-Datei lesen: Strings, Stile, geteilte Formeln, Datum, Spaltenbreite', () {
    const ns = 'http://schemas.openxmlformats.org/spreadsheetml/2006/main';
    const rel = 'http://schemas.openxmlformats.org/officeDocument/2006/relationships';
    final bytes = zip({
      '[Content_Types].xml': '<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types"/>',
      'xl/workbook.xml':
          '<workbook xmlns="$ns" xmlns:r="$rel"><sheets><sheet name="Daten" sheetId="1" r:id="rId1"/></sheets></workbook>',
      'xl/_rels/workbook.xml.rels':
          '<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">'
              '<Relationship Id="rId1" Type="$rel/worksheet" Target="worksheets/sheet1.xml"/></Relationships>',
      'xl/sharedStrings.xml':
          '<sst xmlns="$ns"><si><t>Name</t></si><si><t>Äpfel</t></si><si><r><t>Teil </t></r><r><t>zwei</t></r></si></sst>',
      'xl/styles.xml':
          '<styleSheet xmlns="$ns">'
              '<numFmts count="1"><numFmt numFmtId="164" formatCode="#,##0.00\\ &quot;€&quot;"/></numFmts>'
              '<fonts count="2"><font><sz val="11"/></font><font><b/><sz val="11"/></font></fonts>'
              '<fills count="3"><fill><patternFill patternType="none"/></fill><fill><patternFill patternType="gray125"/></fill>'
              '<fill><patternFill patternType="solid"><fgColor rgb="FFFF0000"/></patternFill></fill></fills>'
              '<cellXfs count="3"><xf numFmtId="0" fontId="0" fillId="0"/>'
              '<xf numFmtId="164" fontId="1" fillId="2"><alignment horizontal="center"/></xf>'
              '<xf numFmtId="14" fontId="0" fillId="0"/></cellXfs></styleSheet>',
      'xl/worksheets/sheet1.xml':
          '<worksheet xmlns="$ns"><cols><col min="1" max="1" width="20" customWidth="1"/></cols><sheetData>'
              '<row r="1"><c r="A1" t="s"><v>0</v></c><c r="C1" s="2"><v>46000</v></c>'
              '<c r="D1"><f>CUBEVALUE(1,A1:A2,B1:B2)</f><v>7</v></c>'
              '<c r="E1" t="str"><f>"x"&amp;A2</f><v>xÄpfel</v></c></row>'
              '<row r="2" ht="30" customHeight="1"><c r="A2" t="s"><v>1</v></c><c r="B2" s="1"><v>1234.5</v></c></row>'
              '<row r="3"><c r="A3" t="s"><v>2</v></c><c r="B3"><f t="shared" ref="B3:B4" si="0">B2*2</f><v>2469</v></c></row>'
              '<row r="4"><c r="B4"><f t="shared" si="0"/><v>4938</v></c></row>'
              '<row r="5"><c r="B5"><f>SUM(B2:B4)</f><v>8641.5</v></c><c r="C5" t="b"><v>1</v></c><c r="D5" t="e"><v>#DIV/0!</v></c></row>'
              '</sheetData><mergeCells count="1"><mergeCell ref="A9:B9"/></mergeCells></worksheet>',
    });
    final r = XlsxImport.parse(bytes);
    final w = r.workbook;
    w.clock = () => DateTime(2026, 11, 29);
    expect(w.sheets.single.name, 'Daten');
    expect(d(w, 0, 'A1'), 'Name');
    expect(d(w, 0, 'A2'), 'Äpfel');
    expect(d(w, 0, 'A3'), 'Teil zwei');
    expect(d(w, 0, 'B2'), '1.234,50 €');
    final st = w.styleAt(0, 1, 1);
    expect(st.bold, isTrue);
    expect(st.align, 2);
    expect(st.fill, 0xFFFF0000);
    expect(st.fmt, const NumFmt(FmtKind.currency, currency: 'EUR'));
    expect(w.rawAt(0, 1, 2), '=B2*2');
    expect(w.rawAt(0, 1, 3), '=B3*2');
    expect(w.valueAt(0, 1, 3), 4938);
    expect(w.rawAt(0, 1, 4), '=SUMME(B2:B4)');
    expect(w.valueAt(0, 1, 4), 8641.5);
    expect(d(w, 0, 'C1'), '09.12.2025');
    expect(w.rawAt(0, 3, 0), '7');
    expect(w.rawAt(0, 4, 0), '="x"&A2');
    expect(w.valueAt(0, 4, 0), 'xÄpfel');
    expect(d(w, 0, 'C5'), 'WAHR');
    expect(d(w, 0, 'D5'), '#DIV/0!');
    expect(w.sheets[0].colWidths[0], 218);
    expect(w.sheets[0].rowHeights[1], 60);
    expect(r.notes.any((n) => n.contains('Funktionen')), isTrue);
    expect(w.sheets[0].merges.single, const MergeRange(0, 8, 1, 8));
  });

  test('Excel-Datei lesen: Spalten- und Zeilenfarben, Farbverlauf, bgColor', () {
    const ns = 'http://schemas.openxmlformats.org/spreadsheetml/2006/main';
    const rel = 'http://schemas.openxmlformats.org/officeDocument/2006/relationships';
    final bytes = zip({
      '[Content_Types].xml': '<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types"/>',
      'xl/workbook.xml':
          '<workbook xmlns="$ns" xmlns:r="$rel"><sheets><sheet name="Daten" sheetId="1" r:id="rId1"/></sheets></workbook>',
      'xl/_rels/workbook.xml.rels':
          '<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">'
              '<Relationship Id="rId1" Type="$rel/worksheet" Target="worksheets/sheet1.xml"/></Relationships>',
      'xl/styles.xml':
          '<styleSheet xmlns="$ns">'
              '<fonts count="1"><font><sz val="11"/></font></fonts>'
              '<fills count="5"><fill><patternFill patternType="none"/></fill><fill><patternFill patternType="gray125"/></fill>'
              '<fill><patternFill patternType="solid"><fgColor rgb="FF00FF00"/></patternFill></fill>'
              '<fill><patternFill patternType="solid"><bgColor rgb="FF0000FF"/></patternFill></fill>'
              '<fill><gradientFill><stop position="0"><color rgb="FFFFFF00"/></stop><stop position="1"><color rgb="FF000000"/></stop></gradientFill></fill></fills>'
              '<cellXfs count="4"><xf numFmtId="0" fontId="0" fillId="0"/>'
              '<xf numFmtId="0" fontId="0" fillId="2"/><xf numFmtId="0" fontId="0" fillId="3"/><xf numFmtId="0" fontId="0" fillId="4"/></cellXfs></styleSheet>',
      'xl/worksheets/sheet1.xml':
          '<worksheet xmlns="$ns"><cols><col min="2" max="2" width="10" style="1" customWidth="1"/></cols><sheetData>'
              '<row r="1"><c r="A1"><v>1</v></c><c r="D1" s="2"/><c r="E1" s="3"/></row>'
              '<row r="3" s="2" customFormat="1"><c r="A3"><v>3</v></c></row>'
              '</sheetData></worksheet>',
    });
    final w = XlsxImport.parse(bytes).workbook;
    expect(w.styleAt(0, 3, 0).fill, 0xFF0000FF); // bgColor als Ersatz
    expect(w.styleAt(0, 4, 0).fill, 0xFFFFFF00); // Farbverlauf: erste Farbe
    expect(w.styleAt(0, 1, 0).fill, 0xFF00FF00); // Spaltenformat B
    expect(w.styleAt(0, 1, 1).fill, 0xFF00FF00);
    expect(w.styleAt(0, 1, 2).fill, 0xFF0000FF); // Zeilenformat gewinnt in B3
    expect(w.styleAt(0, 2, 2).fill, 0xFF0000FF); // Zeilenformat C3
    expect(w.styleAt(0, 0, 0).fill, isNull);
  });

  test('Manuelle Seitenumbrüche bleiben im Round-Trip erhalten und werden aus Excel gelesen', () {
    final w = Workbook();
    w.setInput(0, 0, 0, 'x');
    w.sheets[0].rowBreaks.addAll({10, 25});
    w.sheets[0].colBreaks.add(3);
    final x = XlsxImport.parse(XlsxExport.build(w)).workbook;
    expect(x.sheets[0].rowBreaks, {10, 25});
    expect(x.sheets[0].colBreaks, {3});
  });

  test('Zeilenumbruch und US-Dollar bleiben im Round-Trip erhalten', () {
    final w = Workbook();
    w.setInput(0, 0, 0, 'Zeile 1\nZeile 2');
    w.setInput(0, 1, 0, '12 \$');
    final x = XlsxImport.parse(XlsxExport.build(w)).workbook;
    expect(x.styleAt(0, 0, 0).wrap, isTrue);
    expect(x.valueAt(0, 0, 0), 'Zeile 1\nZeile 2');
    expect(x.styleAt(0, 1, 0).fmt?.currency, 'USD');
    expect(x.displayAt(0, 1, 0), '12,00 \$');
  });

  test('Unterstrichen, Durchgestrichen, Größe und Schriftart im Round-Trip', () {
    final w = Workbook();
    w.setInput(0, 0, 0, 'Text');
    w.setStyle(
      0,
      0,
      0,
      const CellStyle(underline: 2, strike: true, size: 14, font: 'LiberationSerif', bold: true),
    );
    w.setInput(0, 1, 0, 'Eins');
    w.setStyle(0, 1, 0, const CellStyle(underline: 1));
    final x = XlsxImport.parse(XlsxExport.build(w)).workbook;
    expect(x.styleAt(0, 0, 0), w.styleAt(0, 0, 0));
    expect(x.styleAt(0, 1, 0).underline, 1);
  });

  test('Fehlerhafte Dateien', () {
    expect(() => XlsxImport.parse(Uint8List.fromList([1, 2, 3])), throwsA(isA<XlsxException>()));
    expect(() => XlsxImport.parse(zip({'a.txt': 'x'})), throwsA(isA<XlsxException>()));
  });

  test('Rahmen und verbundene Zellen: Round-Trip', () {
    final w = Workbook();
    w.setInput(0, 0, 0, 'Titel');
    w.setStyle(0, 0, 0, const CellStyle(border: 0x55, fill: 0xFFCCDDEE, bold: true));
    w.setStyle(0, 3, 2, const CellStyle(border: 0xFF, borderColor: 0xFFFF0000));
    expect(w.merge(0, 0, 0, 2, 1), true);
    final r = XlsxImport.parse(XlsxExport.build(w));
    final x = r.workbook;
    expect(r.notes, isEmpty);
    expect(x.sheets[0].merges, [const MergeRange(0, 0, 2, 1)]);
    expect(x.rawAt(0, 0, 0), 'Titel');
    final st = x.styleAt(0, 0, 0);
    expect(st.border, 0x55);
    expect(st.fill, 0xFFCCDDEE);
    expect(x.styleAt(0, 3, 2).border, 0xFF);
    expect(x.styleAt(0, 3, 2).borderColor, 0xFFFF0000);
  });

  test('Verbinden: Inhalt, Einfügen, Löschen, Speichern', () {
    final w = Workbook();
    w.setInput(0, 0, 0, 'a');
    w.setInput(0, 1, 0, 'b');
    w.setInput(0, 1, 1, 'c');
    expect(w.merge(0, 0, 0, 1, 1), true);
    expect(w.rawAt(0, 1, 0), '');
    expect(w.rawAt(0, 1, 1), '');
    expect(w.merge(0, 2, 2, 2, 2), false);
    w.insertRows(0, 1, 2); // mitten in die Verbindung: sie wächst
    expect(w.sheets[0].merges.single, const MergeRange(0, 0, 1, 3));
    w.insertRows(0, 0, 1); // davor: sie wandert
    expect(w.sheets[0].merges.single, const MergeRange(0, 1, 1, 4));
    w.deleteCols(0, 1, 1); // Spalte B weg: nur noch eine Spalte breit, Zeilen bleiben
    expect(w.sheets[0].merges.single, const MergeRange(0, 1, 0, 4));
    w.deleteRows(0, 1, 4); // alles gelöscht
    expect(w.sheets[0].merges, isEmpty);
    w.merge(0, 0, 5, 3, 5);
    final back = Workbook.fromJsonString(w.toJsonString());
    expect(back.sheets[0].merges.single, const MergeRange(0, 5, 3, 5));
    expect(w.unmerge(0, 1, 5, 1, 5), true);
    expect(w.sheets[0].merges, isEmpty);
  });

  test('Excel-Datei lesen: bedingte Formatierung (Zeilenfarben per Formel, Skala)', () {
    const ns = 'http://schemas.openxmlformats.org/spreadsheetml/2006/main';
    const rel = 'http://schemas.openxmlformats.org/officeDocument/2006/relationships';
    final bytes = zip({
      '[Content_Types].xml': '<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types"/>',
      'xl/workbook.xml': '<workbook xmlns="$ns" xmlns:r="$rel"><sheets><sheet name="T" sheetId="1" r:id="rId1"/></sheets></workbook>',
      'xl/_rels/workbook.xml.rels':
          '<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">'
              '<Relationship Id="rId1" Type="$rel/worksheet" Target="worksheets/sheet1.xml"/></Relationships>',
      'xl/styles.xml':
          '<styleSheet xmlns="$ns"><fonts count="1"><font><sz val="11"/></font></fonts>'
              '<fills count="2"><fill><patternFill patternType="none"/></fill><fill><patternFill patternType="gray125"/></fill></fills>'
              '<cellXfs count="1"><xf numFmtId="0" fontId="0" fillId="0"/></cellXfs>'
              '<dxfs count="2">'
              '<dxf><font><b/><color rgb="FF9C0006"/></font><fill><patternFill><bgColor rgb="FFFFC7CE"/></patternFill></fill></dxf>'
              '<dxf><fill><patternFill patternType="solid"><fgColor rgb="FFC6EFCE"/><bgColor rgb="FFC6EFCE"/></patternFill></fill></dxf>'
              '</dxfs></styleSheet>',
      'xl/worksheets/sheet1.xml':
          '<worksheet xmlns="$ns"><sheetData>'
              '<row r="1"><c r="A1"><v>1</v></c><c r="B1" t="inlineStr"><is><t>offen</t></is></c></row>'
              '<row r="2"><c r="A2"><v>2</v></c><c r="B2" t="inlineStr"><is><t>fertig</t></is></c></row>'
              '<row r="3"><c r="A3"><v>9</v></c><c r="B3" t="inlineStr"><is><t>offen</t></is></c></row>'
              '</sheetData>'
              '<conditionalFormatting sqref="A1:B3"><cfRule type="expression" dxfId="0" priority="1"><formula>\$B1="offen"</formula></cfRule>'
              '<cfRule type="expression" dxfId="1" priority="2"><formula>\$B1="fertig"</formula></cfRule></conditionalFormatting>'
              '<conditionalFormatting sqref="C1:C3"><cfRule type="colorScale" priority="3"><colorScale>'
              '<cfvo type="min"/><cfvo type="max"/><color rgb="FFFFFFFF"/><color rgb="FF63BE7B"/></colorScale></cfRule></conditionalFormatting>'
              '<conditionalFormatting sqref="D1:D3"><cfRule type="dataBar" priority="4"><dataBar><cfvo type="min"/><cfvo type="max"/><color rgb="FF638EC6"/></dataBar></cfRule></conditionalFormatting>'
              '</worksheet>',
    });
    final r = XlsxImport.parse(bytes);
    final w = r.workbook;
    expect(w.sheets[0].condRules.length, 3);
    expect(w.condAt(0, 0, 0)?.fill, 0xFFFFC7CE);
    expect(w.condAt(0, 0, 0)?.bold, true);
    expect(w.condAt(0, 1, 0)?.color, 0xFF9C0006);
    expect(w.condAt(0, 0, 1)?.fill, 0xFFC6EFCE);
    expect(w.condAt(0, 1, 2)?.fill, 0xFFFFC7CE);
    expect(r.notes.any((n) => n.contains('Datenbalken')), isTrue);

    // Rückweg: Export und erneuter Import behalten die Regeln.
    final again = XlsxImport.parse(XlsxExport.build(w)).workbook;
    expect(again.sheets[0].condRules.length, 3);
    expect(again.condAt(0, 0, 0)?.fill, 0xFFFFC7CE);
    expect(again.condAt(0, 0, 1)?.fill, 0xFFC6EFCE);
    expect(again.sheets[0].condRules.last.type, 'scale');
  });

  test('Excel-Datei lesen: Inline-Text, der wie Zahl/Formel aussieht, bleibt Text', () {
    const ns = 'http://schemas.openxmlformats.org/spreadsheetml/2006/main';
    const rel = 'http://schemas.openxmlformats.org/officeDocument/2006/relationships';
    final bytes = zip({
      '[Content_Types].xml': '<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types"/>',
      'xl/workbook.xml': '<workbook xmlns="$ns" xmlns:r="$rel"><sheets><sheet name="T" sheetId="1" r:id="rId1"/></sheets></workbook>',
      'xl/_rels/workbook.xml.rels':
          '<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">'
              '<Relationship Id="rId1" Type="$rel/worksheet" Target="worksheets/sheet1.xml"/></Relationships>',
      'xl/worksheets/sheet1.xml':
          '<worksheet xmlns="$ns"><sheetData>'
              '<row r="1"><c r="A1" t="inlineStr"><is><t>1234,50</t></is></c><c r="B1" t="inlineStr"><is><t>26%</t></is></c>'
              '<c r="C1" t="inlineStr"><is><t>=1+1</t></is></c></row>'
              '</sheetData></worksheet>',
    });
    final w = XlsxImport.parse(bytes).workbook;
    expect(w.valueAt(0, 0, 0), '1234,50');
    expect(w.valueAt(0, 1, 0), '26%');
    expect(w.valueAt(0, 2, 0), '=1+1');
  });

  test('Bedingte Formatierung: alle Regeltypen überstehen den xlsx-Round-Trip', () {
    final w = Workbook();
    w.setInput(0, 0, 0, '1');
    const f = CondFmt(fill: 0xFFFFFF00, bold: true);
    CondRule mk(String t, {String op = '', List<String> a = const []}) =>
        CondRule(c1: 0, r1: 0, c2: 2, r2: 4, type: t, op: op, args: a, fmt: f, rank: 3, percent: t == 'top');
    for (final rule in [
      mk('cell', op: 'between', a: ['1', '5']),
      mk('text', op: 'ends', a: ['ab"c']),
      mk('expr', a: [r'$A1>2']),
      mk('top', op: 'bottom'),
      mk('avg', op: 'belowEq'),
      mk('dup', op: 'unique'),
      mk('blank', op: 'notblank'),
    ]) {
      w.addCond(0, rule);
    }
    final back = XlsxImport.parse(XlsxExport.build(w));
    expect(back.notes, isEmpty);
    final rs = back.workbook.sheets[0].condRules;
    expect([for (final r in rs) '${r.type}/${r.op}'], [
      'cell/between',
      'text/ends',
      'expr/',
      'top/bottom',
      'avg/belowEq',
      'dup/unique',
      'blank/notblank',
    ]);
    expect(rs[0].args, ['1', '5']);
    expect(rs[1].args, ['ab"c']);
    expect(rs[2].args, [r'$A1>2']);
    expect(rs[3].rank, 3);
    expect(rs[3].percent, true);
    expect(rs[0].fmt, f);
  });
}

String _chartXml(String kind, String body, {String? extra}) =>
    '<c:chartSpace xmlns:c="http://schemas.openxmlformats.org/drawingml/2006/chart" '
    'xmlns:a="http://schemas.openxmlformats.org/drawingml/2006/main"><c:chart>'
    '<c:title><c:tx><c:rich><a:p><a:r><a:t>Mein Titel</a:t></a:r></a:p></c:rich></c:tx></c:title>'
    '<c:plotArea><c:$kind>${extra ?? ''}$body</c:$kind></c:plotArea>'
    '${kind == 'pieChart' ? '<c:legend><c:legendPos val="r"/></c:legend>' : ''}</c:chart></c:chartSpace>';

String _ser(String idx, String? tx, String cat, String val) =>
    '<c:ser><c:idx val="$idx"/>${tx == null ? '' : '<c:tx><c:strRef><c:f>$tx</c:f></c:strRef></c:tx>'}'
    '<c:cat><c:strRef><c:f>$cat</c:f></c:strRef></c:cat><c:val><c:numRef><c:f>$val</c:f></c:numRef></c:val></c:ser>';

Uint8List _chartBook(String chart, {String sheetName = 'Zahlen'}) => zip({
  '[Content_Types].xml': '<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types"/>',
  'xl/workbook.xml':
      '<workbook xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main" '
      'xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships">'
      '<sheets><sheet name="$sheetName" sheetId="1" r:id="rId1"/></sheets></workbook>',
  'xl/_rels/workbook.xml.rels':
      '<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">'
      '<Relationship Id="rId1" Type="x/worksheet" Target="worksheets/sheet1.xml"/></Relationships>',
  'xl/worksheets/sheet1.xml':
      '<worksheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main" '
      'xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships">'
      '<cols><col min="1" max="1" width="20" customWidth="1"/></cols><sheetData>'
      '<row r="1"><c r="A1" t="inlineStr"><is><t>Posten</t></is></c><c r="B1" t="inlineStr"><is><t>Wert</t></is></c></row>'
      '<row r="2"><c r="A2" t="inlineStr"><is><t>a</t></is></c><c r="B2"><v>3</v></c></row>'
      '<row r="3"><c r="A3" t="inlineStr"><is><t>b</t></is></c><c r="B3"><v>5</v></c></row>'
      '</sheetData><drawing r:id="rId1"/></worksheet>',
  'xl/worksheets/_rels/sheet1.xml.rels':
      '<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">'
      '<Relationship Id="rId1" Type="x/drawing" Target="../drawings/drawing1.xml"/></Relationships>',
  'xl/drawings/drawing1.xml':
      '<xdr:wsDr xmlns:xdr="http://schemas.openxmlformats.org/drawingml/2006/spreadsheetDrawing" '
      'xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships" '
      'xmlns:c="http://schemas.openxmlformats.org/drawingml/2006/chart">'
      '<xdr:oneCellAnchor><xdr:from><xdr:col>1</xdr:col><xdr:colOff>0</xdr:colOff><xdr:row>4</xdr:row><xdr:rowOff>0</xdr:rowOff></xdr:from>'
      '<xdr:ext cx="3810000" cy="1905000"/><xdr:graphicFrame><xdr:graphic><a:graphicData xmlns:a="http://schemas.openxmlformats.org/drawingml/2006/main">'
      '<c:chart r:id="rId1"/></a:graphicData></xdr:graphic></xdr:graphicFrame></xdr:oneCellAnchor></xdr:wsDr>',
  'xl/drawings/_rels/drawing1.xml.rels':
      '<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">'
      '<Relationship Id="rId1" Type="x/chart" Target="../charts/chart1.xml"/></Relationships>',
  'xl/charts/chart1.xml': chart,
});

void chartTests() {
  test('Excel-Diagramm (Balken, Rubriken ohne Kopfzeile) wird übernommen', () {
    final r = XlsxImport.parse(
      _chartBook(
        _chartXml(
          'barChart',
          _ser('0', null, 'Zahlen!\$A\$2:\$A\$3', 'Zahlen!\$B\$2:\$B\$3'),
          extra: '<c:barDir val="bar"/>',
        ),
      ),
    );
    final ch = r.workbook.sheets.first.charts;
    expect(ch, hasLength(1));
    expect(ch.first.type, 'bar');
    expect([ch.first.c1, ch.first.r1, ch.first.c2, ch.first.r2], [0, 1, 1, 2]);
    expect(ch.first.header, isFalse);
    expect(ch.first.labels, isTrue);
    expect(ch.first.legend, isFalse);
    expect(ch.first.title, 'Mein Titel');
    // Spalte A ist 20 Zeichen breit: (20*7+5)*1.5 = 217,5 -> 218; Startzeile 5 = 4 * 30.
    expect(ch.first.x, 218);
    expect(ch.first.y, 120);
    expect(ch.first.w, 600);
    expect(ch.first.h, 300);
    expect(r.notes.any((n) => n.contains('Diagramm') && n.contains('übernommen')), isTrue);
  });

  test('Excel-Diagramm mit Kopfzeile, Name mit Leerzeichen, Kreis mit Legende', () {
    final r = XlsxImport.parse(
      _chartBook(
        _chartXml('pieChart', _ser('0', "'Meine Zahlen'!\$B\$1", "'Meine Zahlen'!\$A\$2:\$A\$3", "'Meine Zahlen'!\$B\$2:\$B\$3")),
        sheetName: 'Meine Zahlen',
      ),
    );
    final c = r.workbook.sheets.first.charts.single;
    expect(c.type, 'pie');
    expect([c.c1, c.r1, c.c2, c.r2], [0, 0, 1, 2]);
    expect(c.header, isTrue);
    expect(c.legend, isTrue);
    final data = buildChartData(r.workbook, 0, c);
    expect(data.cats, ['a', 'b']);
    expect(data.series.single, [3.0, 5.0]);
  });

  test('Diagramm mit Daten von einem anderen Blatt wird gemeldet statt übernommen', () {
    final r = XlsxImport.parse(
      _chartBook(
        _chartXml(
          'lineChart',
          _ser('0', null, 'Anderes!\$A\$2:\$A\$3', 'Anderes!\$B\$2:\$B\$3'),
        ),
      ),
    );
    expect(r.workbook.sheets.first.charts, isEmpty);
    expect(r.notes.any((n) => n.contains('konnten nicht übernommen')), isTrue);
  });

  test('Bilder bleiben beim Import und Zurückschreiben erhalten', () {
    final png = Uint8List.fromList([137, 80, 78, 71, 13, 10, 26, 10, 1, 2, 3, 4]);
    final w = Workbook();
    w.setInput(0, 0, 0, 'mit Bild');
    w.sheets[0].images.add(SheetImage(bytes: png, ext: 'png', x: 120, y: 75, w: 300, h: 150));
    final x = XlsxImport.parse(XlsxExport.build(w));
    final image = x.workbook.sheets[0].images.single;
    expect(image.bytes, png);
    expect(image.ext, 'png');
    expect(image.x, closeTo(120, 1));
    expect(image.y, closeTo(75, 1));
    expect(image.w, closeTo(300, 1));
    expect(image.h, closeTo(150, 1));
    expect(x.notes, isEmpty);
    final again = XlsxImport.parse(XlsxExport.build(x.workbook)).workbook;
    expect(again.sheets[0].images.single.bytes, png);
  });

  test('Bild zwischen zwei Zellen (wie von Excel) wird gelesen', () {
    final w = Workbook();
    w.sheets[0].images.add(SheetImage(bytes: Uint8List.fromList([1, 2, 3]), ext: 'jpg'));
    final zip = ZipDecoder().decodeBytes(XlsxExport.build(w));
    const anchor =
        '<xdr:wsDr xmlns:xdr="http://schemas.openxmlformats.org/drawingml/2006/spreadsheetDrawing" '
        'xmlns:a="http://schemas.openxmlformats.org/drawingml/2006/main" '
        'xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships"><xdr:twoCellAnchor>'
        '<xdr:from><xdr:col>1</xdr:col><xdr:colOff>0</xdr:colOff><xdr:row>1</xdr:row><xdr:rowOff>0</xdr:rowOff></xdr:from>'
        '<xdr:to><xdr:col>3</xdr:col><xdr:colOff>0</xdr:colOff><xdr:row>4</xdr:row><xdr:rowOff>0</xdr:rowOff></xdr:to>'
        '<xdr:pic><xdr:blipFill><a:blip r:embed="rId1"/></xdr:blipFill></xdr:pic><xdr:clientData/></xdr:twoCellAnchor></xdr:wsDr>';
    final changed = Archive();
    for (final f in zip) {
      final content = f.name == 'xl/drawings/drawing1.xml' ? utf8.encode(anchor) : f.content as List<int>;
      changed.addFile(ArchiveFile(f.name, content.length, content));
    }
    final image = XlsxImport.parse(Uint8List.fromList(ZipEncoder().encode(changed)!)).workbook.sheets[0].images.single;
    expect([image.x, image.y, image.w, image.h], [96, 30, 192, 90]);
  });

  test('Rückgängig-Stände speichern jedes Bild nur einmal', () {
    final w = Workbook();
    final png = Uint8List.fromList(List.filled(5000, 7));
    w.sheets[0].images.add(SheetImage(bytes: png, ext: 'png'));
    final pool = <Uint8List>[];
    final a = w.toJsonString(imagePool: pool);
    final b = w.toJsonString(imagePool: pool);
    expect(pool.length, 1);
    expect(a.length, lessThan(1000));
    expect(Workbook.fromJsonString(b, imagePool: pool).sheets[0].images.single.bytes, same(png));
    expect(Workbook.fromJsonString(w.toJsonString()).sheets[0].images.single.bytes, png);
  });

  test('Drehung, Zuschnitt und Spiegelung bleiben erhalten', () {
    for (final rot in [30.0, 90.0, 180.0, 270.0]) {
      final w = Workbook();
      w.sheets[0].images.add(SheetImage(bytes: Uint8List.fromList([1, 2, 3]), ext: 'png', x: 300, y: 300, w: 240, h: 90, rot: rot, cropL: .1, cropT: .2, cropR: .05, cropB: .15, flipH: true));
      final i = XlsxImport.parse(XlsxExport.build(w)).workbook.sheets[0].images.single;
      expect(i.rot, closeTo(rot, .01));
      expect([i.x, i.y, i.w, i.h], [for (final v in [300, 300, 240, 90]) closeTo(v, 1)]);
      expect([i.cropL, i.cropT, i.cropR, i.cropB], [for (final v in [.1, .2, .05, .15]) closeTo(v, .001)]);
      expect(i.flipH, isTrue);
      expect(i.flipV, isFalse);
    }
  });

  test('Diagramme stehen in der geschriebenen Excel-Datei', () {
    final w = Workbook();
    for (final (c, r, v) in [(1, 0, 'Jan'), (2, 0, 'Feb'), (0, 1, 'Nord'), (0, 2, 'Süd'), (1, 1, '3'), (2, 1, '4'), (1, 2, '5'), (2, 2, '6')]) {
      w.setInput(0, c, r, v);
    }
    for (final type in SheetChart.typeNames.keys) {
      w.addChart(0, SheetChart(type: type, c1: 0, r1: 0, c2: 2, r2: 2, title: 'Titel <$type>', x: 96, y: 150, w: 384, h: 240));
    }
    w.addChart(0, SheetChart(type: 'column', c1: 0, r1: 0, c2: 2, r2: 2, byRows: true, legend: false));
    final back = XlsxImport.parse(XlsxExport.build(w)).workbook.sheets[0].charts;
    expect(back.length, w.sheets[0].charts.length);
    for (var n = 0; n < back.length; n++) {
      final a = w.sheets[0].charts[n], b = back[n];
      expect([b.type, b.title, b.c1, b.r1, b.c2, b.r2, b.header, b.labels, b.byRows, b.legend], [a.type, a.title, a.c1, a.r1, a.c2, a.r2, a.header, a.labels, a.byRows, a.legend]);
      expect([b.x, b.y, b.w, b.h], [for (final v in [a.x, a.y, a.w, a.h]) closeTo(v, 1)]);
    }
  });

  test('Bilder wandern mit Zeilen und Spalten', () {
    final w = Workbook();
    w.setInput(0, 0, 0, 'x');
    final i = SheetImage(bytes: Uint8List.fromList([1]), ext: 'png', x: 200, y: 100, w: 50, h: 50);
    w.sheets[0].images.add(i);
    expect(w.insertRows(0, 1, 2), isTrue);
    expect(i.y, 160);
    expect(w.deleteRows(0, 1, 2), isTrue);
    expect(i.y, 100);
    expect(w.insertCols(0, 0, 1), isTrue);
    expect(i.x, 296);
    expect(w.insertRows(0, 20, 1), isTrue);
    expect(i.y, 100);
    w.setColWidth(0, 0, 196);
    expect(i.x, 396);
  });

  test('OpenDocument behält Bilder mit Drehung und Zuschnitt', () {
    // PNG-Kopf 192 × 96 Punkte, für den Zuschnitt in Längen.
    final png = Uint8List.fromList([137, 80, 78, 71, 13, 10, 26, 10, 0, 0, 0, 13, 73, 72, 68, 82, 0, 0, 0, 192, 0, 0, 0, 96, 8, 2, 0, 0, 0, 0, 0, 0, 0]);
    final w = Workbook();
    w.setInput(0, 0, 0, 'x');
    w.sheets[0].images
      ..add(SheetImage(bytes: png, ext: 'png', x: 120, y: 75, w: 300, h: 150, cropL: .25, cropB: .1))
      ..add(SheetImage(bytes: png, ext: 'png', x: 400, y: 200, w: 200, h: 100, rot: 90, flipH: true));
    final back = OdsImport.parse(OdsExport.build(w)).workbook.sheets[0].images;
    expect(back.length, 2);
    expect(back[0].bytes, png);
    expect([back[0].x, back[0].y, back[0].w, back[0].h], [for (final v in [120, 75, 300, 150]) closeTo(v, 1)]);
    expect([back[0].cropL, back[0].cropB], [closeTo(.25, .01), closeTo(.1, .01)]);
    expect([back[1].x, back[1].y, back[1].rot], [closeTo(400, 1), closeTo(200, 1), closeTo(90, .1)]);
    expect(back[1].flipH, isTrue);
  });
}
