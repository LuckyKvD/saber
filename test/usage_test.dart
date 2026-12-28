import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:saber/data/usage/usage_calc.dart';
import 'package:saber/data/usage/usage_csv.dart';
import 'package:saber/data/usage/usage_model.dart';

var _id = 0;

Reading _r(UsageMeter m, int y, int mo, int d, double v, {String number = 'A'}) =>
    Reading(id: '${++_id}'.padLeft(5, '0'), meter: m, day: usageDay(y, mo, d), value: v, number: number);

/// Zwei Ablesungen im Vorjahr und zwei aktuell, jeweils 30.11. bis 31.12.
UsageResult _pair(UsageMeter m, List<double> before, List<double> now) => Series(m, [
  _r(m, 2029, 11, 30, before[0]),
  _r(m, 2029, 12, 31, before[1]),
  _r(m, 2030, 11, 30, now[0]),
  _r(m, 2030, 12, 31, now[1]),
]).result()!;

const _header =
    'Verbrauchsart;Zähler-ID;Zählernummer;Maßeinheit;Installationsort;Austauschzähler-ID;Position in Zählerliste;Zähler ist aktiv;Datum;Uhrzeit;Zählerstand;24h-Verbrauch;Bemerkung;Objekt-Name;Farbe Bemerkung;Nachkommastellen;Zählerstanddifferenz;Bezeichnung Zweitwert;Zweitwert;Maßeinheit Zweitwert;Nachkommastellen Zweitwert';
const _file = '$_header\r\n'
    '1;1;11111;kWh;Ort;4;1;0;31.03.2024;08:15;5000,0000;0,0000;;;-1;4;0,0000;;;;1\r\n'
    '1;4;ABC222;;;0;2;1;31.05.2024;17:45;150,0000;0,0000;;;-1;4;0,0000;Temperatur;;°C;1\r\n'
    '3;2;33333;m³;Ort;0;1;1;31.03.2024;08:16;1000,1230;0,0000;Notiz;;-1;4;0,0000;;;;1\r\n'
    '3;2;33333;m³;Ort;0;1;1;kaputt;;x;;;;;;;;;;\r\n';

/// Windows-1252: Für die hier verwendeten Zeichen identisch mit Latin-1.
Uint8List get _bytes => Uint8List.fromList(latin1.encode(_file));

void main() {
  test('Gas: +20 % ist Rot', () {
    final r = _pair(UsageMeter.gas, [1000, 1310], [3000, 3372]);
    expect(r.current.perDay, closeTo(12, 1e-9));
    expect(r.lastYear!.perDay, closeTo(10, 1e-9));
    expect(r.rating.percent, closeTo(20, 1e-9));
    expect(r.rating.light, Light.red);
    expect(r.rating.reason, contains('kälterer'));
  });

  test('Strom Abnahme: +10 % ist Gelb', () {
    final r = _pair(UsageMeter.draw, [5000, 5310], [8000, 8341]);
    expect(r.current.perDay, closeTo(11, 1e-9));
    expect(r.rating.light, Light.yellow);
  });

  test('Wasser: +3 % ist Grün', () {
    final r = _pair(UsageMeter.water, [100, 110], [200, 210.3]);
    expect(r.rating.percent, closeTo(3, 1e-9));
    expect(r.rating.light, Light.green);
  });

  test('Einlieferung: −35 % ist Gelb, nicht Rot', () {
    final r = _pair(UsageMeter.feed, [400, 431], [900, 920]);
    expect(r.rating.percent, closeTo(-35.48, 0.01));
    expect(r.rating.light, Light.yellow);
  });

  test('Bagatellgrenze', () {
    final r = Series(UsageMeter.gas, [
      _r(UsageMeter.gas, 2029, 7, 31, 1000),
      _r(UsageMeter.gas, 2029, 8, 31, 1004),
      _r(UsageMeter.gas, 2030, 7, 31, 3000),
      _r(UsageMeter.gas, 2030, 8, 31, 3005.6),
    ]).result()!;
    expect(r.rating.percent, closeTo(40, 1e-6));
    expect(r.rating.light, Light.green);
    expect(r.rating.reason, contains('kleine Menge'));
  });

  test('Jahresvergleich über einen Zählerwechsel', () {
    final s = Series(
      UsageMeter.water,
      [
        _r(UsageMeter.water, 2028, 12, 31, 380),
        _r(UsageMeter.water, 2029, 12, 31, 500),
        _r(UsageMeter.water, 2030, 12, 31, 72, number: 'B'),
      ],
      swaps: {'B': MeterSwap(day: usageDay(2030, 5, 10), end: 560, start: 0)},
    );
    final r = s.result()!;
    expect(r.current.amount, closeTo(132, 1e-9));
    expect(r.lastYear!.amount, closeTo(120, 1e-9));
    expect(r.rating.percent, closeTo(10, 1e-9));
    expect(r.rating.light, Light.yellow);
  });

  test('Ein fehlender Monatsstand: zwei Monate zusammen', () {
    final r = Series(UsageMeter.gas, [
      _r(UsageMeter.gas, 2029, 10, 31, 1000),
      _r(UsageMeter.gas, 2029, 12, 31, 1610),
      _r(UsageMeter.gas, 2030, 10, 31, 3000),
      _r(UsageMeter.gas, 2030, 11, 30, 3300),
      _r(UsageMeter.gas, 2030, 12, 31, 3671),
    ]).result()!;
    expect(r.months, isTrue);
    expect(r.compared!.days, closeTo(61, 1e-9));
    expect(r.compared!.perDay, closeTo(11, 1e-9));
    expect(r.lastYear!.perDay, closeTo(10, 1e-9));
    expect(r.rating.light, Light.yellow);
    expect(r.rating.reason, contains('2 Monate zusammen'));
  });

  test('Zwei fehlende Monate und fehlendes Vorjahr sind bei Gas Grau', () {
    final two = Series(UsageMeter.gas, [
      _r(UsageMeter.gas, 2029, 9, 30, 900),
      _r(UsageMeter.gas, 2029, 12, 31, 1610),
      _r(UsageMeter.gas, 2030, 11, 30, 3300),
      _r(UsageMeter.gas, 2030, 12, 31, 3671),
    ]).result()!;
    expect(two.rating.light, Light.grey);
    final water = Series(UsageMeter.water, [
      _r(UsageMeter.water, 2030, 10, 31, 10),
      _r(UsageMeter.water, 2030, 11, 30, 13),
      _r(UsageMeter.water, 2030, 12, 31, 17),
    ]).result()!;
    expect(water.rating.preliminary, isTrue);
  });

  test('Kurzer Zeitraum und Vergleichswert null', () {
    final short = Series(UsageMeter.water, [_r(UsageMeter.water, 2030, 1, 1, 1), _r(UsageMeter.water, 2030, 1, 4, 2)]).result()!;
    expect(short.rating.light, Light.grey);
    final zero = _pair(UsageMeter.water, [5, 5], [5, 8]);
    expect(zero.rating.percent, isNull);
    expect(zero.rating.reason, contains('je Tag'));
  });

  test('Überlauf, Prüfung und Monatswerte', () {
    final s = Series(UsageMeter.gas, [
      _r(UsageMeter.gas, 2028, 1, 31, 99990),
      Reading(id: 'x', meter: UsageMeter.gas, day: usageDay(2028, 2, 29), value: 10, number: 'A', over: true),
    ], settings: const MeterSettings(digits: 5));
    expect(s.month(2028, 2)!.amount, closeTo(20, 1e-9));
    expect(s.month(2028, 3), isNull);
    expect(yearBefore(usageDay(2028, 2, 29)), usageDay(2027, 2, 28));
    final t = Series(UsageMeter.water, [_r(UsageMeter.water, 2030, 1, 31, 100), _r(UsageMeter.water, 2030, 3, 31, 120)]);
    expect(t.check(day: usageDay(2030, 2, 28), value: 90, number: 'A'), contains('rückwärts'));
    expect(t.check(day: usageDay(2030, 2, 28), value: 130, number: 'A'), isNotNull);
    expect(t.check(day: usageDay(2030, 2, 28), value: 110, number: 'A'), isNull);
    expect(t.month(2030, 2)!.estimated, isTrue);
    expect(t.suspicious(day: usageDay(2030, 4, 2), value: 200, number: 'A'), isTrue);
  });

  test('Wechsel ohne bekannte Stände bleibt eine Lücke', () {
    final s = Series(UsageMeter.draw, [
      _r(UsageMeter.draw, 2029, 1, 31, 100),
      _r(UsageMeter.draw, 2029, 2, 28, 200),
      _r(UsageMeter.draw, 2029, 5, 31, 50, number: 'B'),
    ]);
    expect(s.result(), isNull);
    expect(s.year(2029)!.complete, isFalse);
  });

  test('Zahlen lesen und schreiben', () {
    expect(parseReadingValue('1.234,5'), 1234.5);
    expect(parseReadingValue('1234.5'), 1234.5);
    expect(parseReadingValue('-3'), isNull);
    expect(usageNumber(1234.5), '1.234,5');
    expect(usageNumber(-0.25, digits: 1), '−0,3');
  });

  test('CSV: Windows-1252 und UTF-8, Einheit, Wechsel, doppelt einlesen', () {
    for (final bytes in [_bytes, Uint8List.fromList(utf8.encode(_file))]) {
      final f = CsvFile.parse(bytes);
      expect(f.meters.map((m) => m.kind), [UsageMeter.draw, UsageMeter.draw, UsageMeter.gas]);
      expect(f.meters[0].successor, '4');
      expect(f.meters[1].unit, 'kWh');
      expect(f.meters[1].unitAdded, isTrue);
      expect(f.meters[2].unit, 'm³');
      expect(f.problems.single, contains('Zeile 5'));
      var n = 0;
      final mapping = {for (final m in f.meters) m.id: m.kind};
      final first = ImportPlan.of(f, mapping, const [], importId: 'i1', newId: () => '${n++}');
      expect(first.add.length, 3);
      expect(first.add.last.value, 1000.123);
      final again = ImportPlan.of(f, mapping, first.add, importId: 'i2', newId: () => '${n++}');
      expect([again.add.length, again.same], [0, 3]);
      final changed = [first.add.first.copyWith(value: 1), ...first.add.skip(1)];
      expect(ImportPlan.of(f, mapping, changed, importId: 'i3', newId: () => '${n++}').conflicts.length, 1);
    }
    expect(() => CsvFile.parse(Uint8List.fromList(utf8.encode('a;b\n1;2'))), throwsFormatException);
  });
}
