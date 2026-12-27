import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:logging/logging.dart';
import 'package:saber/data/diary.dart';
import 'package:saber/data/file_manager/file_manager.dart';
import 'package:saber/data/kino/kino_library.dart';
import 'package:saber/data/move/achievements.dart';
import 'package:saber/data/move/move_config.dart';
import 'package:saber/data/move/move_health.dart';
import 'package:saber/data/move/move_service.dart';
import 'package:saber/data/move/move_state.dart';
import 'package:saber/data/pdf_library/pdf_library.dart';
import 'package:saber/data/pdf_library/pdf_state_sync.dart';
import 'package:saber/data/prefs.dart';
import 'package:saber/data/weather/weather_service.dart';

/// Die feste Tagesbilanz: Werte, Wetter, Filme und Lesen eines Tages. Jedes Gerät schreibt nur seine
/// eigene Datei `/_Tagesbilanz/<Tag>.<Gerät>.json`; angezeigt wird die Zusammenführung aller Geräte.
/// Geschrieben werden nur heute und gestern, ältere Tage ändern sich nicht mehr.
class DayLog {
  DayLog({this.health = const {}, this.weather, this.weatherAt = 0, this.films = const {}, this.reads = const {}, this.trophies = const [], this.places = const {}});

  /// Schritte, Blutdruck (Liste), Puls, Sauerstoff, Temperatur, Gewicht.
  final Map<String, Object> health;
  final DiaryWeather? weather;
  final int weatherAt;

  /// Titel → Fortschritt in Prozent (100 = zu Ende gesehen bzw. gelesen).
  final Map<String, int> films, reads;
  final List<String> trophies;

  /// Pokal → Ort und Zeitpunkt, an dem er festgestellt wurde.
  final Map<String, (String, int)> places;

  bool get isEmpty => health.isEmpty && weather == null && films.isEmpty && reads.isEmpty;

  /// Höhere Stufen ersetzen niedrigere (z. B. nach dem Zusammenführen mehrerer Geräte).
  List<Trophy> get awarded {
    final ids = trophies.toSet();
    if (ids.contains('over')) ids.removeAll(['goal', 'walk']);
    if (ids.contains('goal')) ids.remove('walk');
    if (ids.contains('ten') || ids.contains('hike')) ids.remove('walk');
    if (ids.contains('hike')) ids.remove('ten');
    // Bei den Tagesmarken zählt nur die höchste.
    const marks = ['walk', 'ten', 'k15', 'hike', 'k30', 'k40'];
    final top = marks.lastIndexWhere(ids.contains);
    if (top > 0) ids.removeAll(marks.take(top));
    if (ids.length > 1) ids.remove('dabei');
    return [for (final id in ids) ?Trophy.all[id]];
  }

  Map<String, Object?> toJson() => {
    'health': health,
    if (weather != null) 'wx': weather!.toJson(),
    'wxAt': weatherAt,
    'films': films,
    'reads': reads,
    'trophies': trophies,
    if (places.isNotEmpty) 'places': {for (final e in places.entries) e.key: [e.value.$1, e.value.$2]},
  };

  static DayLog fromJson(Object? j) {
    if (j is! Map) return DayLog();
    Map<String, int> ints(Object? v) => {
      if (v is Map)
        for (final e in v.entries)
          if (e.value is num) '${e.key}': (e.value as num).toInt(),
    };
    final health = j['health'];
    return DayLog(
      health: {
        if (health is Map)
          for (final e in health.entries)
            if (e.value != null) '${e.key}': e.value as Object,
      },
      weather: DiaryWeather.fromJson(j['wx']),
      weatherAt: (j['wxAt'] as num?)?.toInt() ?? 0,
      films: ints(j['films']),
      reads: ints(j['reads']),
      trophies: [for (final t in j['trophies'] as List? ?? const []) '$t'],
      places: {
        if (j['places'] case final Map m?)
          for (final e in m.entries)
            if (e.value case [final String p, final num at]) '${e.key}': (p, at.toInt()),
      },
    );
  }

  /// Führt zwei Stände zusammen: der höhere Fortschritt bzw. die höhere Schrittzahl zählt,
  /// das zuerst gespeicherte Wetter bleibt.
  DayLog merge(DayLog o) {
    Map<String, int> max(Map<String, int> a, Map<String, int> b) => {
      ...a,
      for (final e in b.entries) e.key: (a[e.key] ?? 0) > e.value ? a[e.key]! : e.value,
    };
    final mine = weather != null && (o.weather == null || weatherAt <= o.weatherAt);
    final steps = [health['steps'], o.health['steps']].whereType<num>();
    return DayLog(
      health: {...health, ...o.health, if (steps.isNotEmpty) 'steps': steps.reduce((a, b) => a > b ? a : b)},
      weather: mine ? weather : o.weather,
      weatherAt: mine ? weatherAt : o.weatherAt,
      films: max(films, o.films),
      reads: max(reads, o.reads),
      trophies: {...trophies, ...o.trophies}.toList(),
      // Je Pokal zählt die früheste Feststellung.
      places: {
        ...places,
        for (final e in o.places.entries)
          if (places[e.key] == null || places[e.key]!.$2 > e.value.$2) e.key: e.value,
      },
    );
  }
}

abstract class DayLogs {
  static final _log = Logger('Tagesbilanz');
  static const folder = '/_Tagesbilanz';
  static final _name = RegExp(r'^(\d{4}-\d{2}-\d{2})\.[A-Za-z0-9]+\.json$');

  static Iterable<(String, String)> _files() {
    final dir = Directory('${FileManager.documentsDirectory}$folder');
    if (!dir.existsSync()) return const [];
    return [
      for (final f in dir.listSync().whereType<File>())
        if (_name.firstMatch(f.path.split(Platform.pathSeparator).last) case final m?) (m.group(1)!, m.group(0)!),
    ];
  }

  static Future<DayLog> _readFile(String name) async {
    try {
      final bytes = await FileManager.readFile('$folder/$name');
      return bytes == null ? DayLog() : DayLog.fromJson(jsonDecode(utf8.decode(bytes)));
    } on Object {
      return DayLog();
    }
  }

  /// Alle Tage des Monats mit Bilanz.
  static Future<Map<DateTime, DayLog>> month(int year, int month) async {
    final out = <DateTime, DayLog>{};
    final prefix = '$year-${month.toString().padLeft(2, '0')}-';
    for (final (day, name) in _files()) {
      if (!day.startsWith(prefix)) continue;
      final d = DateTime.parse(day);
      final part = await _readFile(name);
      out[d] = out[d]?.merge(part) ?? part;
    }
    return out;
  }

  /// Alle Tage mit Bilanz, über alle Geräte zusammengeführt.
  static Future<Map<DateTime, DayLog>> all() async {
    final out = <DateTime, DayLog>{};
    for (final (day, name) in _files()) {
      final d = DateTime.parse(day);
      final part = await _readFile(name);
      out[d] = out[d]?.merge(part) ?? part;
    }
    return out;
  }

  /// Der zuletzt bekannte Ortsname, sofern die Position vom selben Tag stammt.
  static String? placeFrom(String weatherHome, DateTime day) {
    try {
      final j = jsonDecode(weatherHome) as Map<String, dynamic>;
      final p = j['p'], t = j['t'];
      if (p is! String || p.isEmpty || t is! num) return null;
      return moveDateKey(DateTime.fromMillisecondsSinceEpoch(t.toInt())) == moveDateKey(day) ? p : null;
    } on Object {
      return null;
    }
  }

  static Future<DayLog?> read(DateTime day) async {
    final key = moveDateKey(day);
    DayLog? out;
    for (final (d, name) in _files()) {
      if (d != key) continue;
      final part = await _readFile(name);
      out = out?.merge(part) ?? part;
    }
    return out;
  }

  /// Werte des Tages aus dem (geräteübergreifenden) Bewegungsstand.
  static Map<String, Object> healthOn(MoveState state, DateTime day) {
    final h = MoveHealth(state);
    final steps = h.stepsOn(day);
    return {
      if (steps != null) 'steps': steps,
      for (final t in const ['bp', 'pulse', 'spo2', 'temp', 'weight']) if (h.value(t, day) case final v?) t: v,
    };
  }

  static Future<(Map<String, int>, Map<String, int>)> _media(DateTime day) async {
    final films = <String, int>{}, reads = <String, int>{};
    final own = <String>{};
    bool same(int ms) => moveDateKey(DateTime.fromMillisecondsSinceEpoch(ms)) == moveDateKey(day);
    try {
      final kino = KinoLibrary.instance;
      await kino.load();
      for (final e in kino.entries) {
        for (final f in e.files) {
          final p = kino.progress[f.rel];
          if (p == null || !same(p.ts)) continue;
          final episode = e.isSeries ? ' ${f.name.season ?? 0}×${f.name.episode ?? 0}' : '';
          final percent = p.watched && p.posMs == 0 ? 100 : (p.durMs > 0 ? (p.posMs * 100 / p.durMs).round() : 0);
          if (percent > 0) {
            films['${kino.titleOf(e)}$episode'] = percent.clamp(1, 100);
            if (kino.meta[e.key] case final m?) own.add(e.isSeries ? 'e:${m.tmdbId}:${f.name.season}:${f.name.episode}' : 'm:${m.tmdbId}');
          }
        }
      }
      // Dazu, was in Trakt eingetragen ist (auch von anderen Diensten), ohne Doppelte.
      for (final s in await kino.traktRecent(DateTime.now())) {
        if (moveDateKey(s.at) == moveDateKey(day) && !own.contains(s.key)) films[s.title] = 100;
      }
    } on Object {
      _log.fine('Filme nicht lesbar');
    }
    try {
      final lib = PdfLibrary.instance;
      await lib.load();
      for (final b in lib.books) {
        final at = lib.lastOpened[b.key];
        final f = lib.readFraction(b);
        if (at != null && f != null && same(at)) reads[b.title] = (f * 100).round();
      }
    } on Object {
      _log.fine('Lesestand nicht lesbar');
    }
    return (films, reads);
  }

  /// Wetter am gespeicherten Heimatort (ohne neue Ortung).
  static Future<DiaryWeather?> _weather(DateTime day) async {
    try {
      final home = jsonDecode(stows.weatherHome.value);
      return await Weather.instance.dayWeather((home['lat'] as num).toDouble(), (home['lon'] as num).toDouble(), day);
    } on Object {
      return null;
    }
  }

  /// Zählt nach jedem Lauf hoch (für die Pokal-Feier).
  static final captured = ValueNotifier(0);
  static var _running = false;
  static DateTime? _last;

  /// Schreibt heute und gestern fort. [force] ohne Wartezeit.
  static Future<void> capture({bool force = false, DateTime? now}) async {
    final at = now ?? DateTime.now();
    if (_running || (!force && _last != null && at.difference(_last!) < const Duration(minutes: 2))) return;
    _running = true;
    _last = at;
    try {
      final repo = MoveService.repo;
      await repo.load();
      final me = PdfStateSync.deviceId;
      for (final day in [DateTime(at.year, at.month, at.day - 1), DateTime(at.year, at.month, at.day)]) {
        final name = '${moveDateKey(day)}.$me.json';
        final old = await _readFile(name);
        final all = await read(day) ?? DayLog();
        final (films, reads) = await _media(day);
        // Das Wetter wird einmal je Tag festgehalten und danach nie mehr geändert.
        var weather = old.weather;
        var weatherAt = old.weatherAt;
        if (all.weather == null) {
          weather = await _weather(day);
          if (weather != null) weatherAt = at.millisecondsSinceEpoch;
        }
        final fresh = DayLog(health: healthOn(repo.state, day), weather: weather, weatherAt: weatherAt, films: films, reads: reads);
        final merged = old.merge(fresh);
        if (merged.isEmpty) continue;
        final everything = all.merge(merged);
        final trophies = [for (final t in trophiesFor(repo.state, day, read: everything.reads.isNotEmpty, film: everything.films.isNotEmpty)) t.id];
        // Der Ort gehört nur zu Pokalen, die gerade erst dazugekommen sind.
        final place = placeFrom(stows.weatherHome.value, day);
        final places = {
          ...old.places,
          if (place != null)
            for (final t in trophies)
              if (!all.trophies.contains(t)) t: (place, at.millisecondsSinceEpoch),
        };
        final next = DayLog(health: {...old.health, ...fresh.health}, weather: merged.weather, weatherAt: merged.weatherAt, films: merged.films, reads: merged.reads, trophies: trophies, places: places);
        final text = jsonEncode(next.toJson());
        if (text != jsonEncode(old.toJson())) await FileManager.writeFile('$folder/$name', utf8.encode(text), awaitWrite: true);
      }
    } on Object catch (e) {
      _log.warning('Tagesbilanz fehlgeschlagen: ${e.runtimeType}');
    } finally {
      _running = false;
      captured.value++;
    }
  }
}
