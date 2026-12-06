import 'package:flutter_test/flutter_test.dart';
import 'package:saber/data/android_calendar_mirror.dart';
import 'package:saber/data/notify/reminder_planner.dart';
import 'package:saber/data/notify/resume_reminders.dart';
import 'package:saber/data/sync_options.dart';
import 'package:workmanager/workmanager.dart';
import 'package:saber/data/tasks/nextcloud_dav.dart';

void main() {
  test('ResumeItem übersteht Speichern und Lesen', () {
    const i = ResumeItem(key: 'k:a', title: 'Weiterschauen: A', body: 'ab 3 von 90 Min.', extra: {'kind': 'kino', 'entry': 'a'}, recent: 42, hour: 20);
    final j = ResumeItem.tryFromJson(i.toJson())!;
    expect(j.key, 'k:a');
    expect(j.title, i.title);
    expect(j.body, i.body);
    expect(j.extra['entry'], 'a');
    expect(j.recent, 42);
    expect(j.hour, 20);
  });

  test('ResumeItem: kaputte Einträge werden übersprungen', () {
    expect(ResumeItem.tryFromJson('x'), isNull);
    expect(ResumeItem.tryFromJson({'k': 1}), isNull);
  });

  test('Terminmeldung trägt den Ort für „Navigation“', () {
    final now = DateTime(2026, 12, 6, 8);
    final e = DavEvent(title: 'Zahnarzt', start: DateTime(2026, 12, 6, 14), end: DateTime(2026, 12, 6, 15), allDay: false, location: ' Hauptstr. 1, Mainz ');
    final out = ReminderPlanner.plan(events: [e], tasks: const [], now: now, withEvents: true, withTasks: false, leadMinutes: 30, acked: (_) => false);
    expect(out, hasLength(1));
    expect(out.single.extra['loc'], 'Hauptstr. 1, Mainz');
  });

  test('Intervalle: alte 5 Min. werden im Hintergrund zu 15, Tagesintervall beschriftet', () {
    expect(SyncOptions.background(5), 15);
    expect(SyncOptions.background(30), 30);
    expect(SyncOptions.label(5), '5 Min.');
    expect(SyncOptions.label(180), '3 Std.');
    expect(SyncOptions.label(1440), 'Einmal am Tag');
    expect(SyncOptions.intervals, [15, 30, 60, 120, 180, 300, 600, 1440]);
  });

  test('Netz-Bedingung aus den Schaltern', () {
    expect(SyncOptions.network(mobile: false, roaming: true), NetworkType.unmetered);
    expect(SyncOptions.network(mobile: true, roaming: false), NetworkType.notRoaming);
    expect(SyncOptions.network(mobile: true, roaming: true), NetworkType.connected);
  });

  test('Android-Kalender: Termine und Ganztägiges werden richtig übergeben', () {
    final timed = DavEvent(title: 'Zahnarzt', start: DateTime(2026, 12, 7, 14), end: DateTime(2026, 12, 7, 15), allDay: false, location: 'Mainz');
    final day = DavEvent(title: '', start: DateTime(2026, 12, 8), end: DateTime(2026, 12, 8), allDay: true);
    final out = AndroidCalendarMirror.build([timed, day]);
    expect(out[0]['a'], false);
    expect(out[0]['l'], 'Mainz');
    expect(out[0]['e'], DateTime(2026, 12, 7, 15).millisecondsSinceEpoch);
    expect(out[1]['a'], true);
    expect(out[1]['t'], '(ohne Titel)');
    expect(out[1]['s'], DateTime.utc(2026, 12, 8).millisecondsSinceEpoch);
    expect(out[1]['e'], DateTime.utc(2026, 12, 9).millisecondsSinceEpoch);
    expect(out[1].containsKey('l'), false);
  });
}
