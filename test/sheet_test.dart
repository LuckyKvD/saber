import 'dart:convert';
import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:saber/data/sheet/sheet_chart.dart';
import 'package:saber/data/sheet/sheet_filter.dart';
import 'package:saber/data/sheet/xlsx_io.dart';
import 'package:saber/pages/sheet/sheet_grid.dart';
import 'package:saber/pages/sheet/chart_painter.dart';
import 'package:saber/data/sheet/sheet_cond.dart';
import 'package:saber/data/sheet/sheet_format.dart';
import 'package:saber/data/sheet/sheet_pdf.dart';
import 'package:saber/data/sheet/sheet_series.dart';
import 'package:saber/data/sheet/sheet_formula.dart';
import 'package:saber/data/sheet/sheet_model.dart';

Workbook wb([Map<String, String> cells = const {}]) {
  final w = Workbook();
  w.clock = () => DateTime(2026, 11, 29, 12);
  cells.forEach((k, v) {
    final r = parseCellRef(k)!;
    w.setInput(0, r.col, r.row, v);
  });
  return w;
}

Object? v(Workbook w, String ref, {int sheet = 0}) {
  final r = parseCellRef(ref)!;
  return w.valueAt(sheet, r.col, r.row);
}

String d(Workbook w, String ref, {int sheet = 0}) {
  final r = parseCellRef(ref)!;
  return w.displayAt(sheet, r.col, r.row);
}

void main() {
  condTests();
  chartTests();
  pdfTests();
  seriesTests();
  sortFilterTests();
  namesProtectionFormulaTests();
  moreFunctionTests();
  group('Zahlen und Formate', () {
    test('Eingabe deutsch', () {
      expect(parseNumber('1.234,5'), 1234.5);
      expect(parseNumber('12,5'), 12.5);
      expect(parseNumber('0.5'), 0.5);
      expect(parseNumber('abc'), isNull);
      expect(parseNumber('1,2,3'), isNull);
    });

    test('Anzeige', () {
      expect(formatGeneral(1234.5), '1234,5');
      expect(formatGeneral(0.1 + 0.2), '0,3');
      expect(formatGeneral(100), '100');
      expect(formatGeneral(1e12), '1E+12');
      expect(formatFixed(1234567.891, 2, thousands: true), '1.234.567,89');
      expect(formatFixed(-0.001, 2), '0,00');
      expect(formatFixed(1.005, 2), '1,01');
      expect(roundTo(2.5, 0), 3);
      expect(roundTo(-2.5, 0), -3);
      expect(roundTo(1234, -2), 1200);
    });

    test('Währung, Prozent, Datum', () {
      const eur = NumFmt(FmtKind.currency);
      expect(formatValue(1234.5, eur), '1.234,50 €');
      expect(formatValue(1234.5, const NumFmt(FmtKind.currency, currency: 'GBP')), '1.234,50 £');
      expect(formatValue(1234.5, const NumFmt(FmtKind.currency, currency: 'CHF')), '1.234,50 CHF');
      expect(formatValue(0.125, const NumFmt(FmtKind.percent, decimals: 1)), '12,5%');
      expect(formatValue(46000, const NumFmt(FmtKind.date)), '09.12.2025');
      expect(formatValue(1234.567, const NumFmt(FmtKind.number, decimals: 0)), '1.235');
    });

    test('Komma mit Leerzeichen, US-Dollar, Zeilenumbruch', () {
      expect(parseNumber('100, 50'), 100.5);
      expect(parseNumber('100 ,50'), 100.5);
      expect(parseNumber('1.234, 5'), 1234.5);
      final w = wb({'A1': '100, 50', 'A2': '12 \$', 'A3': '7 USD', 'A4': 'Zeile 1\nZeile 2'});
      w.setInput(0, 1, 0, '=SUMME(A1:A3)');
      expect(v(w, 'A1'), 100.5);
      expect(d(w, 'A2'), '12,00 \$');
      expect(d(w, 'A3'), '7,00 \$');
      expect(w.styleAt(0, 0, 3).wrap, isTrue);
      expect(v(w, 'B1'), 119.5);
      final j = Workbook.fromJsonString(w.toJsonString());
      expect(j.styleAt(0, 0, 3).wrap, isTrue);
    });

    test('Erkennung bei der Eingabe', () {
      final w = wb({'A1': '12 €', 'A2': '15%', 'A3': '29.11.2026', 'A4': '1.234,5', 'A5': 'Hallo'});
      expect(d(w, 'A1'), '12,00 €');
      expect(d(w, 'A2'), '15%');
      expect(d(w, 'A3'), '29.11.2026');
      expect(d(w, 'A4'), '1234,5');
      expect(d(w, 'A5'), 'Hallo');
      expect(v(w, 'A2'), closeTo(0.15, 1e-12));
    });
  });

  group('Formeln', () {
    test('Grundrechenarten und Rangfolge', () {
      final w = wb({
        'A1': '=1+2*3',
        'A2': '=(1+2)*3',
        'A3': '=2^3^2',
        'A4': '=-2^2',
        'A5': '=10/4',
        'A6': '=50%',
        'A7': '=1,5+1,5',
        'A8': '="a"&"b"&1',
      });
      expect(v(w, 'A1'), 7);
      expect(v(w, 'A2'), 9);
      expect(v(w, 'A3'), 64);
      expect(v(w, 'A4'), 4);
      expect(v(w, 'A5'), 2.5);
      expect(v(w, 'A6'), 0.5);
      expect(v(w, 'A7'), 3);
      expect(v(w, 'A8'), 'ab1');
    });

    test('Bezüge und Aktualisierung in Echtzeit', () {
      final w = wb({'A1': '5', 'A2': '7', 'A3': '=A1+A2', 'A4': '=A3*2'});
      expect(v(w, 'A4'), 24);
      w.setInput(0, 0, 0, '10');
      expect(v(w, 'A3'), 17);
      expect(v(w, 'A4'), 34);
    });

    test('Bereiche und Funktionen', () {
      final w = wb({
        'A1': '1', 'A2': '2', 'A3': '3', 'A4': '4',
        'B1': '=SUMME(A1:A4)',
        'B2': '=MITTELWERT(A1:A4)',
        'B3': '=MIN(A1:A4)',
        'B4': '=MAX(A1:A4;100)',
        'B5': '=ANZAHL(A1:A6)',
        'B6': '=RUNDEN(2,345;2)',
        'B7': '=AUFRUNDEN(2,341;2)',
        'B8': '=ABRUNDEN(2,349;2)',
        'B9': '=MEDIAN(A1:A4)',
        'B10': '=PRODUKT(A1:A4)',
        'B11': '=SUMME(A1:A2;A4)',
      });
      expect(v(w, 'B1'), 10);
      expect(v(w, 'B2'), 2.5);
      expect(v(w, 'B3'), 1);
      expect(v(w, 'B4'), 100);
      expect(v(w, 'B5'), 4);
      expect(v(w, 'B6'), 2.35);
      expect(v(w, 'B7'), 2.35);
      expect(v(w, 'B8'), 2.34);
      expect(v(w, 'B9'), 2.5);
      expect(v(w, 'B10'), 24);
      expect(v(w, 'B11'), 7);
    });


    test('Funktionsblock 1: Statistik, Normalverteilung, Umrechnungen', () {
      final w = wb({
        'A1': '2', 'A2': '4', 'A3': '4', 'A4': '4', 'A5': '5', 'A6': '5', 'A7': '7', 'A8': '9',
        'C1': '1', 'C2': '2', 'C3': '3', 'C4': '4',
        'D1': '2', 'D2': '4', 'D3': '5', 'D4': '9',
        'B1': '=STABW.N(A1:A8)',
        'B2': '=STABW.S(A1:A8)',
        'B3': '=VAR.P(A1:A8)',
        'B4': '=VAR.S(A1:A8)',
        'B5': '=MODUS.EINF(A1:A8)',
        'B6': '=GESTUTZTMITTEL(A1:A8;0,25)',
        'B7': '=SCHIEFE.P(A1:A8)',
        'B8': '=KOVARIANZ.S(C1:C4;D1:D4)',
        'B9': '=NORM.S.VERT(1,96;WAHR)',
        'B10': '=NORM.VERT(110;100;15;WAHR)',
        'B11': '=NORM.INV(0,975;0;1)',
        'B12': '=PHI(0)',
        'B13': '=GAUSS(1)',
        'B14': '=COTH(1)',
        'B15': '=CSCH(1)',
        'B16': '=SECH(1)',
        'B17': '=ARCCOT(1)',
        'B18': '=ARCCOTH(2)',
        'B19': '=GAUSSFEHLER(1)',
        'B20': '=GAUSSFKOMPL(1)',
        'B21': '=GAUSSFEHLER(0,5;1)',
        'E1': '=OKTINDEZ("17")',
        'E2': '=DEZINOKT(15)',
        'E3': '=BININHEX("11111111")',
        'E4': '=HEXINBIN("F")',
        'E5': '=OKTINBIN("7")',
        'E6': '=ARCSIN(1)',
        'E7': '=QUADRATESUMME(3;4)',
      });
      double nm(String ref) => (v(w, ref)! as num).toDouble();
      expect(nm('B1'), closeTo(2, 1e-12));
      expect(nm('B2'), closeTo(2.138089935299395, 1e-12));
      expect(nm('B3'), closeTo(4, 1e-12));
      expect(nm('B4'), closeTo(4.571428571428571, 1e-12));
      expect(nm('B5'), 4);
      expect(nm('B6'), closeTo(4.833333333333333, 1e-12));
      expect(nm('B7'), closeTo(0.65625, 1e-12));
      expect(nm('B8'), closeTo(3.6666666666666665, 1e-12));
      expect(nm('B9'), closeTo(0.9750021048517795, 1e-12));
      expect(nm('B10'), closeTo(0.7475074624530771, 1e-12));
      expect(nm('B11'), closeTo(1.959963984540054, 1e-9));
      expect(nm('B12'), closeTo(0.3989422804014327, 1e-12));
      expect(nm('B13'), closeTo(0.3413447460685429, 1e-12));
      expect(nm('B14'), closeTo(1.3130352854993315, 1e-12));
      expect(nm('B15'), closeTo(0.8509181282393216, 1e-12));
      expect(nm('B16'), closeTo(0.6480542736638855, 1e-12));
      expect(nm('B17'), closeTo(0.7853981633974483, 1e-12));
      expect(nm('B18'), closeTo(0.5493061443340549, 1e-12));
      expect(nm('B19'), closeTo(0.8427007929497149, 1e-12));
      expect(nm('B20'), closeTo(0.15729920705028513, 1e-12));
      expect(nm('B21'), closeTo(0.3222009151366684, 1e-12));
      expect(nm('E1'), 15);
      expect(v(w, 'E2'), '17');
      expect(v(w, 'E3'), 'FF');
      expect(v(w, 'E4'), '1111');
      expect(v(w, 'E5'), '111');
      expect(nm('E6'), closeTo(1.5707963267948966, 1e-12));
      expect(nm('E7'), 25);
    });

    test('Englische Namen werden verstanden', () {
      final w = wb({'A1': '2', 'A2': '3', 'A3': '=SUM(A1:A2)', 'A4': '=IF(A3>4;"ja";"nein")'});
      expect(v(w, 'A3'), 5);
      expect(v(w, 'A4'), 'ja');
    });

    test('WENN, UND, ODER, WENNFEHLER', () {
      final w = wb({
        'A1': '5',
        'B1': '=WENN(A1>3;"groß";"klein")',
        'B2': '=WENN(UND(A1>3;A1<10);1;0)',
        'B3': '=WENN(ODER(A1<3;A1>10);1;0)',
        'B4': '=WENNFEHLER(1/0;"x")',
        'B5': '=WENNFEHLER(4;"x")',
        'B6': '=NICHT(WAHR)',
        'B7': '=WENN(FALSCH;1)',
      });
      expect(v(w, 'B1'), 'groß');
      expect(v(w, 'B2'), 1);
      expect(v(w, 'B3'), 0);
      expect(v(w, 'B4'), 'x');
      expect(v(w, 'B5'), 4);
      expect(v(w, 'B6'), false);
      expect(v(w, 'B7'), false);
    });

    test('SUMMEWENN, ZÄHLENWENN, MITTELWERTWENN', () {
      final w = wb({
        'A1': 'Apfel', 'B1': '10',
        'A2': 'Birne', 'B2': '20',
        'A3': 'Apfel', 'B3': '30',
        'C1': '=SUMMEWENN(A1:A3;"Apfel";B1:B3)',
        'C2': '=ZÄHLENWENN(A1:A3;"Apfel")',
        'C3': '=ZÄHLENWENN(B1:B3;">15")',
        'C4': '=MITTELWERTWENN(A1:A3;"Apfel";B1:B3)',
        'C5': '=SUMMEWENN(B1:B3;"<=20")',
        'C6': '=ZÄHLENWENN(A1:A3;"A*")',
      });
      expect(v(w, 'C1'), 40);
      expect(v(w, 'C2'), 2);
      expect(v(w, 'C3'), 2);
      expect(v(w, 'C4'), 20);
      expect(v(w, 'C5'), 30);
      expect(v(w, 'C6'), 2);
    });

    test('SVERWEIS und INDEX', () {
      final w = wb({
        'A1': '1', 'B1': 'eins',
        'A2': '2', 'B2': 'zwei',
        'A3': '3', 'B3': 'drei',
        'D1': '=SVERWEIS(2;A1:B3;2;FALSCH)',
        'D2': '=SVERWEIS(2,5;A1:B3;2)',
        'D3': '=SVERWEIS(9;A1:B3;2;FALSCH)',
        'D4': '=INDEX(A1:B3;3;2)',
      });
      expect(v(w, 'D1'), 'zwei');
      expect(v(w, 'D2'), 'zwei');
      expect(v(w, 'D3'), SheetError.na);
      expect(v(w, 'D4'), 'drei');
    });

    test('Text und Datum', () {
      final w = wb({
        'A1': 'Hallo Welt',
        'B1': '=LINKS(A1;5)',
        'B2': '=RECHTS(A1;4)',
        'B3': '=TEIL(A1;7;2)',
        'B4': '=LÄNGE(A1)',
        'B5': '=GROSS(A1)',
        'B6': '=VERKETTEN("a";1;"b")',
        'B7': '=TEXT(1234,5;"#.##0,00")',
        'B8': '=TEXT(0,256;"0%")',
        'B9': '=DATUM(2026;11;29)',
        'B10': '=JAHR(B9)&"/"&MONAT(B9)&"/"&TAG(B9)',
        'B11': '=HEUTE()',
        'B12': '=TEXT(B9;"TT.MM.JJJJ")',
        'B13': '=B9+1',
      });
      expect(v(w, 'B1'), 'Hallo');
      expect(v(w, 'B2'), 'Welt');
      expect(v(w, 'B3'), 'We');
      expect(v(w, 'B4'), 10);
      expect(v(w, 'B5'), 'HALLO WELT');
      expect(v(w, 'B6'), 'a1b');
      expect(v(w, 'B7'), '1.234,50');
      expect(v(w, 'B8'), '26%');
      expect(formatDate(v(w, 'B9')! as double), '29.11.2026');
      expect(v(w, 'B10'), '2026/11/29');
      expect(v(w, 'B11'), v(w, 'B9'));
      expect(v(w, 'B12'), '29.11.2026');
      expect(v(w, 'B13'), (v(w, 'B9')! as double) + 1);
    });

    test('Fehler', () {
      final w = wb({
        'A1': '=1/0',
        'A2': '=A1+1',
        'A3': '=Unbekannt',
        'A4': '=FOO(1)',
        'A5': '="a"+1',
        'A6': '=1+',
        'A7': '=A7',
        'A8': '=A9',
        'A9': '=A8',
        'A10': '=WURZEL(-1)',
        'A11': '=Gibtsnicht!A1',
      });
      expect(v(w, 'A1'), SheetError.div0);
      expect(v(w, 'A2'), SheetError.div0);
      expect(v(w, 'A3'), SheetError.name);
      expect(v(w, 'A4'), SheetError.name);
      expect(v(w, 'A5'), SheetError.value);
      expect(v(w, 'A6'), SheetError.formula);
      expect(v(w, 'A7'), SheetError.circular);
      expect(v(w, 'A8'), SheetError.circular);
      expect(v(w, 'A9'), SheetError.circular);
      expect(v(w, 'A10'), SheetError.number);
      expect(v(w, 'A11'), SheetError.ref);
    });

    test('Vergleiche', () {
      final w = wb({
        'A1': '=1<2',
        'A2': '="a"="A"',
        'A3': '=1<>1',
        'A4': '=3>=3',
      });
      expect(v(w, 'A1'), true);
      expect(v(w, 'A2'), true);
      expect(v(w, 'A3'), false);
      expect(v(w, 'A4'), true);
    });

    test('Leere Zelle zählt als 0', () {
      final w = wb({'A1': '=B1+1', 'A2': '=B1', 'A3': '=SUMME(B1:B5)'});
      expect(v(w, 'A1'), 1);
      expect(v(w, 'A2'), 0);
      expect(v(w, 'A3'), 0);
    });
  });

  group('Mehrere Blätter', () {
    test('Bezug auf andere Blätter, auch mit Leerzeichen im Namen', () {
      final w = wb({'A1': '10'});
      final s2 = w.addSheet('Zweites Blatt');
      w.setInput(s2, 0, 0, '32');
      w.setInput(0, 1, 0, "=A1+'Zweites Blatt'!A1");
      w.setInput(0, 2, 0, '=SUMME(Tabelle1!A1:B1)');
      expect(v(w, 'B1'), 42);
      expect(v(w, 'C1'), 52);
      w.setInput(s2, 0, 0, '2');
      expect(v(w, 'B1'), 12);
    });

    test('Umbenennen passt Formeln an', () {
      final w = wb({'A1': '1'});
      final s2 = w.addSheet('Zwei');
      w.setInput(s2, 0, 0, '=Tabelle1!A1*5');
      expect(w.renameSheet(0, 'Eins eins'), isNull);
      expect(w.rawAt(s2, 0, 0), "=\'Eins eins\'!A1*5");
      expect(v(w, 'A1', sheet: s2), 5);
      expect(w.renameSheet(0, 'Zwei'), isNotNull);
      expect(w.renameSheet(0, 'a/b'), isNotNull);
    });

    test('Löschen eines Blatts ergibt #BEZUG!', () {
      final w = wb();
      final s2 = w.addSheet('Zwei');
      w.setInput(0, 0, 0, '=Zwei!A1');
      expect(w.removeSheet(s2), isTrue);
      expect(v(w, 'A1'), SheetError.ref);
      expect(w.removeSheet(0), isFalse);
    });

    test('Zirkel über Blätter', () {
      final w = wb();
      final s2 = w.addSheet('Zwei');
      w.setInput(0, 0, 0, '=Zwei!A1');
      w.setInput(s2, 0, 0, '=Tabelle1!A1');
      expect(v(w, 'A1'), SheetError.circular);
    });
  });

  group('Kopieren und Ausfüllen', () {
    test('Relative und absolute Bezüge', () {
      expect(Workbook.shiftRaw(r'=A1+$B$2+C$3', 1, 2), r'=B3+$B$2+D$3');
      expect(Workbook.shiftRaw('=SUMME(A1:A3)', 2, 0), '=SUMME(C1:C3)');
      expect(Workbook.shiftRaw('=A1', -1, 0), '=#BEZUG!');
      expect(Workbook.shiftRaw('Text', 1, 1), 'Text');
      expect(Workbook.shiftRaw("=Tabelle2!A1*2,5", 0, 1), '=Tabelle2!A2*2,5');
    });

    test('Formeltext hin und zurück (deutsch/englisch)', () {
      final n = FormulaParser.parse('WENN(A1>1,5;SUMME(B1:B3);"x")');
      expect(formulaText(n), 'WENN(A1>1,5;SUMME(B1:B3);"x")');
      expect(formulaText(n, english: true), 'IF(A1>1.5,SUM(B1:B3),"x")');
      final e = FormulaParser.parse('IF(A1>1.5,SUM(B1:B3),"x")', english: true);
      expect(formulaText(e), 'WENN(A1>1,5;SUMME(B1:B3);"x")');
    });

    test('moderne englische Excel-Namen (xlsx) werden erkannt', () {
      for (final (src, internal) in [
        ('STDEV.P(A1:A4)', 'STDEVP(A1:A4)'),
        ('STDEV.S(A1:A4)', 'STDEV(A1:A4)'),
        ('VAR.P(A1:A4)', 'VARP(A1:A4)'),
        ('MODE.SNGL(A1:A4)', 'MODE(A1:A4)'),
        ('COVARIANCE.P(A1:A4,B1:B4)', 'COVAR(A1:A4,B1:B4)'),
        ('QUARTILE.INC(A1:A4,1)', 'QUARTILE(A1:A4,1)'),
        ('PERCENTILE.INC(A1:A4,0.5)', 'PERCENTILE(A1:A4,0.5)'),
        ('RANK.EQ(5,A1:A4)', 'RANK(5,A1:A4)'),
        ('NORMSDIST(1)', 'NORM.S.DIST(1)'),
      ]) {
        final e = FormulaParser.parse(src, english: true);
        expect(formulaText(e, english: true), internal, reason: src);
      }
    });
  });

  group('Speichern', () {
    test('JSON hin und zurück', () {
      final w = wb({'A1': '5', 'B2': '=A1*2', 'C3': '12 €'});
      w.addSheet('Zwei');
      w.setStyle(0, 0, 0, const CellStyle(align: 2, fill: 0xFFFFEE00, bold: true));
      w.setColWidth(0, 1, 120);
      w.setRowHeight(1, 3, 40);
      final r = Workbook.fromJsonString(w.toJsonString());
      expect(r.sheets.map((s) => s.name), ['Tabelle1', 'Zwei']);
      expect(r.rawAt(0, 1, 1), '=A1*2');
      expect(v(r, 'B2'), 10);
      expect(d(r, 'C3'), '12,00 €');
      expect(r.styleAt(0, 0, 0), const CellStyle(align: 2, fill: 0xFFFFEE00, bold: true));
      expect(r.sheets[0].colWidths[1], 120);
      expect(r.sheets[1].rowHeights[3], 40);
    });

    test('Leere Zellen verschwinden', () {
      final w = wb({'A1': '5'});
      w.setInput(0, 0, 0, '');
      expect(w.sheets[0].cells, isEmpty);
      expect(w.sheets[0].maxRow, -1);
    });
  });

  group('Weitere Funktionen', () {
    Workbook data() => wb({
      'A1': '1', 'A2': '2', 'A3': '3', 'A4': '4',
      'B1': 'a', 'B2': 'b', 'B3': 'a', 'B4': 'b',
      'C1': '10', 'C2': '20', 'C3': '30', 'C4': '40',
      'D1': 'x', 'E1': 'y', 'F1': 'z', 'D2': '1', 'E2': '2', 'F2': '3',
    });

    Object? f(Workbook w, String formula) {
      w.setInput(0, 10, 10, formula);
      return w.valueAt(0, 10, 10);
    }

    test('Mehrfach-Kriterien, WENNS, WAHL', () {
      final w = data();
      expect(f(w, '=SUMMEWENNS(C1:C4;B1:B4;"a";A1:A4;">1")'), 30);
      expect(f(w, '=ZÄHLENWENNS(B1:B4;"a")'), 2);
      expect(f(w, '=MITTELWERTWENNS(C1:C4;B1:B4;"b")'), 30);
      expect(f(w, '=WENNS(A1>5;"x";A1>0;"y")'), 'y');
      expect(f(w, '=WAHL(2;"a";"b";"c")'), 'b');
    });

    test('Nachschlagen', () {
      final w = data();
      expect(f(w, '=WVERWEIS("y";D1:F2;2;0)'), 2);
      expect(f(w, '=VERGLEICH(3;A1:A4;0)'), 3);
      expect(f(w, '=VERGLEICH(2,5;A1:A4;1)'), 2);
      expect(f(w, '=XVERWEIS("b";B1:B4;C1:C4)'), 20);
      expect(f(w, '=XVERWEIS("q";B1:B4;C1:C4;"n.v.")'), 'n.v.');
      expect(f(w, '=SVERWEIS(3;A1:C4;3;0)'), 30);
    });

    test('Rangfolge, Mathe, Text', () {
      final w = data();
      expect(f(w, '=KGRÖSSTE(A1:A4;2)'), 3);
      expect(f(w, '=KKLEINSTE(A1:A4;1)'), 1);
      expect(f(w, '=RANG(3;A1:A4)'), 2);
      expect(f(w, '=VORZEICHEN(-5)'), -1);
      expect(f(w, '=LN(1)'), 0);
      expect(f(w, '=LOG(100)'), closeTo(2, 1e-12));
      expect(f(w, '=WECHSELN("a-b-c";"-";"+")'), 'a+b+c');
      expect(f(w, '=WECHSELN("a-b-c";"-";"+";2)'), 'a-b+c');
      expect(f(w, '=FINDEN("b";"abc")'), 2);
      expect(f(w, '=SUCHEN("B";"abc")'), 2);
      expect(f(w, '=WERT("12,5")'), 12.5);
      expect(f(w, '=WIEDERHOLEN("ab";3)'), 'ababab');
      expect(f(w, '=TEXTVERKETTEN(", ";1;"a";"";"b")'), 'a, b');
    });

    test('Datum', () {
      final w = data();
      expect(f(w, '=WOCHENTAG(DATUM(2026;11;30);2)'), 1);
      expect(f(w, '=WOCHENTAG(DATUM(2026;11;30))'), 2);
      expect(f(w, '=EDATUM(DATUM(2026;1;31);1)'), f(w, '=DATUM(2026;2;28)'));
      expect(f(w, '=MONATSENDE(DATUM(2026;2;10);0)'), f(w, '=DATUM(2026;2;28)'));
      expect(f(w, '=TAGE(DATUM(2026;12;1);DATUM(2026;11;1))'), 30);
    });

    test('Finanzfunktionen', () {
      final w = data();
      expect(f(w, '=RMZ(0,05/12;120;100000)'), closeTo(-1060.655, 0.01));
      expect(f(w, '=BW(0,05/12;120;-1060,6552)'), closeTo(100000, 1));
      expect(f(w, '=ZW(0,05/12;120;-100)'), closeTo(15528.23, 0.01));
      expect(f(w, '=ZZR(0,05/12;-1060,6552;100000)'), closeTo(120, 0.01));
      expect(f(w, '=ZINS(120;-1060,6552;100000)'), closeTo(0.05 / 12, 1e-6));
      expect(f(w, '=ZINSZ(0,05/12;1;120;100000)'), closeTo(-416.667, 0.01));
      expect(f(w, '=KAPZ(0,05/12;1;120;100000)'), closeTo(-643.99, 0.01));
      expect(f(w, '=NBW(0,1;100;100)'), closeTo(173.554, 0.001));
    });

    test('Schrift-Formate in JSON', () {
      const st = CellStyle(underline: 2, strike: true, size: 14, font: 'LiberationSerif', wrap: true);
      expect(CellStyle.fromJson(st.toJson()), st);
      expect(st.copyWith(font: null).font, isNull);
      expect(st.copyWith(bold: true).font, 'LiberationSerif');
    });
  });

  group('Struktur und weitere Funktionen', () {
    test('Zeilen und Spalten einfügen/löschen passt Formeln an', () {
      final w = wb({'A1': '1', 'A2': '2', 'A3': '3', 'D1': '=SUMME(A1:A3)', 'D5': '=A3'});
      w.insertRows(0, 1, 1);
      expect(w.rawAt(0, 3, 0), '=SUMME(A1:A4)');
      expect(w.rawAt(0, 3, 5), '=A4');
      expect(w.valueAt(0, 3, 0), 6);
      w.deleteRows(0, 1, 1);
      expect(w.rawAt(0, 3, 0), '=SUMME(A1:A3)');
      expect(w.rawAt(0, 3, 4), '=A3');
      w.deleteRows(0, 2, 1); // A3 fällt weg
      expect(w.rawAt(0, 3, 0), '=SUMME(A1:A2)');
      expect(w.rawAt(0, 3, 3), '=#BEZUG!');
      expect(w.valueAt(0, 3, 0), 3);
      w.insertCols(0, 0, 2);
      expect(w.rawAt(0, 5, 0), '=SUMME(C1:C2)');
      expect(w.rawAt(0, 2, 0), '1');
      w.deleteCols(0, 0, 2);
      expect(w.rawAt(0, 3, 0), '=SUMME(A1:A2)');
    });

    test('Blattübergreifende Bezüge und Größen folgen', () {
      final w = Workbook();
      w.addSheet();
      w.setInput(0, 0, 1, '5');
      w.setInput(0, 0, 2, '7');
      w.setInput(1, 0, 0, '=SUMME(Tabelle1!A2:A3)');
      w.setRowHeight(0, 2, 50);
      w.insertRows(0, 0, 1);
      expect(w.rawAt(1, 0, 0), '=SUMME(Tabelle1!A3:A4)');
      expect(w.valueAt(1, 0, 0), 12);
      expect(w.sheets[0].rowHeights[3], 50);
    });

    Workbook data() => wb({
      'A1': '1', 'A2': '2', 'A3': '3', 'A4': '4',
      'B1': 'a', 'B2': 'b', 'B3': 'a', 'B4': 'b',
      'C1': '10', 'C2': '20', 'C3': '30', 'C4': '40',
      'D1': 'x', 'E1': 'y', 'F1': 'z', 'D2': '1', 'E2': '2', 'F2': '3',
    });

    Object? f(Workbook w, String formula) {
      w.setInput(0, 10, 10, formula);
      return w.valueAt(0, 10, 10);
    }

    test('Statistik und Rundung', () {
      final w = data();
      expect(f(w, '=STABW(A1:A4)'), closeTo(1.2909944, 1e-6));
      expect(f(w, '=VARIANZ(A1:A4)'), closeTo(1.6666667, 1e-6));
      expect(f(w, '=QUANTIL(A1:A4;0,5)'), 2.5);
      expect(f(w, '=MAXWENNS(C1:C4;B1:B4;"a")'), 30);
      expect(f(w, '=MINWENNS(C1:C4;B1:B4;"b")'), 20);
      expect(f(w, '=TEILERGEBNIS(9;A1:A4)'), 10);
      expect(f(w, '=ANZAHLLEEREZELLEN(D1:F4)'), 6);
      expect(f(w, '=OBERGRENZE(2,3;0,5)'), 2.5);
      expect(f(w, '=UNTERGRENZE(2,7;0,5)'), 2.5);
      expect(f(w, '=VRUNDEN(10;3)'), 9);
      expect(f(w, '=KÜRZEN(2,789;2)'), 2.78);
      expect(f(w, '=QUOTIENT(7;2)'), 3);
      expect(f(w, '=FAKULTÄT(5)'), 120);
      expect(f(w, '=GGT(12;18)'), 6);
      expect(f(w, '=KGV(4;6)'), 12);
      expect(f(w, '=SINUS(0)'), 0);
      expect(f(w, '=BOGENMASS(180)'), closeTo(3.14159265, 1e-6));
    });

    test('Bezug, Logik, Text', () {
      final w = data();
      expect(f(w, '=ZEILE(A5)'), 5);
      expect(f(w, '=SPALTE(C1)'), 3);
      expect(f(w, '=ZEILEN(A1:A4)'), 4);
      expect(f(w, '=XODER(1;1;1)'), true);
      expect(f(w, '=WENNNV(VERGLEICH(9;A1:A4;0);"n")'), 'n');
      expect(f(w, '=ISTNV(VERGLEICH(9;A1:A4;0))'), true);
      expect(f(w, '=IDENTISCH("a";"A")'), false);
      expect(f(w, '=GROSS2("hallo welt")'), 'Hallo Welt');
      expect(f(w, '=ERSETZEN("abcdef";2;3;"X")'), 'aXef');
      expect(f(w, '=ZEICHEN(65)'), 'A');
      expect(f(w, '=CODE("A")'), 65);
    });

    test('Zeit und Datum', () {
      final w = data();
      expect(f(w, '=STUNDE(0,75)'), 18);
      expect(f(w, '=MINUTE(0,75)'), 0);
      expect(f(w, '=ZEIT(6;30;0)'), closeTo(0.2708333, 1e-6));
      expect(f(w, '=KALENDERWOCHE(DATUM(2026;11;30);21)'), 49);
      expect(f(w, '=NETTOARBEITSTAGE(DATUM(2026;11;30);DATUM(2026;12;4))'), 5);
      expect(f(w, '=ARBEITSTAG(DATUM(2026;11;27);1)'), f(w, '=DATUM(2026;11;30)'));
      expect(f(w, '=DATEDIF(DATUM(2020;1;31);DATUM(2026;11;30);"Y")'), 6);
      expect(f(w, '=DATEDIF(DATUM(2020;1;31);DATUM(2026;11;30);"M")'), 81);
      expect(f(w, '=DATEDIF(DATUM(2020;1;31);DATUM(2026;11;30);"YM")'), 9);
    });
  });
}

void condTests() {
  CondRule rule(String type, {String op = '', List<String> args = const [], CondFmt? fmt, int c2 = 0, int r2 = 9, int rank = 10, bool percent = false}) =>
      CondRule(c1: 0, r1: 0, c2: c2, r2: r2, type: type, op: op, args: args, fmt: fmt ?? const CondFmt(fill: 0xFFFF0000), rank: rank, percent: percent);

  test('Bedingte Formatierung: Zellwert, Text, Formel', () {
    final w = wb({'A1': '3', 'A2': '8', 'A3': 'Offen', 'B1': 'x', 'B2': 'y', 'B3': 'x'});
    w.addCond(0, rule('cell', op: 'gt', args: ['5']));
    expect(w.condAt(0, 0, 0), isNull);
    expect(w.condAt(0, 0, 1)?.fill, 0xFFFF0000);
    w.sheets[0].condRules.clear();
    w.addCond(0, rule('text', op: 'begins', args: ['of']));
    expect(w.condAt(0, 0, 2)?.fill, 0xFFFF0000);
    expect(w.condAt(0, 0, 0), isNull);
    w.sheets[0].condRules.clear();
    // Formel relativ zur ersten Zelle: Zeile mit x in Spalte B einfärben
    w.addCond(0, rule('expr', args: [r'$B1="x"'], c2: 0, r2: 2));
    expect(w.condAt(0, 0, 0)?.fill, 0xFFFF0000);
    expect(w.condAt(0, 0, 1), isNull);
    expect(w.condAt(0, 0, 2)?.fill, 0xFFFF0000);
  });

  test('Bedingte Formatierung: Skala, Beste, Durchschnitt, Duplikate, leer', () {
    final w = wb({'A1': '0', 'A2': '5', 'A3': '10', 'A4': '5', 'A6': 'x'});
    w.addCond(0, CondRule(c1: 0, r1: 0, c2: 0, r2: 4, type: 'scale', colors: [0xFF000000, 0xFFFFFFFF], kinds: ['min', 'max'], vals: ['0', '0']));
    expect(w.condAt(0, 0, 0)?.fill, 0xFF000000);
    expect(w.condAt(0, 0, 2)?.fill, 0xFFFFFFFF);
    expect(w.condAt(0, 0, 1)?.fill, 0xFF808080);
    w.sheets[0].condRules.clear();
    w.addCond(0, rule('top', op: 'top', rank: 1, r2: 4));
    expect(w.condAt(0, 0, 2)?.fill, 0xFFFF0000);
    expect(w.condAt(0, 0, 1), isNull);
    w.sheets[0].condRules.clear();
    w.addCond(0, rule('avg', op: 'above', r2: 4));
    expect(w.condAt(0, 0, 2)?.fill, 0xFFFF0000);
    expect(w.condAt(0, 0, 0), isNull);
    w.sheets[0].condRules.clear();
    w.addCond(0, rule('dup', op: 'dup', r2: 4));
    expect(w.condAt(0, 0, 1)?.fill, 0xFFFF0000);
    expect(w.condAt(0, 0, 3)?.fill, 0xFFFF0000);
    expect(w.condAt(0, 0, 2), isNull);
    w.sheets[0].condRules.clear();
    w.addCond(0, rule('blank', op: 'blank', r2: 5));
    expect(w.condAt(0, 0, 4)?.fill, 0xFFFF0000);
    expect(w.condAt(0, 0, 5), isNull);
  });

  test('Bedingte Formatierung: Priorität, Einfügen, Speichern', () {
    final w = wb({'A1': '9', 'B1': '1'});
    w.addCond(0, rule('cell', op: 'gt', args: ['5'], fmt: const CondFmt(fill: 0xFF00FF00)));
    w.addCond(0, rule('cell', op: 'gt', args: ['1'], fmt: const CondFmt(fill: 0xFF0000FF, bold: true)));
    final f = w.condAt(0, 0, 0)!;
    expect(f.fill, 0xFF00FF00); // erste Regel gewinnt
    expect(f.bold, true); // Lücken kommen aus der zweiten
    w.setInput(0, 3, 0, '=A1*2');
    w.addCond(0, rule('expr', args: [r'A1>5'], c2: 0, r2: 0, fmt: const CondFmt(color: 0xFF123456)));
    w.insertRows(0, 0, 2);
    final moved = w.sheets[0].condRules.last;
    expect(moved.r1, 2);
    expect(moved.args.first, 'A3>5');
    final back = Workbook.fromJsonString(w.toJsonString());
    expect(back.sheets[0].condRules.length, 3);
    expect(back.condAt(0, 0, 2)?.fill, 0xFF00FF00);
  });
}

void chartTests() {
  test('Diagramm: Daten lesen, in Zeilen oder Spalten, Speichern, Einfügen', () {
    final w = wb({
      'A1': 'Monat', 'B1': 'Nord', 'C1': 'Süd',
      'A2': 'Jan', 'B2': '10', 'C2': '20',
      'A3': 'Feb', 'B3': '30', 'C3': '=B3+1',
    });
    final ch = SheetChart(type: 'column', c1: 0, r1: 0, c2: 2, r2: 2);
    final d = buildChartData(w, 0, ch);
    expect(d.cats, ['Jan', 'Feb']);
    expect(d.names, ['Nord', 'Süd']);
    expect(d.series, [[10, 30], [20, 31]]);
    ch.byRows = true;
    final r = buildChartData(w, 0, ch);
    expect(r.cats, ['Nord', 'Süd']);
    expect(r.names, ['Jan', 'Feb']);
    expect(r.series, [[10, 20], [30, 31]]);
    ch.byRows = false;
    ch.header = false;
    ch.labels = false;
    final plain = buildChartData(w, 0, ch);
    expect(plain.cats.length, 3);
    expect(plain.series.length, 3);
    w.addChart(0, ch);
    w.insertRows(0, 1, 2);
    expect(w.sheets[0].charts.single.r2, 4);
    final back = Workbook.fromJsonString(w.toJsonString());
    expect(back.sheets[0].charts.single.toJson(), w.sheets[0].charts.single.toJson());
    w.deleteRows(0, 0, 10);
    expect(w.sheets[0].charts, isEmpty);
  });
}

void pdfTests() {
  TestWidgetsFlutterBinding.ensureInitialized();
  int pages(List<int> bytes) => RegExp(r'/Type\s*/Page[^s]').allMatches(latin1.decode(bytes)).length;

  Workbook big() {
    final w = wb();
    for (var r = 0; r < 120; r++) {
      w.setInput(0, 0, r, 'Zeile ${r + 1}');
      w.setInput(0, 1, r, '${r * 3}');
      w.setInput(0, 2, r, '=B${r + 1}*2');
    }
    return w;
  }

  test('PDF: Zeilen- und Spaltenüberschriften', () async {
    final w = big();
    final now = DateTime(2026, 11, 30);
    final a = await SheetPdf.build(w, SheetPrintOptions(headings: true, fit: PrintFit.width), si: 0, now: now);
    expect(String.fromCharCodes(a.sublist(0, 5)), '%PDF-');
    expect(pages(a), greaterThan(0));
  });

  test('PDF: Seitenzahl nach Größe, Anpassung, Umbruch, Auswahl, Ausrichtung', () async {
    final w = big();
    final now = DateTime(2026, 11, 30);
    final full = await SheetPdf.build(w, SheetPrintOptions(), si: 0, now: now);
    expect(String.fromCharCodes(full.sublist(0, 5)), '%PDF-');
    final n = pages(full);
    expect(n, greaterThan(2));
    final one = await SheetPdf.build(w, SheetPrintOptions(fit: PrintFit.page), si: 0, now: now);
    expect(pages(one), 1);
    final wide = await SheetPdf.build(w, SheetPrintOptions(fit: PrintFit.width), si: 0, now: now);
    expect(pages(wide), lessThanOrEqualTo(n));
    w.toggleBreak(0, true, 10);
    final broken = await SheetPdf.build(w, SheetPrintOptions(fit: PrintFit.width), si: 0, now: now);
    expect(pages(broken), pages(wide) + 1);
    final sel = await SheetPdf.build(
      w,
      SheetPrintOptions(scope: PrintScope.selection),
      si: 0,
      selection: (c1: 0, r1: 0, c2: 2, r2: 4),
      now: now,
    );
    expect(pages(sel), 1);
    final land = await SheetPdf.build(w, SheetPrintOptions(landscape: true, scope: PrintScope.selection), si: 0, selection: (c1: 0, r1: 0, c2: 2, r2: 4), now: now);
    expect(latin1.decode(land), contains('841.8'));
  });

  test('PDF: Seitenaufteilung', () {
    final g = SheetPdf.groups(0, 9, (_) => 100, 250, {});
    expect(g, [(0, 1), (2, 3), (4, 5), (6, 7), (8, 9)]);
    expect(SheetPdf.groups(0, 9, (_) => 100, 250, {3}), [(0, 1), (2, 2), (3, 4), (5, 6), (7, 8), (9, 9)]);
    expect(SheetPdf.groups(0, 0, (_) => 999, 250, {}), [(0, 0)]);
  });

  test('PDF: Rahmen, Verbindung, Farben, bedingte Formatierung, Diagramm, leeres Blatt', () async {
    final w = wb({'A1': 'Titel', 'A2': '5', 'B2': '7'});
    w.setStyle(0, 0, 0, const CellStyle(border: 0xFF, fill: 0xFFFFEE00, bold: true, size: 16));
    w.merge(0, 0, 0, 2, 0);
    w.addCond(0, CondRule(c1: 0, r1: 1, c2: 1, r2: 1, type: 'cell', op: 'gt', args: ['6'], fmt: const CondFmt(fill: 0xFFFF0000)));
    w.addChart(0, SheetChart(type: 'pie', c1: 0, r1: 1, c2: 1, r2: 1, header: false, labels: false, byRows: true));
    final bytes = await SheetPdf.build(w, SheetPrintOptions(gridlines: true, header: 'Test|{Blatt}|{Datum}'), si: 0, now: DateTime(2026, 11, 30));
    expect(pages(bytes), greaterThanOrEqualTo(1));
    final empty = await SheetPdf.build(Workbook(), SheetPrintOptions(), si: 0);
    expect(pages(empty), 1);
  });
}

void namesProtectionFormulaTests() {
  group('Benannte Bereiche', () {
    test('Namen in Formeln, Ungültiges, Umbenennen beim Einfügen von Zeilen', () {
      final w = wb({'A1': '1', 'A2': '2', 'A3': '3', 'B1': '=SUMME(Umsatz)', 'B2': '=MAX(Umsatz)'});
      expect(w.setName('Umsatz', w.refText(0, 0, 0, 0, 2)), isTrue);
      expect(w.names['Umsatz'], 'Tabelle1!\$A\$1:\$A\$3');
      expect(d(w, 'B1'), '6');
      expect(w.setName('A1', 'Tabelle1!\$A\$1'), isFalse);
      expect(w.setName('1x', 'Tabelle1!\$A\$1'), isFalse);
      expect(w.setName('WAHR', 'Tabelle1!\$A\$1'), isFalse);
      expect(w.setName('mit Leerzeichen', 'Tabelle1!\$A\$1'), isFalse);
      w.setInput(0, 2, 0, '=summe(umsatz)');
      expect(d(w, 'C1'), '6');
      w.insertRows(0, 0, 1);
      expect(w.names['Umsatz'], 'Tabelle1!\$A\$2:\$A\$4');
      expect(d(w, 'B2'), '6');
      expect(d(w, 'B3'), '3');
      final w2 = Workbook.fromJsonString(w.toJsonString());
      expect(w2.names, w.names);
      expect(d(w2, 'B2'), '6');
      w.removeName('UMSATZ');
      expect(d(w, 'B2'), '#NAME?');
    });
  });

  group('Blattschutz', () {
    test('Gesperrte Zellen bleiben, entsperrte sind änderbar', () {
      final w = wb({'A1': '1', 'A2': '2'});
      w.restyle(0, 0, 1, 0, 1, (s) => s.copyWith(unlocked: true));
      w.sheets[0].protected = true;
      w.setInput(0, 0, 0, '99');
      w.setInput(0, 0, 1, '77');
      expect(w.rawAt(0, 0, 0), '1');
      expect(w.rawAt(0, 0, 1), '77');
      w.clearRange(0, 0, 0, 0, 1);
      expect(w.rawAt(0, 0, 0), '1');
      expect(w.rawAt(0, 0, 1), '77');
      expect(w.merge(0, 0, 0, 1, 0), isFalse);
      expect(w.insertRows(0, 0, 1), isFalse);
      expect(w.sortRange(0, 0, 0, 0, 1, 0, asc: false, header: false), isFalse);
      w.sheets[0].protected = false;
      w.setInput(0, 0, 0, '5');
      expect(w.rawAt(0, 0, 0), '5');
      final w2 = Workbook.fromJsonString(w.toJsonString());
      expect(w2.styleAt(0, 0, 1).unlocked, isTrue);
    });

    test('Excel-Rundlauf: Schutz, entsperrte Zellen, Namen, Fixierung, Filter, ausgeblendete Zeilen', () {
      final w = wb({'A1': 'Kopf', 'A2': '3', 'A3': '4', 'B1': '=SUMME(Werte)'});
      w.setName('Werte', w.refText(0, 0, 1, 0, 2));
      w.restyle(0, 0, 2, 0, 2, (s) => s.copyWith(unlocked: true));
      final sh = w.sheets[0];
      sh.freezeRows = 1;
      sh.freezeCols = 1;
      sh.hiddenRows.add(5);
      sh.filter = SheetFilter(0, 0, 0, 2)..hide[0] = {'3'};
      sh.protected = true;
      final x = XlsxImport.parse(XlsxExport.build(w)).workbook;
      final xs = x.sheets[0];
      expect(xs.protected, isTrue);
      expect(xs.freezeRows, 1);
      expect(xs.freezeCols, 1);
      expect(xs.filter, isNotNull);
      expect((xs.filter!.c1, xs.filter!.r1, xs.filter!.c2, xs.filter!.r2), (0, 0, 0, 2));
      expect(x.hiddenRowSet(0).containsAll({1, 5}), isTrue);
      expect(x.styleAt(0, 0, 2).unlocked, isTrue);
      expect(x.styleAt(0, 0, 1).unlocked, isFalse);
      expect(x.names['Werte'], 'Tabelle1!\$A\$2:\$A\$3');
      expect(x.rawAt(0, 1, 0), '=SUMME(Werte)');
    });
  });

  group('Kennwort und xlfn', () {
    test('Hash entspricht den bekannten Excel-Werten', () {
      expect(Workbook.passwordHash('password'), '83AF');
      expect(Workbook.passwordHash('test'), 'CBEB');
    });
    test('Rundlauf mit Kennwort und neueren Funktionen', () {
      final w = wb({'A1': '=ISOKALENDERWOCHE(DATUM(2027;1;1))', 'A2': '=BASIS(255;16)', 'A3': '=SUMME(1;2)'});
      final sh = w.sheets[0];
      sh.protected = true;
      sh.protectHash = Workbook.passwordHash('geheim');
      final bytes = XlsxExport.build(w);
      final x = XlsxImport.parse(bytes).workbook;
      expect(x.sheets[0].protectHash, Workbook.passwordHash('geheim'));
      expect(x.sheets[0].checkPassword('geheim'), isTrue);
      expect(x.sheets[0].checkPassword('falsch'), isFalse);
      expect(x.rawAt(0, 0, 0), '=ISOKALENDERWOCHE(DATUM(2027;1;1))');
      expect(x.displayAt(0, 0, 0), '53');
      expect(x.rawAt(0, 0, 1), '=BASIS(255;16)');
      // JSON-Rundlauf
      final j = Workbook.fromJsonString(w.toJsonString());
      expect(j.sheets[0].protectHash, sh.protectHash);
    });
  });

  group('Funktionen Batch 4', () {
    Workbook data() => wb({
      'A1': '1', 'A2': '2', 'A3': '3', 'A4': '4', 'A5': '5',
      'B1': '2', 'B2': '4', 'B3': '6', 'B4': '8',
    });
    String f(Workbook w, String formula) {
      w.setInput(0, 10, 0, formula);
      return d(w, 'K1');
    }

    test('Bit-, Vergleichs- und Paarfunktionen (Stapel 5)', () {
      final w = data();
      expect(f(w, '=BITUND(12;10)'), '8');
      expect(f(w, '=BITODER(12;10)'), '14');
      expect(f(w, '=BITXODER(12;10)'), '6');
      expect(f(w, '=BITLVERSCHIEB(1;4)'), '16');
      expect(f(w, '=BITRVERSCHIEB(16;2)'), '4');
      expect(f(w, '=BITUND(-1;2)'), '#ZAHL!');
      expect(f(w, '=DELTA(5;5)'), '1');
      expect(f(w, '=DELTA(5;4)'), '0');
      expect(f(w, '=GGANZZAHL(3;2)'), '1');
      expect(f(w, '=GGANZZAHL(1;2)'), '0');
      expect(f(w, '=SUMMEX2MY2(B1:B4;A1:A4)'), '90');
      expect(f(w, '=SUMMEX2PY2(B1:B4;A1:A4)'), '150');
      expect(f(w, '=SUMMEXMY2(B1:B4;A1:A4)'), '30');
      expect(f(w, '=PEARSON(B1:B4;A1:A4)'), '1');
      expect(f(w, '=POLYNOMIAL(2;3;4)'), '1260');
      expect(f(w, '=KOMBINATIONEN2(4;3)'), '20');
      f(w, '=STANDARDISIERUNG(42;40;1,5)');
      expect(v(w, 'K1') as double, closeTo(1.33333, 1e-4));
      f(w, '=FISHER(0,75)');
      expect(v(w, 'K1') as double, closeTo(0.97296, 1e-4));
      f(w, '=FISHERINV(0,97296)');
      expect(v(w, 'K1') as double, closeTo(0.75, 1e-4));
      expect(f(w, '=FISHER(1)'), '#ZAHL!');
    });

    test('Statistik', () {
      final w = data();
      expect(f(w, '=QUARTILE(A1:A5;1)'), '2');
      expect(f(w, '=QUARTILE(A1:A5;3)'), '4');
      expect(f(w, '=BESTIMMTHEITSMASS(B1:B4;A1:A4)'), '1');
      expect(f(w, '=KOVAR(B1:B4;A1:A4)'), '2,5');
      expect(f(w, '=STFEHLERYX(B1:B4;A1:A4)'), '0');
      expect(f(w, '=SCHIEFE(A1:A5)'), '0');
      w.setInput(0, 0, 4, '10');
      f(w, '=SCHIEFE(A1:A5)');
      expect(v(w, 'K1') as double, closeTo(1.69706, 1e-4));
      f(w, '=KURT(A1:A5)');
      expect(v(w, 'K1') as double, closeTo(3.152, 1e-3));
    });

    test('Mathe und Zahlensysteme', () {
      final w = data();
      expect(f(w, '=ZWEIFAKULTÄT(7)'), '105');
      expect(f(w, '=ZWEIFAKULTÄT(8)'), '384');
      expect(f(w, '=SINUSHYP(0)'), '0');
      expect(f(w, '=KOSINUSHYP(0)'), '1');
      expect(f(w, '=TANGENSHYP(0)'), '0');
      f(w, '=ARCTAN2(1;1)');
      expect(v(w, 'K1') as double, closeTo(0.7853981634, 1e-9));
      expect(f(w, '=RÖMISCH(1994)'), 'MCMXCIV');
      expect(f(w, '=ARABISCH("MCMXCIV")'), '1994');
      expect(f(w, '=ARABISCH("ABC")'), '#WERT!');
      expect(f(w, '=BASIS(255;16)'), 'FF');
      expect(f(w, '=BASIS(5;2;8)'), '00000101');
      expect(f(w, '=DEZIMAL("FF";16)'), '255');
      expect(f(w, '=BININDEZ("1010")'), '10');
      expect(f(w, '=DEZINBIN(10)'), '1010');
      expect(f(w, '=DEZINBIN(-1)'), '1111111111');
      expect(f(w, '=DEZINHEX(255)'), 'FF');
      expect(f(w, '=DEZINHEX(255;4)'), '00FF');
      expect(f(w, '=HEXINDEZ("FF")'), '255');
      expect(f(w, '=HEXINDEZ("FFFFFFFFFF")'), '-1');
      expect(f(w, '=FEST(1234,567;2)'), '1.234,57');
      expect(f(w, '=FEST(1234,567;1;WAHR)'), '1234,6');
      expect(f(w, '=UNICODE("A")'), '65');
      expect(f(w, '=UNIZEICHEN(66)'), 'B');
    });

    test('Datum, Zeit, Finanzen', () {
      final w = data();
      expect(f(w, '=ISOKALENDERWOCHE(DATUM(2026;1;1))'), '1');
      expect(f(w, '=ISOKALENDERWOCHE(DATUM(2027;1;1))'), '53');
      expect(f(w, '=TAGE360(DATUM(2026;1;31);DATUM(2026;3;1))'), '31');
      expect(f(w, '=TAGE360(DATUM(2026;2;28);DATUM(2026;3;31))'), '30');
      expect(f(w, '=BRTEILJAHRE(DATUM(2026;1;1);DATUM(2026;7;1))'), '0,5');
      f(w, '=BRTEILJAHRE(DATUM(2026;1;1);DATUM(2026;7;1);1)');
      expect(v(w, 'K1') as double, closeTo(181 / 365, 1e-9));
      expect(f(w, '=ZEITWERT("12:00")'), '0,5');
      f(w, '=ZEITWERT("06:30:00")');
      expect(v(w, 'K1') as double, closeTo(0.2708333333, 1e-9));
      f(w, '=EFFEKTIV(0,12;12)');
      expect(v(w, 'K1') as double, closeTo(0.12682503, 1e-8));
      f(w, '=NOMINALZINS(EFFEKTIV(0,12;12);12)');
      expect(v(w, 'K1') as double, closeTo(0.12, 1e-9));
      w.setInput(0, 6, 0, '0,1');
      w.setInput(0, 6, 1, '0,05');
      w.setInput(0, 6, 2, '0,02');
      f(w, '=ZW2(1000;G1:G3)');
      expect(v(w, 'K1') as double, closeTo(1178.1, 1e-9));
    });

    test('Fehler, Bezüge und Text', () {
      final w = data();
      expect(f(w, '=NV()'), '#NV');
      expect(f(w, '=ISTFEHL(1/0)'), 'WAHR');
      expect(f(w, '=ISTFEHL(NV())'), 'FALSCH');
      expect(f(w, '=INDIREKT("A3")'), '3');
      expect(f(w, '=SUMME(INDIREKT("A1:A3"))'), '6');
      expect(f(w, '=INDIREKT("Quatsch(")'), '#BEZUG!');
      expect(f(w, '=BEREICH.VERSCHIEBEN(A1;2;1)'), '6');
      expect(f(w, '=SUMME(BEREICH.VERSCHIEBEN(A1;0;0;3;1))'), '6');
      expect(f(w, '=BEREICH.VERSCHIEBEN(A1;-1;0)'), '#BEZUG!');
      expect(f(w, '=ADRESSE(3;2)'), r'$B$3');
      expect(f(w, '=ADRESSE(3;2;4)'), 'B3');
      expect(f(w, '=ADRESSE(1;1;2;WAHR;"Tabelle 2")'), "'Tabelle 2'!A\$1");
      w.setInput(0, 7, 0, '1');
      w.setInput(0, 7, 1, '4');
      w.setInput(0, 7, 2, '7');
      w.setInput(0, 8, 0, '10');
      w.setInput(0, 8, 1, '20');
      w.setInput(0, 8, 2, '30');
      expect(f(w, '=VERWEIS(5;H1:H3;I1:I3)'), '20');
      expect(f(w, '=VERWEIS(0;H1:H3;I1:I3)'), '#NV');
      expect(f(w, '=TEXTVOR("a-b-c";"-")'), 'a');
      expect(f(w, '=TEXTVOR("a-b-c";"-";2)'), 'a-b');
      expect(f(w, '=TEXTNACH("a-b-c";"-")'), 'b-c');
      expect(f(w, '=TEXTNACH("a-b-c";"-";-1)'), 'c');
      expect(f(w, '=TEXTNACH("abc";"-")'), '#NV');
    });
  });
}

void sortFilterTests() {
  group('Funktionen Batch 5', () {
    String f(String formula) {
      final w = wb({'A1': '1'});
      w.setInput(0, 10, 0, formula);
      return d(w, 'K1');
    }

    double num(String formula) => double.parse(f(formula).replaceAll(',', '.'));

    test('TEXTTEILEN läuft in Nachbarzellen über', () {
    final w = wb({'A1': 'a,b;c,d,e;f', 'B3': '=TEXTTEILEN(A1;",";";")'});
    // 2 Zeilen: [a,b] und [c,d,e] und [f] -> 3 Zeilen, 3 Spalten, Rest #NV
    expect(d(w, 'B3'), 'a');
    expect(d(w, 'C3'), 'b');
    expect(d(w, 'D3'), '#NV');
    expect(d(w, 'B4'), 'c');
    expect(d(w, 'D4'), 'e');
    expect(d(w, 'B5'), 'f');
    expect(d(w, 'C5'), '#NV');
    // Überlaufbereich lässt sich in anderen Formeln lesen
    w.setInput(0, 6, 0, '=ANZAHL2(B3:D5)');
    expect(d(w, 'G1'), '9');
    // Blockade: belegte Zelle im Weg -> #ÜBERLAUF!
    w.setInput(0, 2, 2, 'x');
    expect(d(w, 'B3'), '#ÜBERLAUF!');
    expect(d(w, 'B4'), '');
    w.setInput(0, 2, 2, '');
    expect(d(w, 'B3'), 'a');
    // Einzelner Treffer bleibt ein Skalar; leere Teile ignorieren
    expect(d(wb({'A1': '=TEXTTEILEN("x";",")'}), 'A1'), 'x');
    final w2 = wb({'A1': '=TEXTTEILEN("a,,b";",";;WAHR)'});
    expect(d(w2, 'B1'), 'b');
    expect(d(w2, 'C1'), '');
    expect(d(wb({'A1': '=TEXTTEILEN("a1B2c";"b";;;1)'}), 'B1'), '2c');
  });

  test('Hyperbel-Umkehr, Kotangens/Sekans/Kosekans', () {
      expect(f('=ARCCOSHYP(1)'), '0');
      expect(f('=ARCCOSHYP(0,5)'), '#ZAHL!');
      expect(f('=ARCSINHYP(0)'), '0');
      expect(num('=ARCSINHYP(1)'), closeTo(0.881373587, 1e-8));
      expect(num('=ARCSINHYP(-1)'), closeTo(-0.881373587, 1e-8));
      expect(f('=ARCTANHYP(0)'), '0');
      expect(f('=ARCTANHYP(1)'), '#ZAHL!');
      expect(num('=ARCTANHYP(0,5)'), closeTo(0.549306144, 1e-8));
      expect(num('=KOTANGENS(PI()/4)'), closeTo(1, 1e-9));
      expect(num('=COSEC(PI()/2)'), closeTo(1, 1e-9));
      expect(f('=SEKANS(0)'), '1');
      expect(f('=COSEC(0)'), '#DIV/0!');
    });

    test('Zinsfunktionen: ZSATZINVEST, ZZR2, ISPMT, KUMZINSZ, KUMKAPITAL', () {
      expect(num('=ZSATZINVEST(2;100;121)'), closeTo(0.1, 1e-9));
      expect(f('=ZSATZINVEST(0;100;121)'), '#ZAHL!');
      expect(num('=ZZR2(0,1;100;121)'), closeTo(2, 1e-9));
      expect(f('=ZZR2(0;100;121)'), '#ZAHL!');
      expect(num('=ISPMT(0,1;1;4;4000)'), closeTo(-300, 1e-9));
      // Beispiel aus der Excel-Hilfe: 125.000 € über 30 Jahre, 9 %, Monate 13–24.
      expect(num('=KUMZINSZ(0,09/12;360;125000;13;24;0)'), closeTo(-11135.23, 0.01));
      expect(num('=KUMKAPITAL(0,09/12;360;125000;13;24;0)'), closeTo(-934.1071, 0.01));
      expect(f('=KUMZINSZ(0,09/12;360;125000;13;24;1)'), '#ZAHL!');
    });

    test('ZAHLENWERT', () {
      expect(f('=ZAHLENWERT("1.234,5")'), '1234,5');
      expect(f('=ZAHLENWERT("3%")'), '0,03');
      expect(f('=ZAHLENWERT("2.500";",";".")'), '2500');
      expect(f('=ZAHLENWERT("2,500.5";".";",")'), '2500,5');
      expect(f('=ZAHLENWERT("abc")'), '#WERT!');
      expect(f('=ZAHLENWERT("")'), '0');
    });
  });

  group('Sortieren, Filtern, Fixieren', () {
    Workbook data() => wb({
      'A1': 'Name', 'B1': 'Wert', 'C1': 'Doppelt',
      'A2': 'Zoe', 'B2': '30', 'C2': '=B2*2',
      'A3': 'Änne', 'B3': '5', 'C3': '=B3*2',
      'A4': 'Bert', 'B4': '12', 'C4': '=B4*2',
      'A5': '', 'B5': '1', 'C5': '=B5*2',
    });

    test('Sortieren nach Text, Formeln wandern mit, Leeres unten', () {
      final w = data();
      expect(w.sortRange(0, 0, 0, 2, 4, 0, asc: true), isTrue);
      expect([for (var r = 1; r <= 4; r++) w.displayAt(0, 0, r)], ['Änne', 'Bert', 'Zoe', '']);
      expect(w.rawAt(0, 2, 1), '=B2*2');
      expect(d(w, 'C2'), '10');
      expect(d(w, 'C4'), '60');
      expect(d(w, 'A1'), 'Name');
    });

    test('Sortieren absteigend nach Zahl', () {
      final w = data();
      w.sortRange(0, 0, 0, 2, 4, 1, asc: false);
      expect([for (var r = 1; r <= 4; r++) w.displayAt(0, 1, r)], ['30', '12', '5', '1']);
    });

    test('Sortieren verweigert verbundene Zellen', () {
      final w = data();
      w.merge(0, 0, 1, 1, 1);
      expect(w.sortRange(0, 0, 0, 2, 4, 0, asc: true), isFalse);
    });

    test('Filter blendet Zeilen aus, JSON-Rundlauf', () {
      final w = data();
      final sh = w.sheets[0];
      sh.filter = SheetFilter(0, 0, 2, 4)..hide[0] = {'Zoe'};
      expect(w.hiddenRowSet(0), {1});
      sh.hiddenRows.add(3);
      w.chartChanged();
      expect(w.hiddenRowSet(0), {1, 3});
      sh.freezeRows = 1;
      sh.freezeCols = 2;
      final w2 = Workbook.fromJsonString(w.toJsonString());
      expect(w2.sheets[0].freezeRows, 1);
      expect(w2.sheets[0].freezeCols, 2);
      expect(w2.sheets[0].filter!.hide[0], {'Zoe'});
      expect(w2.hiddenRowSet(0), {1, 3});
    });

    test('Zeilen einfügen verschiebt Filter und ausgeblendete Zeilen', () {
      final w = data();
      final sh = w.sheets[0];
      sh.filter = SheetFilter(0, 0, 2, 4)..hide[0] = {'Zoe'};
      sh.hiddenRows.add(3);
      w.insertRows(0, 0, 1);
      expect(sh.filter!.r1, 1);
      expect(sh.filter!.r2, 5);
      expect(w.hiddenRowSet(0), {2, 4});
    });

    test('Bereich um Zelle erkennen', () {
      final w = data();
      final r = w.sheets[0].currentRegion(1, 2);
      expect((r.c1, r.r1, r.c2, r.r2), (0, 0, 2, 4));
    });

    test('Geometrie: ausgeblendete Zeilen haben Höhe 0, Fixierung liefert Maße', () {
      final w = data();
      final sh = w.sheets[0];
      sh.hiddenRows.add(2);
      sh.freezeRows = 2;
      sh.freezeCols = 1;
      final g = GridGeom(w, 0, 10, 10, 1.0);
      expect(g.rowH(2), 0);
      expect(g.rowH(1), GridGeom.defRowH);
      expect(g.fh, g.rowH(0) + g.rowH(1));
      expect(g.fw, GridGeom.defColW);
      expect(g.rowAt(g.rowPos[2] + 1), 3);
    });
  });
}

void seriesTests() {
  group('Reihen fortsetzen', () {
    test('Monate, Wochentage, Quartale', () {
      expect(continueSeries(['Januar', 'Februar'], 2), ['März', 'April']);
      expect(continueSeries(['November'], 3), ['Dezember', 'Januar', 'Februar']);
      expect(continueSeries(['Mo'], 2), ['Di', 'Mi']);
      expect(continueSeries(['Montag', 'Mittwoch'], 2), ['Freitag', 'Sonntag']);
      expect(continueSeries(['JAN'], 1), ['FEB']);
      expect(continueSeries(['Q3'], 2), ['Q4', 'Q1']);
    });
    test('Zahlen', () {
      expect(continueSeries(['1', '2'], 3), ['3', '4', '5']);
      expect(continueSeries(['10', '20'], 2), ['30', '40']);
      expect(continueSeries(['5'], 2), ['6', '7']);
      expect(continueSeries(['1,5', '2'], 2), ['2,5', '3']);
    });
    test('Daten', () {
      expect(continueSeries(['30.11.2026', '01.12.2026'], 2), ['02.12.2026', '03.12.2026']);
      expect(continueSeries(['31.01.2026', '28.02.2026'], 2), ['31.03.2026', '30.04.2026']);
    });
    test('Text mit Zahl und Formeln', () {
      expect(continueSeries(['Woche 1'], 2), ['Woche 2', 'Woche 3']);
      expect(continueSeries(['Nr. 007', 'Nr. 008'], 2), ['Nr. 009', 'Nr. 010']);
      expect(continueSeries(['Apfel', 'Birne'], 3), ['Apfel', 'Birne', 'Apfel']);
      expect(
        continueSeries(['=A1'], 2, shift: (raw, st) => '$raw+$st'),
        ['=A1+1', '=A1+2'],
      );
    });
  });
}

void moreFunctionTests() {
  test('Funktionen Batch 3: Statistik, Regression, Zahlen, Text, Finanzen', () {
    final w = wb({
      'A1': '1', 'A2': '2', 'A3': '3', 'A4': '4',
      'B1': '2', 'B2': '4', 'B3': '6', 'B4': '8',
      'C1': '-100', 'C2': '60', 'C3': '60', 'C4': '60',
    });
    String d(String f) {
      w.setInput(0, 5, 0, f);
      return w.displayAt(0, 5, 0);
    }

    expect(d('=SUMQUADRAT(A1:A4)'), '30');
    expect(d('=GEOMITTEL(1;4;16)'), '4');
    expect(d('=HARMITTEL(1;2;4)'), '1,714285714');
    expect(d('=MITTELABW(A1:A4)'), '1');
    expect(d('=SUMQUADABW(A1:A4)'), '5');
    expect(d('=KORREL(A1:A4;B1:B4)'), '1');
    expect(d('=STEIGUNG(B1:B4;A1:A4)'), '2');
    expect(d('=ACHSENABSCHNITT(B1:B4;A1:A4)'), '0');
    expect(d('=SCHÄTZER(5;B1:B4;A1:A4)'), '10');
    expect(d('=GERADE(3)'), '4');
    expect(d('=UNGERADE(4)'), '5');
    expect(d('=GERADE(-1)'), '-2');
    expect(d('=KOMBINATIONEN(5;2)'), '10');
    expect(d('=VARIATIONEN(5;2)'), '20');
    expect(d('=LOG10(1000)'), '3');
    expect(d('=ISTLOGISCH(WAHR)'), 'WAHR');
    expect(d('=ISTKTEXT(5)'), 'WAHR');
    expect(d('=N("x")'), '0');
    expect(d('=T("abc")'), 'abc');
    expect(d('=ERSTERWERT(2;1;"eins";2;"zwei";"viele")'), 'zwei');
    expect(d('=ERSTERWERT(9;1;"eins";"viele")'), 'viele');
    expect(d('=LIA(1000;100;9)'), '100');
    expect(d('=MODALWERT(1;2;2;3)'), '2');
    final irr = double.parse(d('=IKV(C1:C4)').replaceAll(',', '.'));
    expect(irr, closeTo(0.3, 0.2));
    expect(irr, greaterThan(0));
    expect(d('=SUMQUADRAT(A1:A4)'), '30');
  });

  test('DATWERT versteht ISO-Datum; TEXT-Formatcodes werden beim xlsx-Import lokalisiert', () {
    final w = wb({'A1': '=DATWERT("2024-03-15")', 'A2': '=DATWERT("2024-02-30")'});
    expect(v(w, 'A1'), 45366.0);
    expect(d(w, 'A2'), '#WERT!');
    final n = swapTextFormatSeparators(FormulaParser.parse('TEXT(1234.5,"#,##0.00")', english: true));
    expect(formulaText(n), 'TEXT(1234,5;"#.##0,00")');
    final dt = swapTextFormatSeparators(FormulaParser.parse('TEXT(A1,"dd.mm.yyyy")', english: true));
    expect(formulaText(dt), 'TEXT(A1;"dd.mm.yyyy")');
    // Hin und zurück ergibt wieder das Original.
    expect(formulaText(swapTextFormatSeparators(n), english: true), 'TEXT(1234.5,"#,##0.00")');
  });

  test('Einpassen zählt nur Sichtbares, nicht leere weiße Zellen', () {
    final w = Workbook();
    w.setRaw(0, 1, 1, 'Titel');
    w.setRaw(0, 3, 4, '12');
    // Unsichtbar: weiß gefüllt und eine Formel ohne Ergebnis.
    w.setStyle(0, 9, 60, const CellStyle(fill: 0xFFFFFFFF));
    w.setRaw(0, 0, 80, '=""');
    expect(SheetPdf.visibleBounds(w, 0), (c1: 1, r1: 1, c2: 3, r2: 4));
    // Eine gelbe Zelle sieht man.
    w.setStyle(0, 5, 6, const CellStyle(fill: 0xFFFFFF00));
    expect(SheetPdf.visibleBounds(w, 0), (c1: 1, r1: 1, c2: 5, r2: 6));
    expect(SheetPdf.visibleBounds(Workbook(), 0), isNull);
  });

  testWidgets('Streu-, Netz- und Wasserfalldiagramm: zeichnen und über Excel erhalten', (tester) async {
    final w = Workbook();
    final rows = [['x', 'Wert'], ['1', '5'], ['2', '-3'], ['4', '8']];
    for (var r = 0; r < rows.length; r++) {
      for (var c = 0; c < 2; c++) {
        w.setInput(0, c, r, rows[r][c]);
      }
    }
    for (final type in ['scatter', 'radar', 'waterfall']) {
      final ch = SheetChart(type: type, c1: 0, r1: 0, c2: 1, r2: 3);
      final data = buildChartData(w, 0, ch);
      expect(data.xs, [1.0, 2.0, 4.0]);
      final recorder = PictureRecorder();
      paintChart(Canvas(recorder), const Size(360, 240), ch, data, bg: const Color(0xFFFFFFFF), fg: const Color(0xFF000000), gridColor: const Color(0xFFCCCCCC));
      recorder.endRecording().dispose();
      w.sheets[0].charts
        ..clear()
        ..add(ch);
      final back = XlsxImport.parse(XlsxExport.build(w)).workbook;
      expect(back.sheets[0].charts.single.type, type);
    }
  });
}
