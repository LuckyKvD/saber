import 'package:flutter_test/flutter_test.dart';
import 'package:saber/data/calc/calc_engine.dart';

void _num(CalcEngine c, String s) {
  for (final ch in s.split('')) {
    if (ch == ',') {
      c.dot();
    } else {
      c.digit(int.parse(ch));
    }
  }
}

void main() {
  test('Punkt vor Strich und Ergebnis', () {
    final c = CalcEngine();
    _num(c, '2');
    c.op('+');
    _num(c, '3');
    c.op('*');
    _num(c, '4');
    c.equals();
    expect(c.display, '14,00');
    expect(c.tape.last.op, '=');
    expect(c.tape.last.value, 14);
  });

  test('Klammern und automatisches Schließen', () {
    final c = CalcEngine();
    c.lparen();
    _num(c, '2');
    c.op('+');
    _num(c, '3');
    c.rparen();
    c.op('*');
    _num(c, '4');
    c.equals();
    expect(c.tape.last.value, 20);
    c.clearAll();
    c.lparen();
    _num(c, '1');
    c.op('+');
    _num(c, '1');
    c.equals(); // Klammer offen
    expect(c.tape.last.value, 2);
  });

  test('Division durch 0 ist ein Fehler, danach geht es weiter', () {
    final c = CalcEngine();
    _num(c, '5');
    c.op('/');
    _num(c, '0');
    c.equals();
    expect(c.error, isTrue);
    expect(c.display, 'Fehler');
    _num(c, '7');
    expect(c.error, isFalse);
    expect(c.display, '7');
  });

  test('Weiterrechnen mit dem Ergebnis, Tausenderpunkte, Komma', () {
    final c = CalcEngine();
    _num(c, '1234,5');
    c.op('+');
    _num(c, '1000');
    c.equals();
    expect(c.display, '2.234,50');
    c.op('-');
    _num(c, '34,5');
    c.equals();
    expect(c.tape.last.value, 2200);
  });

  test('Prozent wie an der Kasse', () {
    final c = CalcEngine();
    _num(c, '200');
    c.op('+');
    _num(c, '10');
    c.percent();
    c.equals();
    expect(c.tape.last.value, 220);
    c.clearAll();
    _num(c, '200');
    c.op('*');
    _num(c, '10');
    c.percent();
    c.equals();
    expect(c.tape.last.value, 20);
  });

  test('Speicher', () {
    final c = CalcEngine();
    _num(c, '5');
    c.mPlus();
    c.clearAll();
    _num(c, '3');
    c.mMinus();
    expect(c.memory, 2);
    c.clearAll();
    c.mRecall();
    expect(c.display, '2');
    c.op('*');
    _num(c, '4');
    c.equals();
    expect(c.tape.last.value, 8);
    c.mClear();
    expect(c.hasMemory, isFalse);
  });

  test('Gleitkomma-Rauschen und ±, Rückschritt', () {
    final c = CalcEngine()..decimals = null;
    _num(c, '0,1');
    c.op('+');
    _num(c, '0,2');
    c.equals();
    expect(c.display, '0,3');
    c.clearAll();
    _num(c, '12');
    c.negate();
    expect(c.display, '-12');
    c.backspace();
    expect(c.display, '-1');
  });
}
