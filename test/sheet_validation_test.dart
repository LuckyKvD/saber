import 'package:flutter_test/flutter_test.dart';
import 'package:saber/data/sheet/sheet_model.dart';
import 'package:saber/data/sheet/sheet_validation.dart';

void main() {
  test('Liste prüft ohne Groß-/Kleinschreibung', () {
    final v = DataValidation(c1: 0, r1: 0, c2: 0, r2: 5, a: 'Ja;Nein');
    expect(v.check('ja', () => ['Ja', 'Nein']), isNull);
    expect(v.check('Vielleicht', () => ['Ja', 'Nein']), isNotNull);
    expect(v.check('', () => ['Ja', 'Nein']), isNull);
  });

  test('Ganze Zahl zwischen 1 und 10', () {
    final v = DataValidation(c1: 0, r1: 0, c2: 0, r2: 0, kind: 'whole', a: '1', b: '10');
    expect(v.check('5', () => []), isNull);
    expect(v.check('11', () => []), isNotNull);
    expect(v.check('x', () => []), isNotNull);
  });

  test('JSON-Rundlauf der Regel am Blatt', () {
    final wb = Workbook();
    wb.setValidation(0, 0, 0, 0, 3, DataValidation(c1: 0, r1: 0, c2: 0, r2: 3, a: 'A;B'));
    final back = Workbook.fromJsonString(wb.toJsonString());
    expect(back.validationAt(0, 0, 2)?.a, 'A;B');
    expect(back.validationAt(0, 1, 2), isNull);
  });

  test('Grenze als Zellbezug', () {
    final wb = Workbook();
    wb.setInput(0, 3, 0, '10');
    wb.setValidation(0, 0, 0, 0, 0, DataValidation(c1: 0, r1: 0, c2: 0, r2: 0, kind: 'whole', op: 'le', a: '=D1'));
    expect(wb.validateInput(0, 0, 0, '9'), isNull);
    expect(wb.validateInput(0, 0, 0, '11'), isNotNull);
  });

  test('Liste aus Bereich', () {
    final wb = Workbook();
    wb.setInput(0, 2, 0, 'Rot');
    wb.setInput(0, 2, 1, 'Grün');
    wb.setValidation(0, 0, 0, 0, 0, DataValidation(c1: 0, r1: 0, c2: 0, r2: 0, a: '=C1:C2'));
    expect(wb.validateInput(0, 0, 0, 'grün'), isNull);
    expect(wb.validateInput(0, 0, 0, 'Blau'), isNotNull);
  });
}
