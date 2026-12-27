import 'dart:convert';

import 'package:android_intent_plus/android_intent.dart';
import 'package:logging/logging.dart';
import 'package:saber/data/notify/notice_background.dart';
import 'package:saber/data/notify/notice_platform.dart';
import 'package:saber/data/notify/notices.dart';
import 'package:saber/data/notify/popup_rules.dart';
import 'package:saber/data/prefs.dart';
import 'package:saber/data/weather/weather_places.dart';
import 'package:saber/data/weather/weather_service.dart';

final _log = Logger('WeatherWarnings');

/// Name des Hintergrundauftrags für die Wetterwarnungen.
const weatherTaskName = 'feder-weather';

/// Feste Id der Sammelmeldung (Mail hat 2).
const weatherNoticeId = 3;

/// Frost ab dieser Lufttemperatur (2 m Höhe): knapp über 0 °C kann am Boden schon Frost sein.
const frostLimit = 2.0;

/// Regen ab dieser Regenwahrscheinlichkeit in den nächsten drei Stunden.
const rainLimit = 40;

/// Ab diesem Unterschied der Höchstwerte von heute und morgen gilt es als Wetterwechsel.
const changeLimit = 8.0;

/// Ergebnis der Prüfung einer Vorhersage.
class WxWarn {
  const WxWarn({this.frostLow, this.frostAt, this.rainPct, this.rainAt, this.change});

  /// Höchstwert morgen minus heute, wenn der Unterschied mindestens [changeLimit] beträgt.
  final double? change;

  /// Tiefste Temperatur der nächsten 24 Stunden, wenn sie höchstens [frostLimit] beträgt.
  final double? frostLow;
  final DateTime? frostAt;

  /// Höchste Regenwahrscheinlichkeit der nächsten drei Stunden, wenn sie mindestens [rainLimit] beträgt.
  final int? rainPct;
  final DateTime? rainAt;

  bool get frost => frostLow != null;
  bool get rain => rainPct != null;
}

/// Prüft die Vorhersage ab der vollen Stunde von [now]: Frost in den nächsten 24 Stunden,
/// Regen in den nächsten 3 Stunden (die Stunde von [now] und drei weitere).
WxWarn assessWarn(WxForecast f, DateTime now) {
  final start = DateTime(now.year, now.month, now.day, now.hour);
  double? low;
  DateTime? lowAt;
  int? rainMax;
  DateTime? rainAt;
  for (var i = 0; i < f.times.length; i++) {
    final t = f.times[i];
    final h = t.difference(start).inHours;
    if (t.isBefore(start) || h > 24) continue;
    if (h < 24 && (low == null || f.temps[i] < low)) {
      low = f.temps[i];
      lowAt = t;
    }
    if (h <= 3 && i < f.rain.length && (rainMax == null || f.rain[i] > rainMax)) {
      rainMax = f.rain[i];
      rainAt = t;
    }
  }
  // Nur vergleichen, wenn beide Tage weitgehend vorliegen.
  double? high(DateTime d) {
    final v = [
      for (var i = 0; i < f.times.length; i++)
        if (f.times[i].year == d.year && f.times[i].month == d.month && f.times[i].day == d.day) f.temps[i],
    ];
    return v.length < 12 ? null : v.reduce((a, b) => a > b ? a : b);
  }

  final today = high(now), tomorrow = high(DateTime(now.year, now.month, now.day + 1));
  final diff = today == null || tomorrow == null ? null : tomorrow - today;
  return WxWarn(
    change: diff != null && diff.abs() >= changeLimit ? diff : null,
    frostLow: low != null && low <= frostLimit ? low : null,
    frostAt: low != null && low <= frostLimit ? lowAt : null,
    rainPct: rainMax != null && rainMax >= rainLimit ? rainMax : null,
    rainAt: rainMax != null && rainMax >= rainLimit ? rainAt : null,
  );
}

typedef WarnItem = ({String key, String name, WxWarn warn});

/// Was gemeldet wird und der neue Merkzettel (damit nicht ständig dasselbe gemeldet wird).
class WarnPlan {
  const WarnPlan({this.title, this.lines = const [], this.homeTitle, this.homeLines = const [], this.state = const {}});

  final String? title;
  final List<String> lines;

  /// Nur die Zeilen für den Standort (für das Fenster in der Mitte) mit passender Überschrift.
  final String? homeTitle;
  final List<String> homeLines;
  final Map<String, Object?> state;

  bool get any => title != null;
}

String _hh(DateTime? t) => t == null ? '' : '${t.hour} Uhr';

String _day(DateTime d) => '${d.year}-${d.month}-${d.day}';

/// Entscheidet, was gemeldet wird. Regeln: nachts (22 bis 7 Uhr) nie; Frost höchstens einmal je Tag und Ort
/// und erst ab 14 Uhr (dann ist die kommende Nacht gemeint); Regen je Ort höchstens alle 6 Stunden.
/// Alle Orte zusammen ergeben eine Meldung.
WarnPlan planWarnings(DateTime now, List<WarnItem> items, Map<String, Object?> state, {String? homeKey}) {
  if (now.hour < 7 || now.hour >= 22) return WarnPlan(state: state);
  final next = {...state};
  final lines = <String>[];
  final homeLines = <String>[];
  var anyFrost = false, anyRain = false, homeFrost = false, homeRain = false;
  for (final it in items) {
    final st = <String, Object?>{...?(state[it.key] as Map?)?.cast<String, Object?>()};
    final parts = <String>[];
    var f = false, r = false;
    final change = it.warn.change;
    if (change != null && now.hour >= 14 && st['c'] != _day(now)) {
      parts.add('morgen ${change.abs().round()}° ${change > 0 ? 'wärmer' : 'kälter'}');
      st['c'] = _day(now);
    }
    if (it.warn.frost && now.hour >= 14 && st['f'] != _day(now)) {
      parts.add('Frost ${it.warn.frostLow!.round()}° gegen ${_hh(it.warn.frostAt)}');
      st['f'] = _day(now);
      anyFrost = f = true;
    }
    if (it.warn.rain) {
      final last = (st['r'] as num?)?.toInt();
      if (last == null || now.millisecondsSinceEpoch - last >= const Duration(hours: 6).inMilliseconds) {
        parts.add('Regen ${it.warn.rainPct} % gegen ${_hh(it.warn.rainAt)}');
        st['r'] = now.millisecondsSinceEpoch;
        anyRain = r = true;
      }
    }
    if (parts.isNotEmpty) {
      lines.add('${it.name}: ${parts.join(', ')}');
      if (it.key == homeKey) {
        homeLines.add('${it.name}: ${parts.join(', ')}');
        homeFrost = f;
        homeRain = r;
      }
      next[it.key] = st;
    }
  }
  if (lines.isEmpty) return WarnPlan(state: state);
  String name(bool fr, bool re) => fr && re ? 'Frost- und Regenwarnung' : (fr ? 'Frostwarnung' : (re ? 'Regenwarnung' : 'Wetterwechsel'));
  return WarnPlan(title: name(anyFrost, anyRain), lines: lines, homeTitle: homeLines.isEmpty ? null : name(homeFrost, homeRain), homeLines: homeLines, state: next);
}

/// Hintergrundlauf: Vorhersagen aller gemerkten Orte (und des letzten Standorts) prüfen und warnen.
/// `false` = WorkManager soll später erneut versuchen.
Future<bool> runWeatherBackground() async {
  try {
    await prepareNoticeIsolate();
    await Future.wait([
      stows.weatherPlaces.waitUntilRead(),
      stows.weatherWarn.waitUntilRead(),
      stows.weatherWarned.waitUntilRead(),
      stows.weatherHome.waitUntilRead(),
    ]);
    if (!Weather.supported || !stows.weatherWarn.value) return true;
    final targets = <({String key, String name, double lat, double lon})>[
      for (final p in WxPlaces.load()) (key: p.key, name: p.name, lat: p.lat, lon: p.lon),
    ];
    final home = homeTarget(stows.weatherHome.value);
    if (home != null && !targets.any((t) => t.key == home.key)) targets.add(home);
    if (targets.isEmpty) return true;
    final items = <WarnItem>[];
    for (final t in targets) {
      final f = await Weather.instance.forecastFor(t.lat, t.lon, ttl: const Duration(minutes: 30));
      if (f != null) items.add((key: t.key, name: t.name, warn: assessWarn(f, DateTime.now())));
    }
    Map<String, Object?> state;
    try {
      final raw = stows.weatherWarned.value;
      state = raw.isEmpty ? {} : (jsonDecode(raw) as Map).cast<String, Object?>();
    } on Object {
      state = {};
    }
    final plan = planWarnings(DateTime.now(), items, state, homeKey: home?.key);
    if (!plan.any) return true;
    stows.weatherWarned.value = jsonEncode(plan.state);
    final platform = Notices.instance.platform;
    await platform.init();
    await platform.show(
      NoticeRequest(
        id: weatherNoticeId,
        title: plan.title!,
        body: plan.lines.first,
        lines: plan.lines,
        channel: NoticeChannel.weather,
        payload: const {'k': 'w'},
      ),
    );
    await PopupRules.load();
    if (plan.homeLines.isNotEmpty && PopupRules.allows(PopupKind.weather)) await _showCenterWindow(plan.homeTitle!, plan.homeLines);
    return true;
  } on Object catch (e, st) {
    _log.warning('Wetterwarnung im Hintergrund fehlgeschlagen: $e', e, st);
    return false;
  }
}

/// Fenster in der Mitte über allen Apps (nur Standort). Der Android-Empfänger prüft selbst
/// „Nicht stören“ und die Freigabe „Über anderen Apps einblenden“ und tut sonst nichts.
Future<void> _showCenterWindow(String title, List<String> lines) async {
  try {
    await AndroidIntent(
      action: 'com.adilhanney.saber.WEATHER_ALERT',
      package: 'de.luckykvd.feder',
      componentName: 'com.adilhanney.saber.WeatherAlertReceiver',
      arguments: {'title': title, 'lines': lines},
    ).sendBroadcast();
  } on Object catch (e) {
    _log.warning('Warnfenster nicht gesendet: $e');
  }
}

/// Der letzte Standort aus den Einstellungen (JSON mit lat, lon, p) als Warn-Ziel.
({String key, String name, double lat, double lon})? homeTarget(String raw) {
  if (raw.isEmpty) return null;
  try {
    final m = jsonDecode(raw);
    if (m is! Map) return null;
    final la = m['lat'], lo = m['lon'];
    if (la is! num || lo is! num) return null;
    final p = m['p'];
    final name = p is String && p.trim().isNotEmpty ? p.trim() : 'Standort';
    return (key: '${la.toDouble().toStringAsFixed(2)},${lo.toDouble().toStringAsFixed(2)}', name: name, lat: la.toDouble(), lon: lo.toDouble());
  } on Object {
    return null;
  }
}
