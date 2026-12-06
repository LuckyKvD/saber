import 'package:flutter_test/flutter_test.dart';
import 'package:saber/data/notify/resume_reminders.dart';

ResumeItem item(String key, int recent) => ResumeItem(key: key, title: 'T $key', body: 'b', extra: {'kind': 'kino', 'entry': key}, recent: recent);

void main() {
  test('Täglich 20:00, nur die fünf zuletzt benutzten, abgeschaltete fehlen', () {
    final r = ResumeReminders(deviceId: 'test');
    final items = [for (var i = 0; i < 7; i++) item('k:$i', i)];
    r.put('k:6', true, 1);
    final now = DateTime(2026, 12, 6, 12);
    final plan = r.plan(now: now, items: items);
    // 6 aktive, davon die 5 jüngsten: k:5 .. k:1
    final first = plan.where((p) => p.when == DateTime(2026, 12, 6, 20)).toList();
    expect(first.map((p) => p.extra['ik']).toSet(), {'k:5', 'k:4', 'k:3', 'k:2', 'k:1'});
    expect(plan.every((p) => p.when.hour == 20 && p.when.minute == 0), isTrue);
    expect(plan.map((p) => p.when.day).toSet().length, ResumeReminders.days);
    expect(plan.map((p) => p.key).toSet().length, plan.length);
    expect(plan.map((p) => p.id).toSet().length, plan.length);
  });

  test('Nach 20:00 beginnt es morgen; Wiedereinschalten (neuerer Stand) gilt', () {
    final r = ResumeReminders(deviceId: 'test');
    r.put('k:a', true, 10);
    final now = DateTime(2026, 12, 6, 21);
    expect(r.plan(now: now, items: [item('k:a', 1)]), isEmpty);
    r.put('k:a', false, 20);
    r.put('k:a', true, 15); // älter, ändert nichts
    final plan = r.plan(now: now, items: [item('k:a', 1)]);
    expect(plan.first.when, DateTime(2026, 12, 7, 20));
    expect(plan.length, ResumeReminders.days - 1);
  });

  test('Schnellaufnahmen 19:00 und Filme 20:00 getrennt, je höchstens fünf', () {
    final r = ResumeReminders(deviceId: 'test');
    final items = [
      for (var i = 0; i < 6; i++) ResumeItem(key: 'v:$i', title: 'V$i', body: '', extra: const {'kind': 'voice'}, recent: i, hour: 19),
      item('k:a', 1),
    ];
    final plan = r.plan(now: DateTime(2026, 12, 6, 12), items: items);
    final at19 = plan.where((p) => p.when == DateTime(2026, 12, 6, 19)).toList();
    final at20 = plan.where((p) => p.when == DateTime(2026, 12, 6, 20)).toList();
    expect(at19.length, 5);
    expect(at20.map((p) => p.extra['ik']), ['k:a']);
    r.put('v:5', true, 1);
    expect(r.plan(now: DateTime(2026, 12, 6, 12), items: items).where((p) => p.when == DateTime(2026, 12, 6, 19)).map((p) => p.extra['ik']).toSet(), {'v:4', 'v:3', 'v:2', 'v:1', 'v:0'});
  });
}
