import 'package:flutter_test/flutter_test.dart';
import 'package:saber/data/notify/note_reminders.dart';
import 'package:saber/data/notify/reminder_entries.dart';

void main() {
  test('Gemeinsame Liste: Fälliges zuerst, dann nach Zeit; Altes verschwindet; alle Arten', () {
    final now = DateTime(2026, 6, 10, 12);
    int ms(DateTime d) => d.millisecondsSinceEpoch;
    final notes = [
      NoteReminder(id: 'a', path: '/a', when: ms(DateTime(2026, 6, 12, 9))),
      NoteReminder(id: 'b', path: '/b', when: ms(DateTime(2026, 6, 9, 9))),
      NoteReminder(id: 'c', path: '/c', when: ms(DateTime(2026, 5, 1, 9))),
      NoteReminder(id: 'd', path: '/d', when: ms(DateTime(2026, 6, 1, 9)), repeatUnit: 'w', repeatN: 1),
      NoteReminder(id: 'v', path: '/Sprachnotizen/2026-06-01 10.00.00 - Schnellaufnahme.m4a', when: ms(DateTime(2026, 6, 11, 8)), kind: 'v'),
    ];
    final cal = [
      (key: 'e1', when: DateTime(2026, 6, 10, 15), title: 'Termin', body: 'in 3 Std.', isTask: false),
      (key: 't1', when: DateTime(2026, 6, 13, 9), title: 'Aufgabe', body: '', isTask: true),
      (key: 'old', when: DateTime(2026, 6, 1, 9), title: 'vorbei', body: '', isTask: false),
    ];
    final out = buildReminderEntries(now: now, notes: notes, calendar: cal);
    expect(out.map((e) => e.id).toList(), ['b', 'e1', 'v', 'a', 't1', 'd']);
    expect(out.first.overdue, isTrue);
    expect(out.map((e) => e.kind).toSet(), {ReminderKind.note, ReminderKind.voice, ReminderKind.event, ReminderKind.task});
    expect(out.firstWhere((e) => e.id == 'v').deletable, isTrue);
    expect(out.firstWhere((e) => e.id == 'e1').deletable, isFalse);
  });

  test('Aufnahme-Erinnerung: Titel aus dem Dateinamen, JSON behält die Art', () {
    final r = NoteReminder(id: 'v', path: '/Sprachnotizen/2026-06-01 10.05.00 - Schnellaufnahme.m4a', when: 1, kind: 'v');
    expect(r.title, 'Schnellaufnahme 01.06. 10:05');
    final back = NoteReminder.fromJson('v', r.toJson());
    expect(back!.isVoice, isTrue);
    expect(NoteReminder(id: 'n', path: '/x', when: 1).isVoice, isFalse);
  });

  test('Termin-/Aufgabenschlüssel liefern den Tag für den Kalender', () {
    final ms = DateTime(2026, 6, 11, 9, 30).millisecondsSinceEpoch;
    expect(reminderFocusFromKey('e:/cal/x.ics|$ms|a15'), DateTime(2026, 6, 11, 9, 30));
    expect(reminderFocusFromKey('e:Titel mit | Strich|$ms'), DateTime(2026, 6, 11, 9, 30));
    expect(reminderFocusFromKey('t:/t/y.ics|$ms'), DateTime(2026, 6, 11, 9, 30));
    expect(reminderFocusFromKey('t:/t/y.ics|0'), isNull);
    expect(reminderFocusFromKey('r:abc|$ms'), isNull);
  });
}
