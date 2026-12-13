import 'package:flutter_test/flutter_test.dart';
import 'package:saber/pages/calendar/cal_format.dart';

void main() {
  final now = DateTime(2026, 12, 13);

  test('Datum tippen: volle Formen', () {
    expect(CalFormat.parseDate('24.12.2026', now: now), DateTime(2026, 12, 24));
    expect(CalFormat.parseDate(' 1.3.2027 ', now: now), DateTime(2027, 3, 1));
    expect(CalFormat.parseDate('24.12.26', now: now), DateTime(2026, 12, 24));
    expect(CalFormat.parseDate('24/12/2026', now: now), DateTime(2026, 12, 24));
    expect(CalFormat.parseDate('2026-12-24', now: now), DateTime(2026, 12, 24));
  });

  test('Datum tippen: Kurzformen nehmen das aktuelle Jahr bzw. den aktuellen Monat', () {
    expect(CalFormat.parseDate('24.12.', now: now), DateTime(2026, 12, 24));
    expect(CalFormat.parseDate('5.2', now: now), DateTime(2026, 2, 5));
    expect(CalFormat.parseDate('20.', now: now), DateTime(2026, 12, 20));
  });

  test('Datum tippen: Ungültiges ergibt null', () {
    for (final s in ['', 'abc', '31.2.2026', '32.1.2026', '0.1.2026', '10.13.2026', '1.1.1800', '1.2.3.4', '..']) {
      expect(CalFormat.parseDate(s, now: now), isNull, reason: s);
    }
  });
}
