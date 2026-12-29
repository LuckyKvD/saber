import 'package:flutter_test/flutter_test.dart';
import 'package:saber/data/sheet/sheet_model.dart';

void main() {
  Workbook filled() {
    final wb = Workbook();
    wb.setRaw(0, 0, 0, '1'); // A1
    wb.setRaw(0, 0, 1, '2'); // A2
    wb.setRaw(0, 0, 2, '3'); // A3
    wb.setRaw(0, 1, 1, 'b'); // B2
    wb.setRaw(0, 2, 0, '=A2+A3'); // C1
    return wb;
  }

  test('Zellen nach unten einfügen schiebt nur den Streifen und führt Bezüge mit', () {
    final wb = filled();
    expect(wb.shiftCells(0, 0, 1, 0, 1, down: true, insert: true), isTrue);
    expect(wb.rawAt(0, 0, 1), '');
    expect(wb.rawAt(0, 0, 2), '2');
    expect(wb.rawAt(0, 1, 1), 'b');
    expect(wb.rawAt(0, 2, 0), '=A3+A4');
  });

  test('Zellen nach oben löschen; Bezug auf Gelöschtes wird zum Fehler', () {
    final wb = filled();
    expect(wb.shiftCells(0, 0, 1, 0, 1, down: true, insert: false), isTrue);
    expect(wb.rawAt(0, 0, 1), '3');
    expect(wb.rawAt(0, 1, 1), 'b');
    expect(wb.rawAt(0, 2, 0), contains('#'));
  });

  test('Nach rechts einfügen und bei halb getroffener Verbindung nichts ändern', () {
    final wb = filled();
    expect(wb.shiftCells(0, 0, 0, 0, 0, down: false, insert: true), isTrue);
    expect(wb.rawAt(0, 1, 0), '1');
    expect(wb.rawAt(0, 3, 0), '=A2+A3');
    wb.sheets[0].merges.add(const MergeRange(0, 4, 1, 5));
    expect(wb.shiftCells(0, 0, 3, 0, 3, down: true, insert: true), isFalse);
  });
}
