import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:saber/data/diary.dart';
import 'package:saber/data/diary_weather.dart';
import 'package:saber/data/weather/weather_service.dart';

void main() {
  test('Ort: alte Dateien ohne Ortsname und Wetter bleiben lesbar', () {
    final loc = DiaryLocation.fromJson({'lat': 49.97, 'lon': 7.9, 'acc': 12.0})!;
    expect(loc.place, isNull);
    expect(loc.weather, isNull);
    expect(loc.shownLabel, '49.9700, 7.9000');
    expect(loc.toJson().containsKey('place'), isFalse);
    expect(loc.toJson().containsKey('wx'), isFalse);
  });

  test('Ort: Ortsname und Wetter werden mitgespeichert und gelesen', () {
    const loc = DiaryLocation(lat: 49.97, lon: 7.9, place: 'Bingen', weather: DiaryWeather(code: 61, tmin: 4.2, tmax: 9.6, rain: 70));
    final back = DiaryLocation.fromJson(jsonDecode(jsonEncode(loc.toJson())) as Map<String, dynamic>)!;
    expect(back.place, 'Bingen');
    expect(back.shownLabel, 'Bingen');
    expect(back.weather!.code, 61);
    expect(back.weather!.tmin, 4.2);
    expect(back.weather!.tmax, 9.6);
    expect(back.weather!.rain, 70);
    // ohne Regenwahrscheinlichkeit (Archiv)
    final old = DiaryWeather.fromJson({'c': 0, 'min': 1, 'max': 2})!;
    expect(old.rain, isNull);
    expect(DiaryWeather.fromJson({'c': 'x'}), isNull);
    expect(DiaryWeather.fromJson(null), isNull);
  });

  test('copyWith ergänzt, ohne Vorhandenes zu verlieren', () {
    const loc = DiaryLocation(lat: 1, lon: 2, place: 'A');
    final w = loc.copyWith(weather: const DiaryWeather(code: 0, tmin: 1, tmax: 2));
    expect(w.place, 'A');
    expect(w.weather, isNotNull);
    expect(loc.copyWith(place: 'B').place, 'B');
  });

  test('Tageswetter aus stündlichen Werten: Code um 12 Uhr, Tiefst-/Höchstwert, Regen', () {
    final body = jsonEncode({
      'hourly': {
        'time': [for (var h = 0; h < 24; h++) '2026-12-06T${h.toString().padLeft(2, '0')}:00'],
        'temperature_2m': [for (var h = 0; h < 24; h++) 3.0 + h / 4],
        'weather_code': [for (var h = 0; h < 24; h++) h == 12 ? 3 : 0],
        'precipitation_probability': [for (var h = 0; h < 24; h++) h == 20 ? 55 : 10],
      },
    });
    final w = Weather.parseDay(body)!;
    expect(w.code, 3);
    expect(w.tmin, 3.0);
    expect(w.tmax, 3.0 + 23 / 4);
    expect(w.rain, 55);
    // Archiv: ohne Regenwahrscheinlichkeit
    final arch = jsonEncode({
      'hourly': {
        'temperature_2m': [1.0, 2.0],
        'weather_code': [61, 61],
      },
    });
    expect(Weather.parseDay(arch)!.rain, isNull);
    expect(Weather.parseDay('kaputt'), isNull);
    expect(Weather.parseDay(jsonEncode({'hourly': {'temperature_2m': [], 'weather_code': []}})), isNull);
  });

  test('Wettertext fürs Tagebuch', () {
    expect(DiaryPlaces.weatherText(const DiaryWeather(code: 61, tmin: 4.2, tmax: 9.6, rain: 70)), '🌧️ Regen, 4° bis 10° · Regen bis 70 %');
    expect(DiaryPlaces.weatherText(const DiaryWeather(code: 0, tmin: 7.6, tmax: 8.2)), '☀️ Klar, 8°');
  });

  test('Ort von Hand: leerer Name ergibt nichts', () async {
    expect(await DiaryPlaces.byName('   '), isNull);
  });
}
