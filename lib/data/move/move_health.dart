import 'package:saber/data/move/gap_finder.dart';
import 'package:saber/data/move/move_config.dart';
import 'package:saber/data/move/move_state.dart';

/// Datengruppen mit je eigener Rangfolge der Quellen.
enum MoveGroup {
  steps('Schritte', ['steps']),
  walks('Spaziergänge, Sport und Strecke', ['walks', 'sport']),
  sleep('Schlaf', ['sleep', 'phases']),
  body('Gewicht und Körperwerte', ['weight', 'fat', 'lean', 'bone', 'water', 'bmr']),
  vitals('Blutdruck, Puls, Sauerstoff, Temperatur', ['bp', 'pulse', 'npulse', 'spo2', 'temp', 'rhr', 'hrv', 'vo2', 'resp']);

  const MoveGroup(this.label, this.types);
  final String label;
  final List<String> types;

  static MoveGroup of(String type) => values.firstWhere((g) => g.types.contains(type), orElse: () => MoveGroup.steps);
}

/// Eine Quelle ist immer das Paar Gerät + App.
class MoveSource {
  const MoveSource(this.device, this.app, {this.lastDay = '', this.lastValue});
  final String device, app, lastDay;
  final Object? lastValue;
  String get id => '$device|$app';
}

/// Eine erkannte Runde: Beginn und Ende in Minuten, Strecke in Metern (0 = unbekannt).
class MoveWalk {
  const MoveWalk(this.date, this.start, this.end, this.meters);
  final DateTime date;
  final int start, end, meters;
}

/// Mittelwert eines Zeitraums und des Zeitraums davor; `null`, wenn es keine Werte gibt.
class MoveAverage {
  const MoveAverage(this.value, this.before, this.days);
  final double value;
  final double? before;
  final int days;
}

double _magnitude(Object? v) => v is num
    ? v.toDouble()
    : v is List
    ? v.fold(0, (m, e) => m + (e is List && e.length > 2 && e[2] is num ? (e[2] as num).toDouble() : 1))
    : 0;

/// Liest aus dem Bewegungs-Stand, je Tag und Datenart genau eine Quelle. Werte werden nie addiert.
class MoveHealth {
  MoveHealth(this.state) {
    for (final e in state.withPrefix(MoveState.dayPrefix).entries) {
      final p = e.key.split('/');
      if (p.length != 4 || e.value == null) continue;
      ((_days[p[1]] ??= {})[p[0]] ??= []).add((device: p[2], app: p[3], value: e.value!));
    }
  }

  final MoveState state;

  /// Art → Datum → Werte je Quelle.
  final _days = <String, Map<String, List<({String device, String app, Object value})>>>{};

  bool get isEmpty => _days.isEmpty;

  /// Von Hand nachgetragene Werte: gelten an ihrem Tag vor allen Messungen.
  static const manual = 'manuell';

  static String key(String date, String type, String device, String app) => '${MoveState.dayPrefix}$date/$type/$device/$app';

  List<String> configured(MoveGroup g) => [for (final s in (state.value('src/${g.name}') as List? ?? const [])) '$s'];

  String appLabel(String app) => app == manual ? 'Nachgetragen' : '${state.value('applabel/$app') ?? app}';

  int _rank(List<String> order, String id) {
    final i = order.indexOf(id);
    return i < 0 ? order.length : i;
  }

  /// Alle bekannten Quellen einer Gruppe in der geltenden Rangfolge.
  List<MoveSource> sources(MoveGroup g) {
    final found = <String, MoveSource>{};
    for (final type in g.types) {
      for (final day in (_days[type] ?? const <String, List<({String device, String app, Object value})>>{}).entries) {
        for (final v in day.value) {
          if (v.app == manual) continue;
          final old = found['${v.device}|${v.app}'];
          if (old == null || day.key.compareTo(old.lastDay) > 0) {
            found['${v.device}|${v.app}'] = MoveSource(v.device, v.app, lastDay: day.key, lastValue: v.value);
          }
        }
      }
    }
    final order = configured(g);
    final main = state.mainDevice;
    return found.values.toList()..sort((a, b) {
      final r = _rank(order, a.id).compareTo(_rank(order, b.id));
      if (r != 0) return r;
      if ((a.device == main) != (b.device == main)) return a.device == main ? -1 : 1;
      return a.id.compareTo(b.id);
    });
  }

  /// Wert eines Tages aus der ranghöchsten Quelle, die an dem Tag etwas geliefert hat.
  /// Ohne eigene Wahl: Hauptgerät zuerst, dort der größte Wert.
  Object? value(String type, DateTime date) => chosen(type, date)?.value;

  /// Wie [value], mit Gerät und App, von denen der Wert stammt.
  ({String device, String app, Object value})? chosen(String type, DateTime date) {
    final list = _days[type]?[moveDateKey(date)];
    if (list == null || list.isEmpty) return null;
    final order = configured(MoveGroup.of(type));
    final main = state.mainDevice;
    final sorted = [...list]..sort((a, b) {
      if ((a.app == manual) != (b.app == manual)) return a.app == manual ? -1 : 1;
      final r = _rank(order, '${a.device}|${a.app}').compareTo(_rank(order, '${b.device}|${b.app}'));
      if (r != 0) return r;
      if ((a.device == main) != (b.device == main)) return a.device == main ? -1 : 1;
      final m = _magnitude(b.value).compareTo(_magnitude(a.value));
      return m != 0 ? m : '${a.device}|${a.app}'.compareTo('${b.device}|${b.app}');
    });
    return sorted.first;
  }

  int? stepsOn(DateTime date) => (value('steps', date) as num?)?.round();

  /// Alle Tage, zu denen es Werte dieser Art gibt.
  Iterable<DateTime> daysOf(String type) => [for (final k in _days[type]?.keys ?? const <String>[]) ?DateTime.tryParse(k)];

  List<MoveWalk> walks(DateTime date) => [
    for (final w in (value('walks', date) as List? ?? const []))
      if (w is List && w.length >= 3) MoveWalk(date, (w[0] as num).toInt(), (w[1] as num).toInt(), (w[2] as num).toInt()),
  ];

  /// Jüngster Wert bis [now], höchstens [within] Tage alt.
  Object? latest(String type, DateTime now, {int within = 14}) {
    for (var i = 0; i < within; i++) {
      final v = value(type, DateTime(now.year, now.month, now.day - i));
      if (v != null) return v;
    }
    return null;
  }

  /// Mittel der letzten [days] Tage (mit heute) und der [days] Tage davor. [part] wählt bei Paaren (Blutdruck) den Teil.
  MoveAverage? average(String type, DateTime now, {int days = 7, int part = 0, bool includeToday = true}) {
    ({double sum, int n}) span(int from) {
      var sum = 0.0;
      var n = 0;
      for (var i = from; i < from + days; i++) {
        final v = value(type, DateTime(now.year, now.month, now.day - i));
        final x = v is num
            ? v.toDouble()
            : v is List && v.length > part && v[part] is num
            ? (v[part] as num).toDouble()
            : null;
        if (x == null) continue;
        sum += x;
        n++;
      }
      return (sum: sum, n: n);
    }

    final offset = includeToday ? 0 : 1;
    final a = span(offset);
    if (a.n == 0) return null;
    final b = span(offset + days);
    return MoveAverage(a.sum / a.n, b.n == 0 ? null : b.sum / b.n, a.n);
  }

  /// Runden je Vorhaben mit Strecke zwischen [from] (mit) und [to] (ohne).
  /// `sure`: mindestens 90 % der Strecke. `ask`: unsicher, wird nachgefragt.
  ({Map<String, List<DateTime>> sure, List<(String, MoveWalk)> ask}) recognize(DateTime from, DateTime to) {
    final goals = [for (final g in state.goals) if ((g.distanceKm ?? 0) > 0) g]..sort((a, b) => b.distanceKm!.compareTo(a.distanceKm!));
    final sure = <String, List<DateTime>>{};
    final ask = <(String, MoveWalk)>[];
    for (var d = from; d.isBefore(to); d = DateTime(d.year, d.month, d.day + 1)) {
      final day = walks(d);
      if (day.isEmpty) continue;
      final used = <MoveWalk>{};
      for (final g in goals) {
        final need = g.distanceKm! * 1000;
        final hit = day.where((w) => !used.contains(w) && w.meters >= need * 0.9).firstOrNull;
        if (hit != null) {
          used.add(hit);
          if (state.value('nowalk/${g.id}/${moveDateKey(d)}') != true) (sure[g.id] ??= []).add(d);
          continue;
        }
        final maybe = day
            .where((w) => !used.contains(w) && (w.meters >= need * 0.7 || (w.meters == 0 && w.end - w.start >= (g.duration ?? 100000) * 0.8)))
            .firstOrNull;
        if (maybe == null) continue;
        used.add(maybe);
        final key = '${g.id}/${moveDateKey(d)}';
        if (state.value('done/$key') != true && state.value('nowalk/$key') != true) ask.add((g.id, maybe));
      }
    }
    return (sure: sure, ask: ask);
  }

  /// Gemessenes Tempo (km/h, Mitte der letzten Runden), wenn es spürbar vom eingestellten abweicht.
  double? paceSuggestion(MoveGoal g, DateTime now) {
    if ((g.distanceKm ?? 0) <= 0) return null;
    final speeds = <double>[];
    for (var i = 0; i < 60 && speeds.length < 5; i++) {
      for (final w in walks(DateTime(now.year, now.month, now.day - i))) {
        final minutes = w.end - w.start;
        if (w.meters >= g.distanceKm! * 900 && minutes > 0) speeds.add(w.meters / 1000 / (minutes / 60));
      }
    }
    if (speeds.length < 3) return null;
    speeds.sort();
    final median = double.parse(speeds[speeds.length ~/ 2].toStringAsFixed(1));
    if (median < 2 || median > 15 || (median - g.speedKmh).abs() < 0.3) return null;
    return median;
  }
}
