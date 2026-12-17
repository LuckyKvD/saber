import 'package:flutter_test/flutter_test.dart';
import 'package:saber/components/weather/weather_warn_widgets.dart';
import 'package:saber/data/weather/weather_places.dart';
import 'package:saber/data/weather/weather_service.dart';
import 'package:saber/data/weather/weather_warnings.dart';

WxForecast fc(DateTime start, List<double> temps, List<int> rain) {
  final times = [for (var i = 0; i < temps.length; i++) start.add(Duration(hours: i))];
  final body = '{"current":{"weather_code":0,"temperature_2m":5},"hourly":{'
      '"time":[${times.map((t) => '"${t.toIso8601String().substring(0, 16)}"').join(',')}],'
      '"temperature_2m":[${temps.join(',')}],'
      '"weather_code":[${List.filled(temps.length, 0).join(',')}],'
      '"precipitation_probability":[${rain.join(',')}]},'
      '"daily":{"precipitation_probability_max":[10]}}';
  return WxForecast.parse(body, start)!;
}

void main() {
  final now = DateTime(2026, 12, 17, 15, 20);
  final start = DateTime(2026, 12, 17, 15);

  test('Frost bei 2 Grad oder weniger in den nächsten 24 Stunden', () {
    final temps = [for (var i = 0; i < 30; i++) i == 8 ? 2.0 : 6.0];
    final w = assessWarn(fc(start, temps, List.filled(30, 0)), now);
    expect(w.frost, isTrue);
    expect(w.frostLow, 2.0);
    expect(w.frostAt, start.add(const Duration(hours: 8)));
    expect(w.rain, isFalse);
  });

  test('2,1 Grad ist noch kein Frost; Frost nach 24 Stunden zählt nicht', () {
    final a = assessWarn(fc(start, [for (var i = 0; i < 30; i++) 2.1], List.filled(30, 0)), now);
    expect(a.frost, isFalse);
    final b = assessWarn(fc(start, [for (var i = 0; i < 30; i++) i == 25 ? -3.0 : 8.0], List.filled(30, 0)), now);
    expect(b.frost, isFalse);
  });

  test('Regen ab 40 % in den nächsten 3 Stunden, nicht später', () {
    final r = List.filled(30, 0)..[3] = 40;
    final w = assessWarn(fc(start, List.filled(30, 8.0), r), now);
    expect(w.rain, isTrue);
    expect(w.rainPct, 40);
    final late = List.filled(30, 0)..[4] = 90;
    expect(assessWarn(fc(start, List.filled(30, 8.0), late), now).rain, isFalse);
    final low = List.filled(30, 0)..[1] = 39;
    expect(assessWarn(fc(start, List.filled(30, 8.0), low), now).rain, isFalse);
  });

  WarnItem item(String key, String name, {double? frost, int? rain}) => (
    key: key,
    name: name,
    warn: WxWarn(frostLow: frost, frostAt: frost == null ? null : DateTime(2026, 12, 18, 3), rainPct: rain, rainAt: rain == null ? null : DateTime(2026, 12, 17, 17)),
  );

  test('Eine Meldung für alle Orte, Frost und Regen zusammen', () {
    final p = planWarnings(now, [item('a', 'Ort A', frost: -1), item('b', 'Ort B', rain: 70), item('c', 'Ort C')], {});
    expect(p.any, isTrue);
    expect(p.title, 'Frost- und Regenwarnung');
    expect(p.lines, hasLength(2));
    expect(p.lines.first, contains('Ort A'));
    expect(p.lines.first, contains('Frost -1°'));
    expect(p.lines.last, contains('Regen 70 %'));
  });

  test('Nachts keine Meldung; Frost erst ab 14 Uhr', () {
    expect(planWarnings(DateTime(2026, 12, 17, 23), [item('a', 'A', frost: -2)], {}).any, isFalse);
    expect(planWarnings(DateTime(2026, 12, 17, 6, 59), [item('a', 'A', rain: 90)], {}).any, isFalse);
    expect(planWarnings(DateTime(2026, 12, 17, 9), [item('a', 'A', frost: -2)], {}).any, isFalse);
    expect(planWarnings(DateTime(2026, 12, 17, 9), [item('a', 'A', rain: 90)], {}).title, 'Regenwarnung');
  });

  test('Nicht doppelt: Frost einmal je Tag, Regen alle 6 Stunden', () {
    final first = planWarnings(now, [item('a', 'A', frost: -1, rain: 60)], {});
    expect(first.any, isTrue);
    final again = planWarnings(now.add(const Duration(hours: 3)), [item('a', 'A', frost: -1, rain: 60)], first.state);
    expect(again.any, isFalse);
    final later = planWarnings(now.add(const Duration(hours: 6)), [item('a', 'A', frost: -1, rain: 60)], first.state);
    expect(later.title, 'Regenwarnung');
    final nextDay = planWarnings(DateTime(2026, 12, 18, 15), [item('a', 'A', frost: -1)], first.state);
    expect(nextDay.title, 'Frostwarnung');
  });

  test('Orte: höchstens fünf, keine Doppelten, defekte Einträge werden übergangen', () {
    final l = [for (var i = 0; i < 7; i++) WxPlace(name: 'Ort $i', lat: 50.0 + i, lon: 8.0)];
    final parsed = WxPlaces.parse(WxPlaces.encode(l));
    expect(parsed, hasLength(5));
    expect(WxPlaces.parse(WxPlaces.encode([l[0], l[0]])), hasLength(1));
    expect(WxPlaces.parse('kaputt'), isEmpty);
    expect(WxPlaces.parse('[{"n":"X"},{"n":"Y","la":1,"lo":2}]'), hasLength(1));
  });

  test('Standort aus den Einstellungen als Warnziel', () {
    final t = homeTarget('{"lat":49.912,"lon":7.893,"p":"Beispielstadt"}');
    expect(t!.name, 'Beispielstadt');
    expect(t.key, '49.91,7.89');
    expect(homeTarget(''), isNull);
    expect(homeTarget('{"lat":"x"}'), isNull);
  });

  test('Fenster in der Mitte: nur die Zeilen des Standorts', () {
    final p = planWarnings(now, [item('a', 'Ort A', frost: -1), item('h', 'Hier', rain: 70)], {}, homeKey: 'h');
    expect(p.lines, hasLength(2));
    expect(p.homeLines, ['Hier: Regen 70 % gegen 17 Uhr']);
    expect(p.homeTitle, 'Regenwarnung');
    final none = planWarnings(now, [item('a', 'Ort A', frost: -1)], {}, homeKey: 'h');
    expect(none.any, isTrue);
    expect(none.homeLines, isEmpty);
    expect(none.homeTitle, isNull);
  });

  test('Warnsymbole und Texte für Übersicht und Erinnerungen', () {
    final w = WxWarn(frostLow: -1.4, frostAt: DateTime(2026, 12, 18, 4), rainPct: 60, rainAt: DateTime(2026, 12, 17, 17));
    expect(warnSymbols(w), '❄️ ☔');
    expect(warnTexts(w), ['Frost -1° gegen 4 Uhr', 'Regen 60 % gegen 17 Uhr']);
    expect(warnSymbols(const WxWarn(rainPct: 50)), '☔');
  });

  test('currentHomeWarn: ohne Vorhersage null, mit Frost ein Ergebnis', () {
    Weather.instance.home = null;
    expect(currentHomeWarn(), isNull);
    final n = DateTime.now();
    final start = DateTime(n.year, n.month, n.day, n.hour);
    Weather.instance.home = fc(start, List.filled(30, 0.5), List.filled(30, 0));
    addTearDown(() => Weather.instance.home = null);
    final w = currentHomeWarn(n);
    expect(w, isNotNull);
    expect(w!.frost, isTrue);
    Weather.instance.home = fc(start, List.filled(30, 9.0), List.filled(30, 0));
    expect(currentHomeWarn(n), isNull);
  });
}
