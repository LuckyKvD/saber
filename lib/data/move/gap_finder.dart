import 'dart:math';

import 'package:saber/data/move/move_config.dart';
import 'package:saber/data/move/move_state.dart';

/// Lückenfinder: reine Rechenlogik ohne Netz, KI oder Oberfläche. Die Uhrzeit kommt von außen.
/// Gerechnet wird je Tag in Uhrzeit-Minuten (0 bis 1440), damit die Zeitumstellung nichts verschiebt.

/// Ein Termin, der Zeit belegt (ohne Titel: für die Lücken reichen die Zeiten).
class MoveBusy {
  const MoveBusy(this.start, this.end, {this.location = false});

  final DateTime start, end;
  final bool location;
}

/// Schon geplante Bewegung. [goal] leer = noch keinem Vorhaben zugeordnet.
class MovePlanned {
  const MovePlanned(this.goal, this.start, this.end);

  final String goal;
  final DateTime start, end;
}

class MoveInput {
  const MoveInput({
    required this.now,
    required this.config,
    this.busy = const [],
    this.planned = const [],
    this.done = const {},
    this.skipped = const {},
    this.holidays = const {},
    this.vacation = const {},
    this.dry,
    this.daylight = defaultDaylight,
  });

  final DateTime now;
  final MoveState config;
  final List<MoveBusy> busy;
  final List<MovePlanned> planned;

  /// Erledigte Male je Vorhaben in dieser Woche.
  final Map<String, List<DateTime>> done;
  final Set<String> skipped;

  /// Datumsschlüssel, an denen die Arbeit ausfällt.
  final Set<String> holidays, vacation;

  /// `null` = kein Wetter bekannt.
  final bool? Function(DateTime start, DateTime end)? dry;

  /// Sonnenauf- und -untergang in Minuten.
  final (int, int) Function(DateTime date) daylight;

  /// Ohne die geplante Bewegung von [start] bis [end] (zum Suchen einer Ersatzzeit).
  MoveInput without(DateTime start, DateTime end) => MoveInput(
    now: now,
    config: config,
    busy: busy,
    planned: [for (final p in planned) if (p.start != start || p.end != end) p],
    done: done,
    skipped: skipped,
    holidays: holidays,
    vacation: vacation,
    dry: dry,
    daylight: daylight,
  );

  DateTime get monday => DateTime(now.year, now.month, now.day - (now.weekday - 1));
  List<DateTime> get week => [for (var i = 0; i < 7; i++) DateTime(monday.year, monday.month, monday.day + i)];
}

/// Grobe Näherung für Mitteleuropa je Monat (Ortszeit), solange keine genauere Angabe vorliegt.
(int, int) defaultDaylight(DateTime d) {
  const table = [(510, 1000), (460, 1050), (405, 1100), (395, 1210), (340, 1260), (320, 1285), (340, 1275), (380, 1225), (425, 1160), (475, 1090), (455, 990), (500, 975)];
  return table[d.month - 1];
}

class MoveSuggestion {
  const MoveSuggestion({required this.goal, required this.start, required this.end, required this.reason, this.onWayHome = false, this.score = 0});

  final String goal, reason;
  final DateTime start, end;
  final bool onWayHome;
  final int score;
}

class MoveGoalPlan {
  const MoveGoalPlan({required this.goal, this.done = 0, this.planned = 0, this.suggestions = const [], this.alternatives = const [], this.message, this.missing, this.skipped = false});

  final MoveGoal goal;
  final int done, planned;
  final List<MoveSuggestion> suggestions, alternatives;

  /// Ehrliche Meldung, wenn nicht alles passt.
  final String? message;

  /// Angabe, die vor dem ersten Vorschlag fehlt.
  final String? missing;
  final bool skipped;
}

typedef Span = (int, int);

int _minuteOn(DateTime date, DateTime t) {
  if (t.isBefore(date)) return 0;
  if (!t.isBefore(DateTime(date.year, date.month, date.day + 1))) return 1440;
  return t.hour * 60 + t.minute;
}

bool _sameDay(DateTime a, DateTime b) => a.year == b.year && a.month == b.month && a.day == b.day;

/// Freie Abschnitte aus belegten.
List<Span> freeSpans(Iterable<Span> busy) {
  final sorted = [for (final b in busy) if (b.$2 > b.$1) (max(0, b.$1), min(1440, b.$2))]..sort((a, b) => a.$1.compareTo(b.$1));
  final out = <Span>[];
  var at = 0;
  for (final b in sorted) {
    if (b.$1 > at) out.add((at, b.$1));
    at = max(at, b.$2);
  }
  if (at < 1440) out.add((at, 1440));
  return out;
}

class MoveDay {
  MoveDay(this.input, this.date);

  final MoveInput input;
  final DateTime date;

  String get key => moveDateKey(date);
  int get buffer => (input.config.value('buffer') as num?)?.toInt() ?? 15;
  int get bufferPlace => (input.config.value('bufferPlace') as num?)?.toInt() ?? buffer;

  /// Arbeitstag, falls heute gearbeitet wird.
  MoveWorkDay? get work {
    if (input.holidays.contains(key) || input.vacation.contains(key)) return null;
    final w = input.config.workOn(date);
    return w == null || w.free ? null : w;
  }

  /// Belegte Zeiten. Mit [onWayHome] ohne den normalen Heimweg (er steckt im Vorschlag).
  List<Span> busy({bool onWayHome = false, bool withWork = true}) {
    final rest = input.config.rest(date.weekday);
    final w = withWork ? work : null;
    final nextDay = DateTime(date.year, date.month, date.day + 1);
    return [
      (0, rest.earliest),
      (rest.latest, 1440),
      if (w != null) (w.start - w.commuteTo, onWayHome ? w.end : w.end + w.commuteBack),
      for (final b in input.config.blocks)
        if (b.weekdays.contains(date.weekday)) (b.start, b.end),
      for (final e in input.busy)
        if (e.start.isBefore(nextDay) && e.end.isAfter(date))
          (_minuteOn(date, e.start) - (e.location ? bufferPlace : buffer), _minuteOn(date, e.end) + (e.location ? bufferPlace : buffer)),
      for (final p in input.planned)
        if (_sameDay(p.start, date)) (_minuteOn(date, p.start), _minuteOn(date, p.end)),
    ];
  }

  int get freeMinutes => freeSpans(busy()).fold(0, (m, s) => m + s.$2 - s.$1);

  static const eveningFrom = 18 * 60;

  /// Abend durch Termine oder geplante Bewegung belegt.
  bool get eveningTaken {
    final nextDay = DateTime(date.year, date.month, date.day + 1);
    bool hits(DateTime a, DateTime b) => a.isBefore(nextDay) && b.isAfter(date) && _minuteOn(date, b) > eveningFrom;
    return input.busy.any((e) => hits(e.start, e.end)) || input.planned.any((p) => hits(p.start, p.end));
  }
}

const _noonFrom = 690, _noonTo = 840;

bool _inSlot(MoveSlot s, int start) => switch (s) {
  MoveSlot.morning => start < 660,
  MoveSlot.noon => start >= _noonFrom && start <= _noonTo,
  MoveSlot.evening => start >= 1020,
};

/// Alle möglichen Zeiten eines Vorhabens an einem Tag, die beste zuerst.
List<MoveSuggestion> moveCandidates(MoveInput input, DateTime date, MoveGoal goal) {
  final duration = goal.duration;
  if (duration == null || duration <= 0 || date.isBefore(DateTime(input.now.year, input.now.month, input.now.day))) return const [];
  final day = MoveDay(input, date);
  final from = goal.wayFromHome ?? 0;
  final total = from + duration + goal.changeMin + from;
  final share = ((input.config.value('share') as num?)?.toInt() ?? 50) / 100;
  final limit = (day.freeMinutes * share).floor();
  final earliestNow = _sameDay(date, input.now) ? input.now.hour * 60 + input.now.minute + 15 : 0;
  final (rise, set) = input.daylight(date);
  final out = <MoveSuggestion>[];

  void add(int start, int length, int added, {required bool way, required int trainingAt, required List<Span> free}) {
    final end = start + length;
    if (start < earliestNow || added > limit) return;
    if (!free.any((s) => start >= s.$1 && end <= s.$2)) return;
    if (goal.openFrom != null && trainingAt < goal.openFrom!) return;
    if (goal.openTo != null && trainingAt + duration > goal.openTo!) return;
    if (goal.daylight && (start < rise || end > set)) return;
    final a = DateTime(date.year, date.month, date.day, 0, start);
    final b = DateTime(date.year, date.month, date.day, 0, end);
    final dry = goal.outdoor ? input.dry?.call(a, b) : null;
    var score = 100;
    if (way) score += 40;
    if (goal.slots.any((s) => _inSlot(s, start))) score += 30;
    if (dry == true) score += 20;
    if (dry == false) score -= 50;
    if (goal.outdoor && start >= rise && end <= set) score += 10;
    final w = day.work;
    final why = [
      if (way) 'auf dem Heimweg' else if (w != null && start >= w.end + w.commuteBack && start <= w.end + w.commuteBack + 30) 'direkt nach der Arbeit' else if (w == null) 'arbeitsfreier Tag' else if (start >= _noonFrom && start <= _noonTo) 'in der Mittagszeit' else if (end <= w.start) 'vor der Arbeit' else 'freie Lücke',
      if (dry == true) 'trocken',
      if (dry == false) 'Regen möglich',
      if (end <= MoveDay.eveningFrom && !day.eveningTaken) 'Abend danach frei',
    ];
    out.add(MoveSuggestion(goal: goal.id, start: a, end: b, onWayHome: way, score: score, reason: '${moveWeekdays[date.weekday - 1]} ${moveClock(start)}, ${why.join(', ')}'));
  }

  final normal = freeSpans(day.busy());
  for (final span in normal) {
    final starts = <int>{
      for (var s = _up(max(span.$1, earliestNow)); s + total <= span.$2; s += 30) s,
      // Passt die Lücke nur knapp, zählt ihr genauer Anfang.
      max(span.$1, earliestNow),
      if (goal.daylight) max(rise, span.$1),
      if (goal.openFrom != null) max(goal.openFrom! - from, span.$1),
    };
    for (final s in starts) {
      add(s, total, total, way: false, trainingAt: s + from, free: normal);
    }
  }

  final w = day.work;
  if (goal.onWayHome && w != null && w.commuteBack > 0 && goal.wayFromWork != null && goal.wayFromHome != null) {
    final length = goal.wayFromWork! + duration + goal.changeMin + goal.wayFromHome!;
    add(w.end, length, max(0, length - w.commuteBack), way: true, trainingAt: w.end + goal.wayFromWork!, free: freeSpans(day.busy(onWayHome: true)));
  }
  out.sort((a, b) => a.score != b.score ? b.score.compareTo(a.score) : a.start.compareTo(b.start));
  return out;
}

int _up(int m) => ((m + 4) ~/ 5) * 5;

/// Vorschläge für die Woche von [input.now].
List<MoveGoalPlan> planWeek(MoveInput input) {
  final config = input.config;
  final goals = [...config.goals]..sort((a, b) => (b.duration ?? 0).compareTo(a.duration ?? 0));
  final week = input.week;
  bool inWeek(DateTime d) => !d.isBefore(week.first) && d.isBefore(DateTime(week.last.year, week.last.month, week.last.day + 1));

  final takenDays = <String>{for (final p in input.planned) if (inWeek(p.start)) moveDateKey(p.start), for (final l in input.done.values) for (final d in l) if (inWeek(d)) moveDateKey(d)};
  final goalDays = <String, Set<int>>{
    for (final g in goals)
      g.id: {for (final p in input.planned) if (p.goal == g.id && inWeek(p.start)) p.start.weekday, for (final d in input.done[g.id] ?? const <DateTime>[]) if (inWeek(d)) d.weekday},
  };
  var freeEvenings = [for (final d in week) if (!MoveDay(input, d).eveningTaken) d].length;

  final out = <MoveGoalPlan>[];
  for (final g in goals) {
    final done = [for (final d in input.done[g.id] ?? const <DateTime>[]) if (inWeek(d)) d];
    // Ein Haken und ein geplanter Termin am selben Tag zählen als eine Einheit.
    // Vergangenes ohne Haken zählt nicht: Feder sucht dann still eine neue Zeit.
    final planned = [for (final p in input.planned) if (p.goal == g.id && inWeek(p.start) && p.end.isAfter(input.now) && !done.any((d) => _sameDay(d, p.start))) p].length;
    final need = max(0, g.perWeek - done.length - planned);
    if (input.skipped.contains(g.id)) {
      out.add(MoveGoalPlan(goal: g, done: done.length, planned: planned, skipped: true));
      continue;
    }
    final missing = g.duration == null ? 'Dauer' : (g.onWayHome && (g.wayFromHome == null || g.wayFromWork == null) ? 'Wege von zu Hause und von der Arbeit' : null);
    if (missing != null) {
      out.add(MoveGoalPlan(goal: g, done: done.length, planned: planned, missing: missing));
      continue;
    }
    // Je Tag die beste Zeit.
    final best = <MoveSuggestion>[
      for (final d in week)
        if (!takenDays.contains(moveDateKey(d))) ?moveCandidates(input, d, g).firstOrNull,
    ];
    final chosen = <MoveSuggestion>[];
    while (chosen.length < need) {
      MoveSuggestion? pick;
      var pickScore = -1 << 30;
      for (final c in best) {
        if (takenDays.contains(moveDateKey(c.start))) continue;
        final evening = c.end.hour * 60 + c.end.minute > MoveDay.eveningFrom;
        final costsEvening = evening && !MoveDay(input, DateTime(c.start.year, c.start.month, c.start.day)).eveningTaken;
        if (costsEvening && freeEvenings - 1 < config.freeEvenings) continue;
        final wd = c.start.weekday;
        final adjacent = g.outdoor && goalDays[g.id]!.any((o) => (o - wd).abs() == 1);
        final score = c.score - (adjacent ? 60 : 0) - wd;
        if (score > pickScore) {
          pick = c;
          pickScore = score;
        }
      }
      if (pick == null) break;
      chosen.add(pick);
      takenDays.add(moveDateKey(pick.start));
      goalDays[g.id]!.add(pick.start.weekday);
      if (pick.end.hour * 60 + pick.end.minute > MoveDay.eveningFrom && !MoveDay(input, DateTime(pick.start.year, pick.start.month, pick.start.day)).eveningTaken) freeEvenings--;
    }
    chosen.sort((a, b) => a.start.compareTo(b.start));
    String? message;
    if (chosen.length < need) {
      final fits = chosen.length + planned;
      message = fits == 0 && done.isEmpty
          ? 'Diese Woche ist kein Platz dafür. Geschützte Zeiten bleiben frei.'
          : 'Diese Woche ist nur noch Platz für ${chosen.length} von $need.';
    }
    out.add(MoveGoalPlan(
      goal: g,
      done: done.length,
      planned: planned,
      suggestions: chosen.take(3).toList(),
      alternatives: [for (final c in best) if (!chosen.contains(c)) c]..sort((a, b) => b.score.compareTo(a.score)),
      message: message,
    ));
  }
  return out;
}

/// Kurze Gehzeit für heute, wenn zum Schrittziel noch etwas fehlt und keine Runde ansteht.
MoveSuggestion? stepGap(MoveInput input, {required int steps, required int goal}) {
  final today = DateTime(input.now.year, input.now.month, input.now.day);
  final rest = goal - steps;
  if (rest <= 0) return null;
  final walks = {for (final g in input.config.goals) if (g.distanceKm != null) g.id};
  if (input.planned.any((p) => walks.contains(p.goal) && _sameDay(p.start, today))) return null;
  if (walks.any((id) => (input.done[id] ?? const []).any((d) => _sameDay(d, today)))) return null;
  final perMinute = (input.config.value('stepsPerMinute') as num?)?.toInt() ?? 100;
  final minutes = (rest / perMinute).ceil().clamp(10, 30);
  final now = _up(input.now.hour * 60 + input.now.minute + 5);
  MoveSuggestion at(int s) => MoveSuggestion(
    goal: '',
    start: DateTime(today.year, today.month, today.day, 0, s),
    end: DateTime(today.year, today.month, today.day, 0, s + minutes),
    reason: '$minutes Minuten Gehen um ${moveClock(s)}',
  );
  final free = freeSpans(MoveDay(input, today).busy());
  // Mittags darf es auch während der Arbeit sein; Termine und geschützte Zeiten bleiben tabu.
  for (final s in freeSpans(MoveDay(input, today).busy(withWork: false))) {
    final a = max(max(s.$1, 720), now);
    if (a + minutes <= min(s.$2, _noonTo)) return at(a);
  }
  for (final s in free) {
    final a = max(s.$1, now);
    if (a + minutes <= s.$2) return at(a);
  }
  return null;
}
