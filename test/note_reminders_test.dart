import 'package:flutter_test/flutter_test.dart';
import 'package:saber/data/notify/note_reminders.dart';

NoteReminder _r({
  String id = 'a1',
  required DateTime when,
  String unit = '',
  int n = 1,
  int? page,
  double? y,
  String path = '/Schule/Mathe',
  int modified = 1,
}) => NoteReminder(id: id, path: path, when: when.millisecondsSinceEpoch, repeatUnit: unit, repeatN: n, page: page, y: y, modified: modified);

void main() {
  final now = DateTime(2026, 12, 6, 12);

  test('Einmalig: nur wenn in der Zukunft und im Zeitraum', () {
    final r = _r(when: DateTime(2026, 12, 7, 9, 7));
    expect(r.fires(now, now.add(const Duration(days: 14))), [DateTime(2026, 12, 7, 9, 7)]);
    expect(r.fires(DateTime(2026, 12, 8), DateTime(2027, 1, 1)), isEmpty);
    expect(r.next(now), DateTime(2026, 12, 7, 9, 7));
    expect(r.next(DateTime(2026, 12, 8)), isNull);
  });

  test('Wiedervorlage: Tage, Wochen, Monate (Monatsende), Jahre', () {
    final d = _r(when: DateTime(2026, 12, 1, 8), unit: 'd', n: 3);
    expect(d.fires(now, DateTime(2026, 12, 14)), [DateTime(2026, 12, 7, 8), DateTime(2026, 12, 10, 8), DateTime(2026, 12, 13, 8)]);
    final w = _r(when: DateTime(2026, 11, 29, 8), unit: 'w');
    expect(w.next(now), DateTime(2026, 12, 13, 8));
    final m = _r(when: DateTime(2026, 1, 31, 7, 30), unit: 'm');
    expect(m.next(DateTime(2026, 2, 1)), DateTime(2026, 2, 28, 7, 30));
    expect(m.next(DateTime(2026, 3, 1)), DateTime(2026, 3, 31, 7, 30));
    final y = _r(when: DateTime(2025, 12, 24, 18), unit: 'y');
    expect(y.next(now), DateTime(2026, 12, 24, 18));
    expect(y.repeatText, 'jedes Jahr');
    expect(_r(when: now, unit: 'w', n: 2).repeatText, 'alle 2 Wochen');
  });

  test('JSON hin und zurück; neuerer Stand gewinnt, Löschmarkierung bleibt', () {
    final a = _r(when: DateTime(2026, 12, 7, 9), page: 2, y: 120.5, modified: 10);
    final back = NoteReminder.fromJson('a1', a.toJson())!;
    expect(back.page, 2);
    expect(back.y, 120.5);
    expect(back.path, '/Schule/Mathe');

    final reg = NoteReminders(deviceId: 'x');
    reg.put(a);
    reg.put(_r(when: DateTime(2026, 12, 9, 9), modified: 5)); // älter: ignoriert
    expect(reg.active.single.when, DateTime(2026, 12, 7, 9).millisecondsSinceEpoch);
    reg.put(_r(when: DateTime(2026, 12, 9, 9), modified: 20)); // neuer
    expect(reg.active.single.when, DateTime(2026, 12, 9, 9).millisecondsSinceEpoch);
    final gone = _r(when: DateTime(2026, 12, 9, 9), modified: 30)..deleted = true;
    reg.put(gone);
    expect(reg.active, isEmpty);
    expect(reg.hasAny, isFalse);
  });

  test('Planung: Ziel in der Meldung, bestätigte Auslösung entfällt, Wiedervorlage kommt wieder', () {
    final reg = NoteReminders(deviceId: 'x');
    final r = _r(when: DateTime(2026, 12, 7, 9), page: 1, y: 40, unit: 'd', n: 2);
    reg.put(r);
    final all = reg.plan(now: now, acked: (_) => false);
    expect(all.first.when, DateTime(2026, 12, 7, 9));
    expect(all.first.extra['k'], 'r');
    expect(all.first.extra['path'], '/Schule/Mathe');
    expect(all.first.extra['page'], 1);
    expect(all.first.extra['y'], 40);
    expect(all.length, 7); // 7., 9., 11., 13., 15., 17., 19.
    final done = r.fireKey(DateTime(2026, 12, 7, 9));
    final rest = reg.plan(now: now, acked: (k) => k == done);
    expect(rest.length, 6);
    expect(rest.first.when, DateTime(2026, 12, 9, 9));
    expect(all.map((n) => n.id).toSet().length, all.length);
  });

  test('Erinnerungen je Notiz finden', () async {
    final reg = NoteReminders(deviceId: 'x');
    reg.put(_r(id: 'p', when: DateTime(2026, 12, 7, 9), path: '/A/Notiz'));
    reg.put(_r(id: 'q', when: DateTime(2026, 12, 7, 9), path: '/A/Ordner/Tief'));
    expect(reg.forPath('/A/Notiz').length, 1);
    expect(reg.forPath('/B/Notiz'), isEmpty);
  });
}
