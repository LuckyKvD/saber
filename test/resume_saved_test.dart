import 'package:flutter_test/flutter_test.dart';
import 'package:saber/data/notify/reminder_planner.dart';
import 'package:saber/data/notify/resume_reminders.dart';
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
}
