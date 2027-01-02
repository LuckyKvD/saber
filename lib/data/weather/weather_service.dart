import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:logging/logging.dart';
import 'package:saber/data/diary.dart';
import 'package:saber/data/prefs.dart';
import 'package:saber/data/weather/weather_places.dart';

/// Wetter für einen Zeitpunkt: WMO-Code, Temperatur in °C, Regenwahrscheinlichkeit in %.
class WxPoint {
  const WxPoint({required this.code, required this.temp, required this.rain});
  final int code;
  final double temp;
  final int rain;

  String get tempText => '${temp.round()}°';
  String get emoji => WxIcons.emoji(code);
}

/// Tageswerte: Symbol (WMO-Code), niedrigste und höchste Temperatur, höchste Regenwahrscheinlichkeit.
class WxDay {
  const WxDay({required this.day, required this.code, required this.min, required this.max, required this.rain});
  final DateTime day;
  final int code;
  final double min, max;
  final int rain;

  String get emoji => WxIcons.emoji(code);
  String get minText => '${min.round()}°';
  String get maxText => '${max.round()}°';
}

/// Vorhersage für einen Ort (Open-Meteo, stündlich bis 16 Tage).
class WxForecast {
  WxForecast._(this.fetched, this.curCode, this.curTemp, this.times, this.temps, this.codes, this.rain, this.dayRain);

  final DateTime fetched;
  final int curCode;
  final double curTemp;
  final List<DateTime> times;
  final List<double> temps;
  final List<int> codes;
  final List<int> rain;

  /// Höchste Regenwahrscheinlichkeit des heutigen Tages.
  final int dayRain;

  WxPoint get now => WxPoint(code: curCode, temp: curTemp, rain: dayRain);

  /// Tageswerte für den Kalendertag von [d] aus den Stundenwerten; null, wenn der Tag fehlt.
  /// Das Symbol ist das der Mittagsstunde (12 Uhr), sonst das der mittleren verfügbaren Stunde.
  WxDay? day(DateTime d) {
    final idx = <int>[
      for (var i = 0; i < times.length; i++)
        if (times[i].year == d.year && times[i].month == d.month && times[i].day == d.day) i,
    ];
    if (idx.isEmpty) return null;
    var lo = temps[idx.first], hi = temps[idx.first], maxRain = _rainAt(idx.first);
    for (final i in idx) {
      if (temps[i] < lo) lo = temps[i];
      if (temps[i] > hi) hi = temps[i];
      if (_rainAt(i) > maxRain) maxRain = _rainAt(i);
    }
    final noon = idx.firstWhere((i) => times[i].hour == 12, orElse: () => idx[idx.length ~/ 2]);
    return WxDay(day: DateTime(d.year, d.month, d.day), code: codes[noon], min: lo, max: hi, rain: maxRain);
  }

  int _rainAt(int i) => i < rain.length ? rain[i] : 0;

  /// Der Wert der Stunde von [t]; null, wenn außerhalb der Vorhersage.
  WxPoint? at(DateTime t) {
    if (times.isEmpty) return null;
    final h = DateTime(t.year, t.month, t.day, t.hour);
    final i = times.indexWhere((x) => x == h);
    if (i < 0) return null;
    return WxPoint(code: codes[i], temp: temps[i], rain: rain[i]);
  }

  static WxForecast? parse(String body, DateTime fetched) {
    try {
      final j = jsonDecode(body) as Map<String, dynamic>;
      final cur = j['current'] as Map<String, dynamic>;
      final h = j['hourly'] as Map<String, dynamic>;
      final d = j['daily'] as Map<String, dynamic>?;
      final times = [for (final s in (h['time'] as List)) DateTime.parse(s as String)];
      List<num> nums(String k) => [for (final v in (h[k] as List)) (v as num?) ?? 0];
      final temps = [for (final v in nums('temperature_2m')) v.toDouble()];
      final codes = [for (final v in nums('weather_code')) v.toInt()];
      final rain = [for (final v in nums('precipitation_probability')) v.toInt()];
      final dayRain = d == null ? 0 : (((d['precipitation_probability_max'] as List?)?.firstOrNull as num?) ?? 0).toInt();
      return WxForecast._(
        fetched,
        ((cur['weather_code'] as num?) ?? 0).toInt(),
        ((cur['temperature_2m'] as num?) ?? 0).toDouble(),
        times,
        temps,
        codes,
        rain,
        dayRain,
      );
    } on Object {
      return null;
    }
  }
}

/// Symbole und Texte zu den WMO-Wettercodes.
abstract class WxIcons {
  static String emoji(int c) {
    if (c == 0) return '☀️';
    if (c <= 2) return '🌤️';
    if (c == 3) return '☁️';
    if (c == 45 || c == 48) return '🌫️';
    if ((c >= 51 && c <= 67) || (c >= 80 && c <= 82)) return '🌧️';
    if ((c >= 71 && c <= 77) || c == 85 || c == 86) return '❄️';
    if (c >= 95) return '⛈️';
    return '☁️';
  }

  static String label(int c) {
    if (c == 0) return 'Klar';
    if (c <= 2) return 'Heiter';
    if (c == 3) return 'Bewölkt';
    if (c == 45 || c == 48) return 'Nebel';
    if (c >= 51 && c <= 57) return 'Nieselregen';
    if ((c >= 61 && c <= 67) || (c >= 80 && c <= 82)) return 'Regen';
    if ((c >= 71 && c <= 77) || c == 85 || c == 86) return 'Schnee';
    if (c >= 95) return 'Gewitter';
    return 'Bewölkt';
  }
}

/// Feder: Wetter für die Kopfzeile der Startseite (Standort per Handy-GPS) und für Termine mit Ort.
/// Daten von Open-Meteo.com (CC BY 4.0). Gesendet werden gerundete Koordinaten bzw. nur der Ortsname
/// aus dem Termin, nie Titel oder Notizen. Zwischenspeicher nur auf dem Gerät.
class Weather extends ChangeNotifier {
  Weather._();
  static final instance = Weather._();
  static final _log = Logger('Weather');
  static const _channel = MethodChannel('de.luckykvd.feder/location');
  static const attribution = 'Wetterdaten: Open-Meteo.com (CC BY 4.0)';

  static bool get supported => !kIsWeb && Platform.isAndroid;

  WxForecast? home;
  String place = '';

  /// Zeitpunkt der Position, zu der [place] gehört; null = unbekannt.
  DateTime? positionAt;
  DateTime? _located;
  bool loading = false;

  /// Grund, warum der letzte Abruf kein Wetter geliefert hat (für die Anzeige); null = alles gut.
  String? lastError;

  /// Aktueller Schritt des Abrufs (für die Anzeige, solange er läuft).
  String stage = '';
  final _cache = <String, WxForecast>{};
  final _inflight = <String, Future<WxForecast?>>{};
  Map<String, Object?>? _geo;

  static const _homeTtl = Duration(minutes: 20);

  /// Frühestens so oft wird neu geortet, unabhängig vom Alter der Vorhersage.
  static const locTtl = Duration(minutes: 3);

  /// Ab diesem Abstand zur benannten Stelle wird der Ortsname neu gesucht.
  static const renameKm = 0.3;

  /// Ohne neuen Namen bleibt der alte nur bis zu diesem Abstand stehen.
  static const keepNameKm = 1.0;

  /// Älter als so gilt die Position als veraltet und wird so gekennzeichnet.
  static const staleAfter = Duration(minutes: 30);

  /// Ortsname für die Anzeige; eine alte Position nennt ihren Stand.
  static String placeLabel(String place, DateTime? at, DateTime now) {
    final name = place.isEmpty ? 'Aktueller Standort' : place;
    if (at == null || now.difference(at) < staleAfter) return name;
    String two(int n) => n.toString().padLeft(2, '0');
    final sameDay = at.year == now.year && at.month == now.month && at.day == now.day;
    return '$name · Stand ${sameDay ? '${two(at.hour)}:${two(at.minute)}' : '${at.day}.${at.month}.'}';
  }
  static const _eventTtl = Duration(hours: 3);

  static String _hms(DateTime t) => '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}:${t.second.toString().padLeft(2, '0')}';

  /// Ort und Vorhersage fürs Zuhause (aktueller Standort).
  Future<void> refreshHome({bool force = false}) async {
    _log.info('Wetter: Abruf angefordert um ${_hms(DateTime.now())} (an: ${stows.weatherOn.value}, läuft: $loading, Stand: ${home == null ? 'keiner' : 'vorhanden'})');
    if (!supported || !stows.weatherOn.value || loading) return;
    final h = home;
    final located = _located;
    if (!force && h != null && DateTime.now().difference(h.fetched) < _homeTtl && located != null && DateTime.now().difference(located) < locTtl) return;
    loading = true;
    stage = 'Standort';
    notifyListeners();
    try {
      await _refreshHome().timeout(const Duration(seconds: 75));
    } on TimeoutException {
      lastError = 'Zeitüberschreitung im Schritt „$stage“${timings.isEmpty ? '' : ' (davor: $timings)'}.';
      _log.warning(lastError);
    } on Object catch (e) {
      lastError = 'Wetter nicht aktualisiert: $e';
      _log.warning('Wetter nicht aktualisiert: $e');
    } finally {
      loading = false;
      stage = '';
      notifyListeners();
    }
  }

  /// Dauer der einzelnen Schritte des letzten Abrufs (zur Fehlersuche).
  String timings = '';

  /// Kurzer Hinweis zur letzten Ortung (sichtbar in der Wetterkarte, zur Fehlersuche).
  String locNote = '';
  final _sw = Stopwatch();
  final _marks = <String>[];

  void _step(String name) {
    if (_sw.isRunning && stage.isNotEmpty) _marks.add('$stage ${(_sw.elapsedMilliseconds / 1000).toStringAsFixed(1)} s');
    _sw
      ..reset()
      ..start();
    stage = name;
    _log.info('Wetter-Schritt „$name“ um ${_hms(DateTime.now())} (bisher: ${_marks.join(' · ')})');
    timings = _marks.join(' · ');
    notifyListeners();
  }

  static double _km(double la1, double lo1, double la2, double lo2) {
    final dy = (la1 - la2) * 111.0;
    final dx = (lo1 - lo2) * 111.0 * math.cos(la1 * math.pi / 180);
    return math.sqrt(dx * dx + dy * dy);
  }

  Future<void> _refreshHome() async {
    _marks.clear();
    timings = '';
    _sw.stop();
    // Zuerst mit dem gespeicherten Ort: das Wetter erscheint, ohne auf die Ortung zu warten.
    final saved = _savedHome();
    double? lat = saved?.$1, lon = saved?.$2;
    if (place.isEmpty) place = saved?.$3 ?? '';
    positionAt ??= _savedPositionAt();
    if (lat != null && lon != null) {
      _step('Wetterabruf (gespeicherter Ort)');
      final f = await _forecast(lat, lon, _homeTtl);
      if (f != null) {
        home = f;
        lastError = null;
        notifyListeners();
      }
    }
    _step('Standort');
    // Nur Positionen bis 30 Minuten alt; eine ältere (z. B. von vor Stunden) würde den Ort falsch festhalten.
    _located = DateTime.now();
    final loc = await Diary.captureLocation(maxAgeMinutes: 30, gps: true).timeout(const Duration(seconds: 45), onTimeout: () => null);
    final nlat = loc?.lat, nlon = loc?.lon;
    if (loc == null) {
      _log.warning('Wetter: keine aktuelle Position erhalten (gespeicherter Ort bleibt)');
    } else {
      final d = lat == null || lon == null ? 'unbekannt' : '${_km(lat, lon, loc.lat, loc.lon).toStringAsFixed(1)} km';
      _log.info('Wetter: Position Alter ${loc.ageMinutes ?? '?'} min, Genauigkeit ${loc.accuracy?.round() ?? '?'} m, Abstand zum gespeicherten Ort $d');
    }
    if (nlat != null && nlon != null) {
      final moved = lat == null || lon == null || _km(lat, lon, nlat, nlon) > 3;
      // Der Ortsname gehört zu den Koordinaten, für die er ermittelt wurde. Scheitert die Namenssuche,
      // bleibt der Name leer (statt eines alten Namens von einem anderen Ort).
      final nameAt = _savedNameAt();
      final fromName = nameAt == null ? null : _km(nameAt.$1, nameAt.$2, nlat, nlon);
      final nameStale = place.isEmpty || fromName == null || fromName > renameKm;
      var nameLat = nameAt?.$1, nameLon = nameAt?.$2;
      if (nameStale) {
        _step('Ortsname');
        final n = await _placeName(nlat, nlon);
        if (n != null) {
          place = n;
          nameLat = nlat;
          nameLon = nlon;
        } else if (fromName == null || fromName > keepNameKm) {
          place = '';
          nameLat = null;
          nameLon = null;
          _log.warning('Wetter: Ortsname nicht ermittelbar, Anzeige „Aktueller Standort“');
        }
      }
      positionAt = DateTime.now().subtract(Duration(minutes: loc!.ageMinutes ?? 0));
      stows.weatherHome.value = jsonEncode({'lat': nlat, 'lon': nlon, 'p': place, 'nl': nameLat, 'no': nameLon, 't': positionAt!.millisecondsSinceEpoch});
      if (moved) {
        _step('Wetterabruf (neuer Ort)');
        final f = await _forecast(nlat, nlon, _homeTtl);
        if (f != null) {
          home = f;
          lastError = null;
        }
      }
      locNote = 'Position vor ${loc!.ageMinutes ?? 0} min, ±${loc.accuracy?.round() ?? '?'} m'
          '${lat == null || lon == null ? '' : ', ${_km(lat, lon, nlat, nlon).toStringAsFixed(1)} km vom zuvor gespeicherten Ort'}';
    } else {
      locNote = 'Keine aktuelle Position (${Diary.locationStatus.isEmpty ? 'unbekannter Grund' : Diary.locationStatus}). '
          'Angezeigt wird der zuletzt gespeicherte Ort${place.isEmpty ? '' : ' ($place)'}.';
      if (lat == null || lon == null) lastError = 'Kein Standort verfügbar.';
    }
    _step('');
    if (home == null) lastError ??= 'Wetter nicht abrufbar.';
  }

  /// Koordinaten, für die der gespeicherte Ortsname ermittelt wurde.
  (double, double)? _savedNameAt() {
    try {
      final raw = stows.weatherHome.value;
      if (raw.isEmpty) return null;
      final j = jsonDecode(raw) as Map<String, dynamic>;
      final a = (j['nl'] as num?)?.toDouble(), b = (j['no'] as num?)?.toDouble();
      return a == null || b == null ? null : (a, b);
    } on Object {
      return null;
    }
  }

  DateTime? _savedPositionAt() {
    try {
      final t = (jsonDecode(stows.weatherHome.value) as Map<String, dynamic>)['t'] as num?;
      return t == null ? null : DateTime.fromMillisecondsSinceEpoch(t.toInt());
    } on Object {
      return null;
    }
  }

  (double, double, String)? _savedHome() {
    try {
      final raw = stows.weatherHome.value;
      if (raw.isEmpty) return null;
      final j = jsonDecode(raw) as Map<String, dynamic>;
      return ((j['lat'] as num).toDouble(), (j['lon'] as num).toDouble(), (j['p'] as String?) ?? '');
    } on Object {
      return null;
    }
  }

  Future<String?> _placeName(double lat, double lon) async {
    try {
      final n = await _channel.invokeMethod<String>('place', {'lat': lat, 'lon': lon}).timeout(const Duration(seconds: 8));
      return n == null || n.isEmpty ? null : n;
    } on Object {
      return null;
    }
  }

  /// Vorhersage für Koordinaten; Koordinaten werden auf zwei Stellen (~1 km) gerundet.
  Future<WxForecast?> _forecast(double lat, double lon, Duration ttl) {
    final la = lat.toStringAsFixed(2), lo = lon.toStringAsFixed(2);
    final key = '$la,$lo';
    final c = _cache[key];
    if (c != null && DateTime.now().difference(c.fetched) < ttl) return Future.value(c);
    return _inflight[key] ??= _fetch(la, lo, key).whenComplete(() {
      // Block statt Pfeil: remove() liefert dieselbe Future zurück, und whenComplete würde auf sich selbst warten.
      _inflight.remove(key);
    });
  }

  Future<WxForecast?> _fetch(String la, String lo, String key) async {
    final uri = Uri.https('api.open-meteo.com', '/v1/forecast', {
      'latitude': la,
      'longitude': lo,
      'current': 'temperature_2m,weather_code',
      'hourly': 'temperature_2m,weather_code,precipitation_probability',
      'daily': 'precipitation_probability_max',
      'forecast_days': '16',
      'timezone': 'auto',
    });
    // Zwei Versuche: ein kurzer Netzaussetzer soll die Anzeige nicht leer lassen.
    for (var attempt = 0; attempt < 2; attempt++) {
      try {
        final t0 = DateTime.now();
        _log.info('Open-Meteo: Abruf startet um ${_hms(t0)} (Versuch ${attempt + 1})');
        final r = await http.get(uri).timeout(const Duration(seconds: 15));
        _log.info('Open-Meteo: Antwort ${r.statusCode} nach ${DateTime.now().difference(t0).inMilliseconds} ms (${_hms(DateTime.now())})');
        if (r.statusCode != 200) {
          final body = r.body.length > 120 ? r.body.substring(0, 120) : r.body;
          lastError = 'Open-Meteo: Status ${r.statusCode} $body';
        } else {
          final f = WxForecast.parse(r.body, DateTime.now());
          if (f != null) {
            _cache[key] = f;
            lastError = null;
            return f;
          }
          lastError = 'Open-Meteo: Antwort nicht lesbar.';
        }
      } on Object catch (e) {
        lastError = 'Abruf fehlgeschlagen: $e';
      }
      _log.warning('Wetterabruf (Versuch ${attempt + 1}): $lastError');
      if (attempt == 0) await Future<void>.delayed(const Duration(seconds: 2));
    }
    return null;
  }

  // ------------------------------------------------------------ Tagebuch

  /// Koordinaten zu einem Ortsnamen (Open-Meteo-Ortssuche); null, wenn nichts gefunden oder kein Netz.
  Future<(double, double)?> geocode(String name) => _geocode(name);

  /// Vorhersage für einen gemerkten Ort oder den Standort (Koordinaten werden auf ~1 km gerundet).
  Future<WxForecast?> forecastFor(double lat, double lon, {Duration ttl = _homeTtl}) => _forecast(lat, lon, ttl);

  /// Ortssuche für das Wetter-Fenster: bis zu 6 Treffer zu einem Namen (Open-Meteo-Ortssuche).
  /// Gesendet wird nur der eingetippte Ortsname.
  Future<List<WxPlace>> searchPlaces(String query) async {
    if (query.trim().length < 2) return const [];
    try {
      for (final q in PlaceQuery.variants(query)) {
        final found = await _searchPlace(q);
        if (found.isNotEmpty) return PlaceQuery.ranked(found, query);
      }
    } on Object catch (e) {
      _log.warning('Ortssuche fehlgeschlagen: $e');
    }
    return const [];
  }

  Future<List<WxPlace>> _searchPlace(String q) async {
    final uri = Uri.https('geocoding-api.open-meteo.com', '/v1/search', {'name': q, 'count': '6', 'language': 'de', 'format': 'json'});
    final r = await http.get(uri).timeout(const Duration(seconds: 10));
    if (r.statusCode != 200) return const [];
    final list = ((jsonDecode(utf8.decode(r.bodyBytes)) as Map)['results'] as List?) ?? const [];
    final out = <WxPlace>[];
    for (final m in list) {
      if (m is! Map) continue;
      final la = m['latitude'], lo = m['longitude'], n = m['name'];
      if (la is! num || lo is! num || n is! String) continue;
      // Der Landkreis trennt gleichnamige Orte.
      final detail = [m['admin3'], m['admin1'], m['country']].whereType<String>().where((s) => s.isNotEmpty && s != n).toSet().join(', ');
      out.add(WxPlace(name: n, detail: detail, lat: double.parse(la.toStringAsFixed(2)), lon: double.parse(lo.toStringAsFixed(2))));
    }
    return out;
  }

  /// Ortsname zu Koordinaten (Android-Geocoder auf dem Gerät).
  Future<String?> placeNameOf(double lat, double lon) => _placeName(lat, lon);

  /// Tageswetter für das Tagebuch: bis 90 Tage zurück und 15 Tage voraus aus der Vorhersage,
  /// weiter zurück aus dem Archiv (dort ohne Regenwahrscheinlichkeit). Sonst null.
  Future<DiaryWeather?> dayWeather(double lat, double lon, DateTime day) async {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final d = DateTime(day.year, day.month, day.day);
    final diff = d.difference(today).inDays;
    if (diff > 15) return null;
    final archive = diff < -90;
    String two(int n) => n.toString().padLeft(2, '0');
    final ds = '${d.year}-${two(d.month)}-${two(d.day)}';
    try {
      final uri = archive
          ? Uri.https('archive-api.open-meteo.com', '/v1/archive', {
              'latitude': lat.toStringAsFixed(2),
              'longitude': lon.toStringAsFixed(2),
              'start_date': ds,
              'end_date': ds,
              'hourly': 'temperature_2m,weather_code',
              'timezone': 'auto',
            })
          : Uri.https('api.open-meteo.com', '/v1/forecast', {
              'latitude': lat.toStringAsFixed(2),
              'longitude': lon.toStringAsFixed(2),
              'start_date': ds,
              'end_date': ds,
              'hourly': 'temperature_2m,weather_code,precipitation_probability',
              'timezone': 'auto',
            });
      final r = await http.get(uri).timeout(const Duration(seconds: 15));
      if (r.statusCode != 200) return null;
      return parseDay(r.body);
    } on Object catch (e) {
      _log.warning('Tageswetter fehlgeschlagen: $e');
      return null;
    }
  }

  /// Tageswerte aus einer stündlichen Antwort (24 Werte): Code um 12 Uhr, Tiefst- und Höchstwert,
  /// höchste Regenwahrscheinlichkeit (falls geliefert).
  @visibleForTesting
  static DiaryWeather? parseDay(String body) {
    try {
      final h = (jsonDecode(body) as Map)['hourly'] as Map;
      final temps = [for (final v in (h['temperature_2m'] as List)) if (v is num) v.toDouble()];
      final codesRaw = h['weather_code'] as List;
      if (temps.isEmpty || codesRaw.isEmpty) return null;
      final noon = codesRaw.length > 12 ? 12 : codesRaw.length - 1;
      final code = (codesRaw[noon] as num?)?.toInt() ?? (codesRaw.firstWhere((e) => e is num) as num).toInt();
      final rainRaw = h['precipitation_probability'];
      int? rain;
      if (rainRaw is List) {
        final r = [for (final v in rainRaw) if (v is num) v.toInt()];
        if (r.isNotEmpty) rain = r.reduce((a, b) => a > b ? a : b);
      }
      return DiaryWeather(code: code, tmin: temps.reduce((a, b) => a < b ? a : b), tmax: temps.reduce((a, b) => a > b ? a : b), rain: rain);
    } on Object {
      return null;
    }
  }

  // ------------------------------------------------------------ Termine

  Map<String, Object?> get _geoMap {
    var g = _geo;
    if (g != null) return g;
    g = {};
    try {
      final raw = stows.weatherGeo.value;
      if (raw.isNotEmpty) g = (jsonDecode(raw) as Map).cast<String, Object?>();
    } on Object {
      g = {};
    }
    return _geo = g;
  }

  /// Mögliche Ortsnamen aus einer Terminort-Angabe, bestes zuerst: letzter Teil nach dem Komma
  /// ohne Postleitzahl („Hauptstr. 1, 55411 Bingen“ → „Bingen“), dann der ganze Text.
  @visibleForTesting
  static List<String> candidates(String location) {
    String clean(String s) => s.replaceAll(RegExp(r'\d{4,5}'), '').replaceAll(RegExp(r'\s+'), ' ').trim();
    final parts = [for (final p in location.split(',')) clean(p)]..removeWhere((p) => p.isEmpty);
    final out = <String>[];
    if (parts.isNotEmpty) out.add(parts.last);
    final all = clean(location);
    if (all.isNotEmpty && !out.contains(all)) out.add(all);
    if (parts.length > 1 && !out.contains(parts.first)) out.add(parts.first);
    return out.take(3).toList();
  }

  Future<(double, double)?> _geocode(String location) async {
    final key = location.trim().toLowerCase();
    final g = _geoMap;
    final hit = g[key];
    if (hit is List && hit.length == 2) return ((hit[0] as num).toDouble(), (hit[1] as num).toDouble());
    if (hit == 0) return null;
    for (final q in candidates(location)) {
      try {
        final uri = Uri.https('geocoding-api.open-meteo.com', '/v1/search', {'name': q, 'count': '1', 'language': 'de', 'format': 'json'});
        final r = await http.get(uri).timeout(const Duration(seconds: 10));
        if (r.statusCode != 200) return null;
        final res = ((jsonDecode(r.body) as Map)['results'] as List?)?.firstOrNull as Map?;
        if (res != null) {
          final lat = (res['latitude'] as num).toDouble(), lon = (res['longitude'] as num).toDouble();
          g[key] = [lat, lon];
          stows.weatherGeo.value = jsonEncode(g);
          return (lat, lon);
        }
      } on Object catch (e) {
        _log.warning('Ortssuche fehlgeschlagen: $e');
        return null;
      }
    }
    g[key] = 0;
    stows.weatherGeo.value = jsonEncode(g);
    return null;
  }

  /// Wetter am Ort eines Termins zur Terminzeit; null ohne Ort, außerhalb der 16 Tage oder bei Fehlern.
  Future<WxPoint?> forEvent(String? location, DateTime when, {bool allDay = false}) async {
    if (!supported || !stows.weatherOn.value || !stows.weatherEvents.value) return null;
    final loc = location?.trim() ?? '';
    if (loc.isEmpty) return null;
    final now = DateTime.now();
    if (when.isBefore(DateTime(now.year, now.month, now.day)) || when.isAfter(now.add(const Duration(days: 15)))) return null;
    final xy = await _geocode(loc);
    if (xy == null) return null;
    final f = await _forecast(xy.$1, xy.$2, _eventTtl);
    return f?.at(allDay ? DateTime(when.year, when.month, when.day, 12) : when);
  }
}
