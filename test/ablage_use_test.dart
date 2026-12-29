import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:saber/data/ablage/ablage_use.dart';
import 'package:saber/data/documents.dart';
import 'package:saber/data/sheet/sheet_model.dart';

void main() {
  test('Ziele je Dateityp', () {
    expect(AblageUse.intoDoc('pdf'), isTrue);
    expect(AblageUse.intoDoc('docx'), isTrue);
    expect(AblageUse.intoDoc('xlsx'), isFalse);
    expect(AblageUse.intoSheet('xlsx'), isTrue);
    expect(AblageUse.intoSheet('docx'), isFalse);
    expect(AblageUse.intoSheet('zip'), isFalse);
  });

  test('Text und Bild werden als eigene Absätze angehängt', () {
    final doc = FederDoc();
    AblageUse.appendText(doc, 'Erste Zeile\r\nZweite Zeile\n\n');
    expect(doc.delta, [
      {'insert': 'Erste Zeile\nZweite Zeile\n'},
    ]);
    AblageUse.appendImage(doc, 'i1', DocImage(data: Uint8List(1), ext: 'png', wPt: 10, hPt: 10));
    expect(doc.images.keys, ['i1']);
    expect(doc.delta.length, 3);
    expect(doc.delta.last, {'insert': '\n'});
  });

  test('CSV-Zeilen landen unter dem Inhalt, Formeln bleiben Text', () {
    final wb = Workbook();
    final sheet = wb.sheets.first;
    AblageUse.appendRows(sheet, AblageUse.rowsOf('csv', 'a;b\n1;=1+1'));
    AblageUse.appendRows(sheet, AblageUse.rowsOf('txt', 'x;y'));
    expect(sheet.at(0, 0)!.raw, 'a');
    expect(sheet.at(1, 1)!.raw, "'=1+1");
    expect(sheet.at(0, 3)!.raw, 'x;y');
  });

  test('Zusätzliche Blätter bekommen freie Namen', () {
    final wb = Workbook();
    AblageUse.appendSheets(wb, Workbook());
    expect([for (final s in wb.sheets) s.name], ['Tabelle1', 'Tabelle1 (2)']);
  });
}
