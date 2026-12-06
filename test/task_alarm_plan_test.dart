import 'package:flutter_test/flutter_test.dart';
import 'package:saber/data/notify/reminder_planner.dart';
import 'package:saber/data/tasks/nextcloud_dav.dart';

void main() {
  final now = DateTime(2026, 12, 7, 8);
  List<PlannedNotice> plan(List<DavTask> t) => ReminderPlanner.plan(
    events: const [],
    tasks: t,
    now: now,
    withEvents: false,
    withTasks: true,
    leadMinutes: 15,
    acked: (_) => false,
  );

  test('Eigene Erinnerungen einer Aufgabe: eine Meldung je Vorlauf, ersetzt die Standard-Meldung', () {
    final t = DavTask(title: 'Bericht', due: DateTime(2026, 12, 8, 10), dueHasTime: true, href: 'h', alarms: const [1440, 30]);
    final p = plan([t]);
    expect(p.map((e) => e.when), [DateTime(2026, 12, 7, 10), DateTime(2026, 12, 8, 9, 30)]);
    expect(p.first.key, ReminderPlanner.taskAlarmKey(t, 1440));
    expect(p.every((e) => e.isTask), isTrue);
  });

  test('Nur Beginn, keine Fälligkeit: Erinnerung bezieht sich auf den Beginn', () {
    final t = DavTask(title: 'Start', start: DateTime(2026, 12, 7, 12), startHasTime: true, href: 'h', alarms: const [0]);
    expect(plan([t]).single.when, DateTime(2026, 12, 7, 12));
  });

  test('Ohne eigene Erinnerung bleibt es bei der Meldung zur Fälligkeit', () {
    final t = DavTask(title: 'Alt', due: DateTime(2026, 12, 9, 9), dueHasTime: true, href: 'h');
    expect(plan([t]).single.key, ReminderPlanner.taskKey(t));
  });
}
