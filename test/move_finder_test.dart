import 'package:flutter_test/flutter_test.dart';
import 'package:saber/data/calendar/attendee.dart';
import 'package:saber/data/calendar/cal_model.dart';
import 'package:saber/data/calendar/overlays.dart';
import 'package:saber/data/move/calendar_busy.dart';
import 'package:saber/data/move/gap_finder.dart';
import 'package:saber/data/move/move_config.dart';
import 'package:saber/data/move/move_state.dart';

/// Alle Werte sind frei erfunden.
MoveState config(Map<String, Object?> values) {
  final s = MoveState();
  var t = 1;
  values.forEach((k, v) => s.set(k, v, now: t++, device: 'a'));
  return s;
}

Map<String, Object?> workWeek({int start = 540, int end = 1020, int to = 20, int back = 20, bool home = false}) => {
  for (var d = 1; d <= 5; d++) 'work/$d': MoveWorkDay(free: false, start: start, end: end, toMin: to, backMin: back, home: home).toJson(),
  for (var d = 6; d <= 7; d++) 'work/$d': const MoveWorkDay().toJson(),
  for (var d = 1; d <= 7; d++) 'rest/$d': const MoveRest(earliest: 360, latest: 1320).toJson(),
};

Map<String, Object?> goal(MoveGoal g) => {'goal/${g.id}': g.toJson()};

const walk = MoveGoal(id: 'w', name: 'Runde', minutes: 60);

/// Montag, 7. Januar 2030.
final monday = DateTime(2030, 1, 7);
DateTime at(int day, int h, [int m = 0]) => DateTime(2030, 1, 6 + day, h, m);

CalOccurrence occ(DateTime from, DateTime to, {String uid = 'u', String cal = 'https://example.invalid/c/', String title = 'Termin', bool allDay = false, String? status, bool transparent = false}) =>
    CalOccurrence(
      CalEvent(uid: uid, href: '$cal$uid.ics', calendarUrl: cal, title: title, start: from, end: to, allDay: allDay, status: status, transparent: transparent),
      from,
      to,
    );

MoveCalendarView view(MoveState s, List<CalOccurrence> list, {Set<String> me = const {}}) =>
    readMoveCalendar(state: s, occurrences: list, from: monday, to: DateTime(2030, 1, 14), myAddresses: me);

bool isFree(MoveDay d, int minute, {bool way = false}) => freeSpans(d.busy(onWayHome: way)).any((s) => minute >= s.$1 && minute < s.$2);

void main() {
  test('1: Fahrzeit blockiert vor und nach der Arbeit, im Homeoffice nicht', () {
    final office = MoveDay(MoveInput(now: monday, config: config(workWeek())), monday);
    expect([isFree(office, 519), isFree(office, 520), isFree(office, 1039), isFree(office, 1040)], [true, false, false, true]);
    final home = MoveDay(MoveInput(now: monday, config: config(workWeek(home: true))), monday);
    expect([isFree(home, 539), isFree(home, 540), isFree(home, 1019), isFree(home, 1020)], [true, false, false, true]);
  });

  test('2: geschützte Blöcke bleiben auch in einer vollen Woche frei', () {
    final s = config({
      ...workWeek(),
      'block/x': const MoveBlock(id: 'x', name: 'Geschützt', weekdays: [1, 2, 3, 4, 5, 6, 7], start: 1040, end: 1320).toJson(),
      ...goal(const MoveGoal(id: 'w', name: 'Runde', perWeek: 7, minutes: 90)),
    });
    final plan = planWeek(MoveInput(now: monday, config: s)).single;
    for (final p in [...plan.suggestions, ...plan.alternatives]) {
      final a = p.start.hour * 60 + p.start.minute, b = p.end.hour * 60 + p.end.minute;
      expect(a < 1320 && b > 1040, isFalse, reason: p.reason);
    }
    expect(plan.message, isNotNull);
  });

  test('3: eine Lücke, die eine Minute zu kurz ist, wird nicht vorgeschlagen', () {
    MoveInput input(int gap) => MoveInput(
      now: monday,
      config: config({
        for (var d = 1; d <= 7; d++) 'rest/$d': MoveRest(earliest: 600, latest: 600 + gap).toJson(),
        'share': 100,
      }),
    );
    expect(moveCandidates(input(59), at(1, 0), walk), isEmpty);
    expect(moveCandidates(input(60), at(1, 0), walk).single.start, at(1, 10));
  });

  test('4: Training auf dem Heimweg rechnet die Wege richtig', () {
    const gym = MoveGoal(id: 'g', name: 'Training', minutes: 45, changeMin: 15, wayFromHome: 10, wayFromWork: 12, onWayHome: true);
    final s = config({...workWeek(), ...goal(gym)});
    final best = moveCandidates(MoveInput(now: monday, config: s), monday, gym).first;
    expect(best.onWayHome, isTrue);
    expect(best.start, at(1, 17));
    expect(best.end, at(1, 18, 22), reason: '12 Weg + 45 Training + 15 Duschen + 10 nach Hause');
    expect(best.reason, contains('auf dem Heimweg'));
  });

  test('5: ausgeblendete Kalender blockieren trotzdem (Lesen ohne Anzeigefilter)', () {
    final v = view(config({}), [occ(at(1, 10), at(1, 11))]);
    expect(v.busy.single.start, at(1, 10));
  });

  test('6: Feiertage, Spielplan und Aufgaben blockieren nicht; Feiertag hebt Arbeit auf; Abo auf Wunsch', () {
    final s = config({...workWeek(), 'cal/overlay:sub:1': const MoveCalRule(MoveCalMode.block).toJson()});
    final v = view(s, [
      occ(at(1, 10), at(1, 11), cal: Overlays.holidaysId),
      occ(at(1, 12), at(1, 13), cal: Overlays.stPauliId),
      occ(at(1, 14), at(1, 15), cal: 'overlay:sub:1'),
      occ(at(1, 16), at(1, 17), cal: 'overlay:sub:2'),
    ]);
    expect(v.busy.map((e) => e.start), [at(1, 14)]);
    final day = DateTime(2030, 5, 1);
    final holiday = readMoveCalendar(state: s, occurrences: const [], from: DateTime(2030, 4, 29), to: DateTime(2030, 5, 6));
    expect(holiday.holidays, contains(moveDateKey(day)));
    expect(MoveDay(MoveInput(now: day, config: s, holidays: holiday.holidays), day).work, isNull);
  });

  test('7: abgesagte, abgelehnte und als frei markierte Termine blockieren nicht', () {
    final declined = CalOccurrence(
      CalEvent(uid: 'd', href: 'h', calendarUrl: 'https://example.invalid/c/', title: 'x', start: at(1, 12), end: at(1, 13), allDay: false, people: const [Attendee(email: 'ich@example.invalid', partstat: 'DECLINED')]),
      at(1, 12),
      at(1, 13),
    );
    final v = view(config({}), [occ(at(1, 8), at(1, 9), status: 'CANCELLED'), occ(at(1, 10), at(1, 11), transparent: true), declined], me: {'ich@example.invalid'});
    expect(v.busy, isEmpty);
  });

  test('8: über Mitternacht, überlappend, Zeitumstellung', () {
    final s = config({for (var d = 1; d <= 7; d++) 'rest/$d': const MoveRest(earliest: 0, latest: 1440).toJson()});
    final input = MoveInput(now: monday, config: s, busy: [MoveBusy(at(1, 23), at(2, 1)), MoveBusy(at(2, 10), at(2, 12)), MoveBusy(at(2, 11), at(2, 13))]);
    expect(freeSpans(MoveDay(input, at(1, 0)).busy()), [(0, 1365)]);
    expect(freeSpans(MoveDay(input, at(2, 0)).busy()), [(75, 585), (795, 1440)]);
    for (final change in [DateTime(2030, 3, 31), DateTime(2030, 10, 27)]) {
      final next = DateTime(change.year, change.month, change.day + 1);
      final i = MoveInput(now: change, config: s, busy: [MoveBusy(DateTime(change.year, change.month, change.day, 10), DateTime(change.year, change.month, change.day, 11))]);
      expect(freeSpans(MoveDay(i, change).busy()), [(0, 585), (675, 1440)], reason: '$change');
      expect(freeSpans(MoveDay(i, next).busy()), [(0, 1440)]);
      expect(MoveInput(now: change, config: s).week.map((d) => d.weekday), [1, 2, 3, 4, 5, 6, 7]);
    }
  });

  test('9: kein Platz ergibt eine ehrliche Meldung und keinen Vorschlag', () {
    final s = config({for (var d = 1; d <= 7; d++) 'rest/$d': const MoveRest(earliest: 600, latest: 610).toJson(), ...goal(walk)});
    final plan = planWeek(MoveInput(now: monday, config: s)).single;
    expect(plan.suggestions, isEmpty);
    expect(plan.message, contains('kein Platz'));
  });

  test('10: die Mindestzahl freier Abende wird eingehalten', () {
    // Nur abends ist Zeit.
    Map<String, Object?> base(int free) => {
      for (var d = 1; d <= 7; d++) 'rest/$d': const MoveRest(earliest: 1100, latest: 1320).toJson(),
      'freeEvenings': free,
      ...goal(const MoveGoal(id: 'w', name: 'Runde', perWeek: 4, minutes: 60)),
    };
    expect(planWeek(MoveInput(now: monday, config: config(base(0)))).single.suggestions, hasLength(3), reason: 'höchstens drei je Vorhaben');
    expect(planWeek(MoveInput(now: monday, config: config(base(5)))).single.suggestions, hasLength(2));
    expect(planWeek(MoveInput(now: monday, config: config(base(7)))).single.suggestions, isEmpty);
  });

  test('höchstens ein Vorhaben je Tag, Runden nicht an Folgetagen', () {
    final s = config({...goal(const MoveGoal(id: 'w', name: 'Runde', perWeek: 2, minutes: 60, outdoor: true)), ...goal(const MoveGoal(id: 'g', name: 'Training', minutes: 45))});
    final plans = planWeek(MoveInput(now: monday, config: s));
    final days = [for (final p in plans) for (final x in p.suggestions) x.start.weekday];
    expect(days.toSet(), hasLength(3));
    final walks = plans.firstWhere((p) => p.goal.id == 'w').suggestions;
    expect((walks[0].start.weekday - walks[1].start.weekday).abs(), greaterThan(1));
  });

  test('ohne Angaben wird nachgefragt statt erfunden', () {
    final s = config(goal(const MoveGoal(id: 'g', name: 'Training', onWayHome: true)));
    expect(planWeek(MoveInput(now: monday, config: s)).single.missing, 'Dauer');
    final t = config(goal(const MoveGoal(id: 'g', name: 'Training', minutes: 45, onWayHome: true)));
    expect(planWeek(MoveInput(now: monday, config: t)).single.missing, contains('Wege'));
  });

  test('Haken und Geplantes zählen; Vergangenes ohne Haken nicht', () {
    final s = config({...goal(const MoveGoal(id: 'w', name: 'Runde', perWeek: 2, minutes: 60))});
    final now = at(3, 12);
    final past = MovePlanned('w', at(1, 10), at(1, 11));
    expect(planWeek(MoveInput(now: now, config: s, planned: [past])).single.suggestions, hasLength(2));
    final ticked = planWeek(MoveInput(now: now, config: s, planned: [past], done: {'w': [at(1, 0)]})).single;
    expect([ticked.done, ticked.planned, ticked.suggestions.length], [1, 0, 1]);
  });

  test('Regen wird gemieden, Tageslicht beachtet', () {
    const g = MoveGoal(id: 'w', name: 'Runde', minutes: 60, outdoor: true, daylight: true);
    final input = MoveInput(now: monday, config: config(goal(g)), dry: (a, _) => a.hour >= 13);
    final list = moveCandidates(input, monday, g);
    expect(list.first.start.hour, greaterThanOrEqualTo(13));
    expect(list.first.reason, contains('trocken'));
    final (rise, set) = defaultDaylight(monday);
    expect(list.every((c) => c.start.hour * 60 + c.start.minute >= rise && c.end.hour * 60 + c.end.minute <= set), isTrue);
  });

  test('Schritte: kurze Lücke mittags, nichts an Tagen mit Runde oder erreichtem Ziel', () {
    final s = config({...workWeek(), ...goal(const MoveGoal(id: 'w', name: 'Runde', distanceKm: 4))});
    final input = MoveInput(now: at(1, 8), config: s);
    final gap = stepGap(input, steps: 4000, goal: 6000)!;
    expect(gap.start, at(1, 12));
    expect(gap.end.difference(gap.start).inMinutes, 20);
    expect(stepGap(input, steps: 7000, goal: 6000), isNull);
    expect(stepGap(MoveInput(now: at(1, 8), config: s, planned: [MovePlanned('w', at(1, 18), at(1, 19))]), steps: 100, goal: 6000), isNull);
  });

  test('Fitnesskalender: eigene Einträge gelten als geplant, Titel fremder Termine werden nicht gespeichert', () {
    final s = config({'fitnessCal': 'https://example.invalid/fit/', ...goal(walk)});
    final v = view(s, [occ(at(2, 10), at(2, 11), cal: 'https://example.invalid/fit/', title: 'Runde'), occ(at(3, 10), at(3, 11), title: 'Geheim')]);
    expect(v.planned.single.goal, 'w');
    expect(v.busy.single.start, at(3, 10));
    expect(s.encode(), isNot(contains('Geheim')));
  });
}
