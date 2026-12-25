import 'package:saber/data/calendar/cal_model.dart';
import 'package:saber/data/calendar/overlays.dart';
import 'package:saber/data/move/gap_finder.dart';
import 'package:saber/data/move/move_config.dart';
import 'package:saber/data/move/move_state.dart';

/// Von Feder übernommene Bewegung (ohne Titel oder Inhalte fremder Termine).
class MovePlan {
  const MovePlan({required this.id, required this.goal, this.start, this.end, this.uid = '', this.task = false, this.made = 0});

  final String id, goal, uid;
  final DateTime? start, end;

  /// Als Aufgabe ohne Uhrzeit angelegt.
  final bool task;
  final int made;

  Map<String, Object?> toJson() => {
    'g': goal,
    's': ?start?.millisecondsSinceEpoch,
    'e': ?end?.millisecondsSinceEpoch,
    'u': uid,
    't': task,
    'm': made,
  };

  static MovePlan? fromJson(String id, Object? j) {
    if (j is! Map) return null;
    DateTime? time(Object? v) => v is int ? DateTime.fromMillisecondsSinceEpoch(v) : null;
    return MovePlan(id: id, goal: '${j['g'] ?? ''}', start: time(j['s']), end: time(j['e']), uid: '${j['u'] ?? ''}', task: j['t'] == true, made: (j['m'] as int?) ?? 0);
  }
}

/// Ein Eintrag der Wochenansicht: geplante Bewegung mit Zeit.
class MoveEntry {
  const MoveEntry({required this.goal, required this.start, required this.end, this.planId, this.uid = ''});

  final String goal, uid;
  final DateTime start, end;
  final String? planId;
}

/// Ganztägiger Termin, über den der Nutzer selbst entscheidet.
class MoveAllDay {
  const MoveAllDay(this.date, this.title, this.key, this.blocks);

  final DateTime date;

  /// Nur zur Anzeige auf dem Gerät, wird nie gespeichert.
  final String title;
  final String key;
  final bool blocks;
}

class MoveCalendarView {
  const MoveCalendarView({this.busy = const [], this.planned = const [], this.holidays = const {}, this.vacation = const {}, this.askVacation = const {}, this.allDay = const [], this.hints = const []});

  final List<MoveBusy> busy;
  final List<MoveEntry> planned;
  final Set<String> holidays, vacation;

  /// Mögliche Urlaubstage, nach denen noch nicht gefragt wurde.
  final Set<String> askVacation;
  final List<MoveAllDay> allDay;

  /// Termine aus Kalendern mit „nur Hinweis“.
  final List<CalOccurrence> hints;
}

/// Haken je Vorhaben: `done/<Vorhaben>/<Datum>`.
Map<String, List<DateTime>> moveDone(MoveState state) {
  final out = <String, List<DateTime>>{};
  for (final k in state.withPrefix('done/').keys) {
    final p = k.split('/');
    final d = p.length == 2 ? DateTime.tryParse(p[1]) : null;
    if (d != null) (out[p[0]] ??= []).add(d);
  }
  return out;
}

/// Liegt später ein Termin auf einer geplanten Bewegung?
bool moveCollides(MoveEntry e, List<MoveBusy> busy) => busy.any((b) => b.start.isBefore(e.end) && b.end.isAfter(e.start));

/// Kurzer, stabiler Schlüssel ohne Klartext (FNV-1a).
String moveHash(String s) {
  var h = 0x811c9dc5;
  for (final c in s.codeUnits) {
    h = ((h ^ c) * 0x01000193) & 0xffffffff;
  }
  return h.toRadixString(16);
}

/// Ordnet die Termine nach den Kalenderregeln ein. [occurrences] sind alle Termine, ohne Anzeigefilter.
MoveCalendarView readMoveCalendar({
  required MoveState state,
  required List<CalOccurrence> occurrences,
  required DateTime from,
  required DateTime to,
  Set<String> myAddresses = const {},
}) {
  final busy = <MoveBusy>[];
  final planned = <MoveEntry>[];
  final holidays = <String>{}, vacation = <String>{}, ask = <String>{};
  final allDay = <MoveAllDay>[];
  final hints = <CalOccurrence>[];
  final fitness = state.fitnessCalendar;
  final plans = [for (final e in state.withPrefix('planned/').entries) ?MovePlan.fromJson(e.key, e.value)];
  final byUid = {for (final p in plans) if (p.uid.isNotEmpty) p.uid: p};
  final names = {for (final g in state.goals) g.name.trim().toLowerCase(): g.id};
  final mine = {for (final a in myAddresses) a.toLowerCase()};

  for (var y = from.year; y <= to.year; y++) {
    for (final h in Overlays.holidays(y)) {
      holidays.add(moveDateKey(h.date));
    }
  }

  for (final o in occurrences) {
    final e = o.event;
    final url = e.calendarUrl;
    if (e.isCancelled || e.transparent) continue;
    if (mine.isNotEmpty && e.people.any((p) => mine.contains(p.email.toLowerCase()) && p.partstat.toUpperCase() == 'DECLINED')) continue;
    if (url == Overlays.holidaysId || url == Overlays.stPauliId || url == Overlays.gamescomId) {
      if (state.calRule(url)?.mode != MoveCalMode.block) continue;
    }
    // Ein Abo ohne Wahl blockiert noch nicht; der Assistent fragt danach.
    final mode = state.calRule(url)?.mode ?? defaultCalMode(url) ?? MoveCalMode.ignore;

    // Eigene Einträge im Fitnesskalender gelten als geplante Bewegung.
    final plan = byUid[e.uid];
    if (plan != null || (fitness.isNotEmpty && url == fitness && !o.allDay)) {
      if (!o.allDay) {
        final assigned = state.value('assign/${moveHash(e.uid)}');
        final goal = assigned is String ? assigned : plan?.goal ?? names[e.title.trim().toLowerCase()] ?? '';
        planned.add(MoveEntry(goal: goal, start: o.start, end: o.end, planId: plan?.id, uid: e.uid));
      }
      continue;
    }

    if (mode == MoveCalMode.ignore) continue;
    if (o.allDay) {
      final isVacation = e.title.toLowerCase().contains('urlaub');
      for (final d in o.days) {
        if (d.isBefore(from) || !d.isBefore(to)) continue;
        final key = moveDateKey(d);
        if (isVacation) {
          final v = state.value('vacation/$key');
          if (v == true) vacation.add(key);
          if (v == null) ask.add(key);
        } else {
          final k = 'allday/$key/${moveHash(e.uid)}';
          final blocks = state.value(k) == true;
          allDay.add(MoveAllDay(d, e.title, k, blocks));
          if (blocks) busy.add(MoveBusy(d, DateTime(d.year, d.month, d.day + 1)));
        }
      }
      continue;
    }
    if (mode == MoveCalMode.hint) {
      hints.add(o);
      continue;
    }
    busy.add(MoveBusy(o.start, o.end, location: (e.location ?? '').trim().isNotEmpty));
  }
  return MoveCalendarView(busy: busy, planned: planned, holidays: holidays, vacation: vacation, askVacation: ask, allDay: allDay, hints: hints);
}
