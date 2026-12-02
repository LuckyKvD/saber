import 'package:flutter_test/flutter_test.dart';
import 'package:saber/data/sheet/sheet_finance.dart';
import 'package:saber/data/sheet/sheet_format.dart';
import 'package:saber/data/sheet/sheet_model.dart';

double d(int y, int m, int day) => dateToSerial(DateTime.utc(y, m, day));

void main() {
  // Erwartungswerte: Beispiele der Excel-Hilfe.
  test('Anleihen: Kurs, Rendite, Duration', () {
    final p = sheetFin('PRICE', [d(2008, 2, 15), d(2017, 11, 15), 0.0575, 0.065, 100, 2, 0]);
    expect(p, closeTo(94.63436162, 1e-6));
    final y = sheetFin('YIELD', [d(2008, 2, 15), d(2016, 11, 15), 0.0575, 95.04287, 100, 2, 0]);
    expect(y, closeTo(0.065, 1e-6));
    final du = sheetFin('DURATION', [d(2008, 1, 1), d(2016, 1, 1), 0.08, 0.09, 2, 1]);
    expect(du, closeTo(5.993775, 1e-6));
    final md = sheetFin('MDURATION', [d(2008, 1, 1), d(2016, 1, 1), 0.08, 0.09, 2, 1]);
    expect(md, closeTo(5.735669, 1e-6));
  });

  test('Anleihen mit unregelmäßiger Periode (Excel-Hilfe)', () {
    final fp = sheetFin('ODDFPRICE', [d(2008, 11, 11), d(2021, 3, 1), d(2008, 10, 15), d(2009, 3, 1), 0.0785, 0.0625, 100, 2, 1]);
    expect(fp, closeTo(113.597717, 1e-5));
    final fy = sheetFin('ODDFYIELD', [d(2008, 11, 11), d(2021, 3, 1), d(2008, 10, 15), d(2009, 3, 1), 0.0575, 84.5, 100, 2, 0]);
    expect(fy, closeTo(0.0772455, 1e-6));
    final lp = sheetFin('ODDLPRICE', [d(2008, 2, 7), d(2008, 6, 15), d(2007, 10, 15), 0.0375, 0.0405, 100, 2, 0]);
    expect(lp, closeTo(99.87829, 1e-5));
    final ly = sheetFin('ODDLYIELD', [d(2008, 4, 20), d(2008, 6, 15), d(2007, 12, 24), 0.0375, 99.875, 100, 2, 0]);
    expect(ly, closeTo(0.0451923, 1e-6));
    // Ungültige Reihenfolge der Daten -> NaN (#ZAHL!)
    expect(sheetFin('ODDFPRICE', [d(2009, 4, 1), d(2021, 3, 1), d(2008, 10, 15), d(2009, 3, 1), 0.05, 0.05, 100, 2, 0]).isNaN, isTrue);
  });

  test('Zinstermine', () {
    final s = d(2007, 1, 25), m = d(2008, 11, 15);
    expect(sheetFin('COUPNUM', [s, m, 2, 1]), 4);
    expect(sheetFin('COUPDAYBS', [s, m, 2, 1]), 71);
    expect(sheetFin('COUPDAYS', [s, m, 2, 1]), 181);
    expect(sheetFin('COUPDAYSNC', [s, m, 2, 1]), 110);
    expect(sheetFin('COUPPCD', [s, m, 2, 1]), d(2006, 11, 15));
    expect(sheetFin('COUPNCD', [s, m, 2, 1]), d(2007, 5, 15));
  });

  test('Diskont- und Fälligkeitspapiere', () {
    expect(sheetFin('PRICEDISC', [d(2008, 2, 16), d(2008, 3, 1), 0.0525, 100, 2]), closeTo(99.79583, 1e-4));
    expect(sheetFin('DISC', [d(2007, 1, 25), d(2007, 6, 15), 97.975, 100, 1]), closeTo(0.05242, 1e-5));
    expect(sheetFin('INTRATE', [d(2008, 2, 15), d(2008, 5, 15), 1000000, 1014420, 2]), closeTo(0.05768, 1e-5));
    expect(sheetFin('RECEIVED', [d(2008, 2, 15), d(2008, 5, 15), 1000000, 0.0575, 2]), closeTo(1014584.654, 1e-2));
    expect(sheetFin('YIELDDISC', [d(2008, 2, 16), d(2008, 3, 1), 99.795, 100, 2]), closeTo(0.052823, 1e-5));
    expect(sheetFin('PRICEMAT', [d(2008, 2, 15), d(2008, 4, 13), d(2007, 11, 11), 0.061, 0.061, 0]), closeTo(99.98449888, 1e-6));
    expect(sheetFin('YIELDMAT', [d(2008, 3, 15), d(2008, 11, 3), d(2007, 11, 8), 0.0625, 100.0123, 0]), closeTo(0.060954, 1e-5));
    expect(sheetFin('ACCRINTM', [d(2008, 4, 1), d(2008, 6, 15), 0.1, 1000, 3]), closeTo(20.54794521, 1e-6));
    expect(sheetFin('ACCRINT', [d(2008, 3, 1), d(2008, 8, 31), d(2008, 5, 1), 0.1, 1000, 2, 0]), closeTo(16.66667, 1e-4));
  });

  test('Schatzwechsel', () {
    expect(sheetFin('TBILLEQ', [d(2008, 3, 31), d(2008, 6, 1), 0.0914]), closeTo(0.094151, 1e-5));
    expect(sheetFin('TBILLPRICE', [d(2008, 3, 31), d(2008, 6, 1), 0.09]), closeTo(98.45, 1e-9));
    expect(sheetFin('TBILLYIELD', [d(2008, 3, 31), d(2008, 6, 1), 98.45]), closeTo(0.09141696, 1e-7));
  });

  test('Abschreibung', () {
    expect(sheetFin('AMORLINC', [2400, d(2008, 8, 19), d(2008, 12, 31), 300, 1, 0.15, 1]), 360);
    expect(sheetFin('AMORDEGRC', [2400, d(2008, 8, 19), d(2008, 12, 31), 300, 1, 0.15, 1]), 776);
    expect(sheetFin('DB', [1000000, 100000, 6, 1, 7]), closeTo(186083.33, 1e-2));
    expect(sheetFin('DB', [1000000, 100000, 6, 2, 7]), closeTo(259639.42, 1e-2));
    expect(sheetFin('DDB', [2400, 300, 10, 2]), 384);
    expect(sheetFin('VDB', [2400, 300, 120, 6, 18]), closeTo(396.31, 1e-2));
    expect(sheetFin('VDB', [2400, 300, 120, 6, 18, 1.5]), closeTo(311.81, 1e-2));
  });

  test('Kapitalfluss und Notierung', () {
    expect(sheetMirr([-120000, 39000, 30000, 21000, 37000, 46000], 0.10, 0.12), closeTo(0.126094, 1e-6));
    final dates = [d(2008, 1, 1), d(2008, 3, 1), d(2008, 10, 30), d(2009, 2, 15), d(2009, 4, 1)];
    final vals = [-10000.0, 2750, 4250, 3250, 2750];
    expect(sheetXnpv(0.09, vals, dates), closeTo(2086.647, 1e-2));
    expect(sheetXirr(vals, dates), closeTo(0.373362535, 1e-6));
    expect(sheetFin('DOLLARDE', [1.02, 16]), closeTo(1.125, 1e-12));
    expect(sheetFin('DOLLARFR', [1.125, 16]), closeTo(1.02, 1e-12));
  });

  test('Ungültige Eingaben ergeben NaN', () {
    expect(sheetFin('PRICE', [d(2020, 1, 1), d(2019, 1, 1), 0.05, 0.05, 100, 2, 0]).isNaN, isTrue);
    expect(sheetFin('COUPNUM', [d(2019, 1, 1), d(2020, 1, 1), 3, 0]).isNaN, isTrue);
  });

  test('Datenbankfunktionen über Zellen', () {
    final wb = Workbook();
    const rows = [
      ['Name', 'Region', 'Umsatz'],
      ['A', 'Nord', '100'],
      ['B', 'Süd', '200'],
      ['C', 'Nord', '300'],
    ];
    for (var r = 0; r < rows.length; r++) {
      for (var c = 0; c < 3; c++) {
        wb.setInput(0, c, r, rows[r][c]);
      }
    }
    wb.setInput(0, 5, 0, 'Region');
    wb.setInput(0, 5, 1, 'Nord');
    wb.setInput(0, 7, 0, '=DBSUMME(A1:C4;"Umsatz";F1:F2)');
    wb.setInput(0, 7, 1, '=DBANZAHL(A1:C4;3;F1:F2)');
    wb.setInput(0, 7, 2, '=DBMITTELWERT(A1:C4;"Umsatz";F1:F2)');
    expect(wb.valueAt(0, 7, 0), 400.0);
    expect(wb.valueAt(0, 7, 1), 2.0);
    expect(wb.valueAt(0, 7, 2), 200.0);
  });
}
