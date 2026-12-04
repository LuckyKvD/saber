import 'package:flutter_test/flutter_test.dart';
import 'package:saber/data/ai/ai_tasks.dart';
import 'package:saber/data/sheet/sheet_model.dart';

void main() {
  test('AiFormula: erkennt Formelzeile, Rest bleibt Hinweis', () {
    final f = AiFormula.parse('Formel: =SUMME(A1:A3)\n- Bereich war falsch');
    expect(f!.formula, '=SUMME(A1:A3)');
    expect(f.note, '- Bereich war falsch');
  });

  test('AiFormula: Backticks, Fettdruck, Codezaun', () {
    expect(AiFormula.parse('```\n**Korrigierte Formel:** `=A1+B1`\n```')!.formula, '=A1+B1');
    expect(AiFormula.parse('• Formel: =WENN(A1>0;1;2)')!.formula, '=WENN(A1>0;1;2)');
  });

  test('AiFormula: ohne Formel null', () {
    expect(AiFormula.parse('Alles in Ordnung.'), isNull);
    expect(AiFormula.parse('Formel: ='), isNull);
  });

  test('Workbook: aktives Blatt bleibt im JSON erhalten', () {
    final wb = Workbook();
    wb.addSheet(wb.uniqueSheetName('Tippstreifen'));
    wb.active = 1;
    final back = Workbook.fromJsonString(wb.toJsonString());
    expect(back.active, 1);
    expect(back.sheets[1].name, 'Tippstreifen');
  });
}
