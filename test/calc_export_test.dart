import 'package:flutter_test/flutter_test.dart';
import 'package:saber/data/calc/calc_engine.dart';
import 'package:saber/data/calc/calc_export.dart';
import 'package:saber/data/sheet/sheet_model.dart';

void main() {
  test('Plus/Minus-Streifen: Summe wird Formel', () {
    final t = [const TapeLine('+', 5), const TapeLine('−', 3), const TapeLine('', 2), const TapeLine('=', 4)];
    // Streifenzeile 0 liegt in Tabellenzeile 1 (0-basiert) → Zellen B2, B3, B4
    expect(tapeTotalFormulas(t, startRow: 1)[3], '=B2+B3-B4');
  });

  test('Mit Mal oder Klammer bleibt es ein Wert', () {
    final t = [const TapeLine('×', 5), const TapeLine('', 2), const TapeLine('=', 10)];
    expect(tapeTotalFormulas(t, startRow: 0), isEmpty);
  });

  test('Mehrere Reihen getrennt', () {
    final t = [const TapeLine('+', 1), const TapeLine('', 2), const TapeLine('=', 3), const TapeLine('+', 4), const TapeLine('', 5), const TapeLine('=', 9)];
    final f = tapeTotalFormulas(t, startRow: 0);
    expect(f[2], '=B1+B2');
    expect(f[5], '=B4+B5');
  });

  test('Streifen kommt in ein neues Blatt, vorhandene bleiben', () {
    final c = CalcEngine();
    final first = tapeSheetContent(c);
    final wb = Workbook.fromJsonString(tapeSheetContent(c, first));
    expect(wb.sheets.length, 2);
    expect(wb.active, 1);
    expect(tapeDocContent(c, tapeDocContent(c)).split('Tippstreifen').length, 3);
  });
}
