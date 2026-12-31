import 'package:saber/data/ai/ai_briefing.dart';
import 'package:saber/data/move/calendar_busy.dart';
import 'package:saber/data/move/gap_finder.dart';
import 'package:saber/data/move/move_config.dart';
import 'package:saber/data/move/health_rest.dart';
import 'package:saber/data/move/move_health.dart';
import 'package:saber/data/move/move_state.dart';

/// Haken und erkannte Runden zusammen; je Vorhaben und Tag höchstens einmal.
Map<String, List<DateTime>> moveAllDone(MoveState state, DateTime from, DateTime to) {
  final out = <String, Map<String, DateTime>>{};
  void add(String goal, DateTime d) => (out[goal] ??= {})[moveDateKey(d)] = d;
  moveDone(state).forEach((goal, days) {
    for (final d in days) {
      add(goal, d);
    }
  });
  MoveHealth(state).recognize(from, to).sure.forEach((goal, days) {
    for (final d in days) {
      add(goal, d);
    }
  });
  return {for (final e in out.entries) e.key: e.value.values.toList()..sort()};
}

/// Der Beitrag von „Bewegung“ zum Briefing. Alles wird in Feder gerechnet, ohne KI.
class MoveReport {
  const MoveReport({required this.movement, this.health, this.aiMovement = const [], this.aiHealth = const []});

  /// Abschnitt „Bewegung“.
  final BriefingSection movement;

  /// Abschnitt „Gesundheit“: eingeklappt, wird weder gespeichert noch gemeldet.
  final BriefingSection? health;

  /// Zeilen für die KI: nur Summen und freie Zeitfenster bzw. Durchschnitte. Keine Terminnamen, keine Blocknamen.
  final List<String> aiMovement, aiHealth;
}

const _days = ['Mo', 'Di', 'Mi', 'Do', 'Fr', 'Sa', 'So'];
const _adverbs = ['montags', 'dienstags', 'mittwochs', 'donnerstags', 'freitags', 'samstags', 'sonntags'];

String _slot(DateTime a, DateTime b) => '${_days[a.weekday - 1]} ${moveClock(a.hour * 60 + a.minute)}–${moveClock(b.hour * 60 + b.minute)}';

String _duration(double minutes) {
  final m = minutes.round();
  return '${m ~/ 60} h ${(m % 60).toString().padLeft(2, '0')} min';
}

String _number(double v, int digits) => v.toStringAsFixed(digits).replaceAll('.', ',');

/// [suggestions] und [planned] stammen aus der Wochenberechnung.
MoveReport buildMoveReport({
  required BriefingRange range,
  required DateTime now,
  required MoveState state,
  List<MoveGoalPlan> plans = const [],
  List<MoveEntry> planned = const [],
  int stepsGoal = 10000,
}) {
  final health = MoveHealth(state);
  final today = DateTime(now.year, now.month, now.day);
  final rows = <BriefingRow>[];
  final ai = <String>[];
  void row(String lead, String text, {String trail = '', bool aiToo = true}) {
    rows.add(BriefingRow(lead, text, trail: trail));
    if (aiToo) ai.add([lead, text, trail].where((e) => e.isNotEmpty && e.runes.first < 0x2000).join(' '));
  }

  String goalName(String id) => state.goals.where((g) => g.id == id).firstOrNull?.name ?? 'Bewegung';

  final steps = health.stepsOn(today);
  if (range == BriefingRange.day && steps != null) row('👣', 'Schritte heute bisher: $steps von $stepsGoal');
  if (range == BriefingRange.day) {
    if (restHint(state, now) case final hint?) row('🛌', hint);
  }
  for (final p in plans) {
    row('🎯', '${p.goal.name}: ${p.done} von ${p.goal.perWeek} diese Woche${p.planned > 0 ? ', ${p.planned} geplant' : ''}');
    if (p.message != null) row('', '${p.goal.name}: ${p.message}');
  }

  if (range != BriefingRange.day) {
    final count = range == BriefingRange.week ? 7 : 28;
    final from = DateTime(today.year, today.month, today.day - count + 1);
    final done = moveAllDone(state, from, DateTime(today.year, today.month, today.day + 1));
    for (final g in state.goals) {
      final dates = [for (final d in done[g.id] ?? const <DateTime>[]) if (!d.isBefore(from) && !d.isAfter(today)) d];
      if (range == BriefingRange.week) {
        row('↩️', 'Letzte 7 Tage: ${g.name} ${dates.length}×');
      } else {
        // Vier Wochen, älteste zuerst.
        final weeks = [
          for (var w = 3; w >= 0; w--)
            dates.where((d) {
              final age = (today.difference(d).inHours / 24).round();
              return age >= w * 7 && age < (w + 1) * 7;
            }).length,
        ];
        row('↩️', '${g.name} je Woche (letzte 4): ${weeks.join(', ')}');
      }
    }
    final avg = health.average('steps', now, days: count, includeToday: false);
    if (avg != null) row('👣', 'Schritte im Schnitt: ${avg.value.round()} (${avg.days} Tage mit Werten)');
  }

  // Kommende Zeiten: Geplantes und die besten freien Lücken.
  final until = range == BriefingRange.day ? DateTime(today.year, today.month, today.day + 1) : DateTime(today.year, today.month, today.day + 7);
  final next = [for (final e in planned) if (e.end.isAfter(now) && e.start.isBefore(until)) e]..sort((a, b) => a.start.compareTo(b.start));
  for (final e in next) {
    row('📌', 'Geplant: ${_slot(e.start, e.end)} ${goalName(e.goal)}');
  }
  final free = [
    for (final p in plans)
      for (final s in p.suggestions)
        if (s.end.isAfter(now) && s.start.isBefore(until)) (p.goal.name, s),
  ]..sort((a, b) => b.$2.score.compareTo(a.$2.score));
  for (final f in free.take(range == BriefingRange.day ? 1 : 3)) {
    row('💡', 'Freie Zeit: ${_slot(f.$2.start, f.$2.end)} ${f.$1}');
  }

  if (range == BriefingRange.month) {
    final from = DateTime(today.year, today.month, today.day - 55);
    final all = moveAllDone(state, from, DateTime(today.year, today.month, today.day + 1));
    final byDay = List.filled(7, 0);
    for (final l in all.values) {
      for (final d in l) {
        if (!d.isBefore(from) && !d.isAfter(today)) byDay[d.weekday - 1]++;
      }
    }
    final total = byDay.fold(0, (a, b) => a + b);
    if (total < 6) {
      row('🔎', 'Für ein Muster sind es noch zu wenige Einträge.');
    } else {
      var best = 0;
      for (var i = 1; i < 7; i++) {
        if (byDay[i] > byDay[best]) best = i;
      }
      row('🔎', 'Am häufigsten klappt es ${_adverbs[best]} (${byDay[best]} von $total in 8 Wochen).');
    }
  }

  // Gesundheit
  final span = range == BriefingRange.month ? 30 : 7;
  final healthRows = <BriefingRow>[];
  final aiHealth = <String>[];
  void value(String label, MoveAverage? a, String Function(double) show, {MoveAverage? second}) {
    if (a == null) return;
    String both(double first, double? other) => other == null ? show(first) : '${show(first)}/${show(other)}';
    final text = both(a.value, second?.value);
    final before = a.before == null ? '' : 'davor ${both(a.before!, second?.before)}';
    healthRows.add(BriefingRow(label, text, trail: before));
    aiHealth.add('$label: Mittel $span Tage $text${before.isEmpty ? '' : ', $before'} (${a.days} Tage mit Werten)');
  }

  MoveAverage? avg(String type, {int part = 0, bool includeToday = true}) =>
      health.average(type, now, days: span, part: part, includeToday: includeToday);

  value('Schritte', avg('steps', includeToday: false), (v) => '${v.round()}');
  value('Schlaf', avg('sleep'), _duration);
  value('Gewicht', avg('weight'), (v) => '${_number(v, 1)} kg');
  value('Körperfett', avg('fat'), (v) => '${_number(v, 1)} %');
  value('Magermasse', avg('lean'), (v) => '${_number(v, 1)} kg');
  value('Knochenmasse', avg('bone'), (v) => '${_number(v, 1)} kg');
  value('Körperwasser', avg('water'), (v) => '${_number(v, 1)} kg');
  value('Grundumsatz', avg('bmr'), (v) => '${v.round()} kcal');
  value('Blutdruck', avg('bp'), (v) => '${v.round()}', second: avg('bp', part: 1));
  value('Puls', avg('pulse'), (v) => '${v.round()}');
  value('Sauerstoff', avg('spo2'), (v) => '${_number(v, 1)} %');
  value('Temperatur', avg('temp'), (v) => '${_number(v, 1)} °C');

  return MoveReport(
    movement: BriefingSection('🚶', 'Bewegung', rows, empty: 'Noch nichts erfasst'),
    health: healthRows.isEmpty ? null : BriefingSection('❤️', 'Gesundheit · Mittel $span Tage', healthRows, private: true),
    aiMovement: ai,
    aiHealth: aiHealth,
  );
}
