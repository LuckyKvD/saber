import 'package:saber/data/move/move_config.dart';
import 'package:saber/data/move/move_health.dart';
import 'package:saber/data/move/move_state.dart';

/// Ziele zur Gesundheit; liegen im Bewegungs-Stand und gelten damit auf allen Geräten.
class HealthGoals {
  const HealthGoals({this.steps, this.weight, this.weightStart, this.since, this.sys, this.dia});

  final int? steps, sys, dia;
  final double? weight, weightStart;
  final DateTime? since;

  static const prefix = 'health/goal/';

  factory HealthGoals.of(MoveState s) {
    Object? v(String k) => s.value('$prefix$k');
    return HealthGoals(
      steps: (v('steps') as num?)?.round(),
      weight: (v('weight') as num?)?.toDouble(),
      weightStart: (v('weightStart') as num?)?.toDouble(),
      since: DateTime.tryParse('${v('since') ?? ''}'),
      sys: (v('sys') as num?)?.round(),
      dia: (v('dia') as num?)?.round(),
    );
  }

  Map<String, Object?> toValues() => {
    '${prefix}steps': steps,
    '${prefix}weight': weight,
    '${prefix}weightStart': weightStart,
    '${prefix}since': since == null ? null : moveDateKey(since!),
    '${prefix}sys': sys,
    '${prefix}dia': dia,
  };

  WeightPlan? get plan {
    final start = weightStart, target = weight, from = since;
    return start == null || target == null || from == null || target >= start ? null : WeightPlan(start, target, from);
  }
}

/// Zeitkorridor zum Gewichtsziel: zwischen 5 % in zwölf Monaten und 10 % in sechs Monaten
/// (allgemeine Empfehlung 5–10 % in 6–12 Monaten, keine ärztliche Vorgabe).
class WeightPlan {
  const WeightPlan(this.start, this.target, this.since);

  final double start, target;
  final DateTime since;

  double get _fast => start * 0.10 / 26;
  double get _slow => start * 0.05 / 52;

  int _weeks(double rate) => ((start - target) / rate - 1e-6).ceil();

  DateTime get earliest => DateTime(since.year, since.month, since.day + 7 * _weeks(_fast));
  DateTime get latest => DateTime(since.year, since.month, since.day + 7 * _weeks(_slow));

  /// Gewicht am [day] beim schnellen und beim langsamen Verlauf.
  ({double fast, double slow}) expected(DateTime day) {
    final weeks = day.difference(since).inHours / 24 / 7;
    final w = weeks < 0 ? 0.0 : weeks;
    double at(double rate) {
      final v = start - rate * w;
      return v < target ? target : v;
    }

    return (fast: at(_fast), slow: at(_slow));
  }

  String status(double current, DateTime day) {
    if (current <= target) return 'Ziel erreicht';
    final e = expected(day);
    if (current > e.slow + 0.5) return 'langsamer als der Korridor';
    if (current < e.fast - 0.5) return 'schneller als der Korridor';
    return 'im Korridor';
  }
}

/// Stand eines Ziels für die kleine Anzeige.
class GoalProgress {
  const GoalProgress(this.id, this.progress, this.reached);

  /// steps, bp, weight
  final String id;
  final double progress;
  final bool reached;
}

/// Mittel der letzten sieben Tage, sonst der jüngste Wert.
double? healthWeight(MoveHealth h, DateTime now) => h.average('weight', now)?.value ?? (h.latest('weight', now, within: 60) as num?)?.toDouble();

List<GoalProgress> healthProgress(MoveState state, DateTime now) {
  final g = HealthGoals.of(state);
  final h = MoveHealth(state);
  final out = <GoalProgress>[];
  if (g.steps case final goal? when goal > 0) {
    final n = h.stepsOn(now) ?? 0;
    out.add(GoalProgress('steps', (n / goal).clamp(0.0, 1.0), n >= goal));
  }
  final bp = h.latest('bp', now);
  if (g.sys != null && g.dia != null && bp is List && bp.length >= 2) {
    final sys = (bp[0] as num).toDouble(), dia = (bp[1] as num).toDouble();
    final ok = sys <= g.sys! && dia <= g.dia!;
    final near = [g.sys! / sys, g.dia! / dia].reduce((a, b) => a < b ? a : b);
    out.add(GoalProgress('bp', ok ? 1 : near.clamp(0.0, 0.95), ok));
  }
  final current = healthWeight(h, now);
  if (g.weight != null && current != null) {
    final start = g.weightStart ?? current;
    final done = current <= g.weight!;
    final part = start > g.weight! ? (start - current) / (start - g.weight!) : 0.0;
    out.add(GoalProgress('weight', done ? 1 : part.clamp(0.0, 1.0), done));
  }
  return out;
}

String _n(double v, [int digits = 1]) => v.toStringAsFixed(digits).replaceAll('.', ',');

/// Alles, was die Auswertung zeigt und was nach Bestätigung an die KI geht. Ohne Namen und ohne Termine.
List<String> healthLines(MoveState state, DateTime now) {
  final h = MoveHealth(state);
  final g = HealthGoals.of(state);
  final out = <String>[];
  void value(String label, String type, String Function(double) show, {bool today = true}) {
    final week = h.average(type, now, includeToday: today);
    final month = h.average(type, now, days: 30, includeToday: today);
    if (month == null) return;
    out.add([
      '$label:',
      if (week != null) '7 Tage ${show(week.value)}',
      if (week?.before != null) '(davor ${show(week!.before!)})',
      '· 30 Tage ${show(month.value)}',
      '· ${month.days} Tage mit Werten',
    ].join(' '));
  }

  value('Schritte je Tag', 'steps', (v) => '${v.round()}', today: false);
  value('Schlaf', 'sleep', (v) => '${v ~/ 60} h ${(v % 60).round()} min');
  value('Gewicht', 'weight', (v) => '${_n(v)} kg');
  value('Körperfett', 'fat', (v) => '${_n(v)} %');
  value('Magermasse', 'lean', (v) => '${_n(v)} kg');
  value('Körperwasser', 'water', (v) => '${_n(v)} kg');
  value('Knochenmasse', 'bone', (v) => '${_n(v)} kg');
  value('Grundumsatz', 'bmr', (v) => '${v.round()} kcal');
  final sys = h.average('bp', now), dia = h.average('bp', now, part: 1);
  if (sys != null && dia != null) out.add('Blutdruck: Mittel 7 Tage ${sys.value.round()}/${dia.value.round()} (${sys.days} Tage mit Werten)');
  value('Puls (Tagesmittel)', 'pulse', (v) => '${v.round()}');
  value('Sauerstoff', 'spo2', (v) => '${_n(v)} %');
  value('Körpertemperatur', 'temp', (v) => '${_n(v)} °C');
  value('Ruhepuls', 'rhr', (v) => '${v.round()}');
  value('Herzfrequenzvariabilität', 'hrv', (v) => '${v.round()} ms');
  value('VO2max (geschätzt)', 'vo2', (v) => _n(v));
  value('Atemfrequenz', 'resp', (v) => '${_n(v)} je Minute');
  if (g.steps != null) out.add('Ziel Schritte: ${g.steps} je Tag');
  if (g.sys != null && g.dia != null) out.add('Ziel Blutdruck: höchstens ${g.sys}/${g.dia}');
  if (g.weight != null) {
    final plan = g.plan;
    final current = healthWeight(h, now);
    out.add('Ziel Gewicht: ${_n(g.weight!)} kg'
        '${plan == null ? '' : ', Start ${_n(plan.start)} kg am ${moveDateKey(plan.since)}, Korridor ${moveDateKey(plan.earliest)} bis ${moveDateKey(plan.latest)}'}'
        '${plan == null || current == null ? '' : ', Stand: ${plan.status(current, now)}'}');
  }
  return out;
}

/// Erkannte Runden der letzten 7 und 30 Tage.
List<String> walkLines(MoveHealth health, DateTime now) {
  String sum(int days) {
    var count = 0, meters = 0;
    for (var i = 0; i < days; i++) {
      final v = health.value('walks', DateTime(now.year, now.month, now.day - i));
      if (v is! List) continue;
      for (final w in v) {
        count++;
        if (w is List && w.length > 2 && w[2] is num) meters += (w[2] as num).toInt();
      }
    }
    return count == 0 ? '' : '$count Runden, ${_n(meters / 1000)} km';
  }

  final week = sum(7), month = sum(30);
  return [if (month.isNotEmpty) 'Spaziergänge: 7 Tage ${week.isEmpty ? 'keine' : week} · 30 Tage $month'];
}

/// Alle Aktivitäten der letzten 7 und 30 Tage, je Sportart mit Anzahl, Dauer und Strecke.
List<String> activityLines(MoveHealth health, DateTime now) {
  String sum(int days) {
    final byName = <String, (int, int, int)>{};
    for (var i = 0; i < days; i++) {
      final v = health.value('sport', DateTime(now.year, now.month, now.day - i));
      if (v is! List) continue;
      for (final s in v) {
        if (s is! List || s.length < 4 || s[0] is! num || s[1] is! num || s[2] is! num) continue;
        final old = byName['${s[3]}'] ?? (0, 0, 0);
        byName['${s[3]}'] = (old.$1 + 1, old.$2 + (s[1] as num).toInt() - (s[0] as num).toInt(), old.$3 + (s[2] as num).toInt());
      }
    }
    return [for (final e in byName.entries) '${e.key} ${e.value.$1}×, ${e.value.$2} Min.${e.value.$3 > 0 ? ', ${_n(e.value.$3 / 1000)} km' : ''}'].join('; ');
  }

  final week = sum(7), month = sum(30);
  if (month.isEmpty) return walkLines(health, now);
  return ['Aktivitäten 7 Tage: ${week.isEmpty ? 'keine' : week}', 'Aktivitäten 30 Tage: $month'];
}
