import 'package:flutter_test/flutter_test.dart';
import 'package:saber/data/notify/note_reminders.dart';
import 'package:saber/pages/home/dash/dash_note_reminders.dart';

void main() {
  test('Reihenfolge: Fälliges zuerst, dann nach nächster Zeit; Altes verschwindet', () {
    final now = DateTime(2026, 6, 10, 12);
    int ms(DateTime d) => d.millisecondsSinceEpoch;
    final all = [
      NoteReminder(id: 'a', path: '/a', when: ms(DateTime(2026, 6, 12, 9))),
      NoteReminder(id: 'b', path: '/b', when: ms(DateTime(2026, 6, 9, 9))),
      NoteReminder(id: 'c', path: '/c', when: ms(DateTime(2026, 5, 1, 9))),
      NoteReminder(id: 'd', path: '/d', when: ms(DateTime(2026, 6, 1, 9)), repeatUnit: 'w', repeatN: 1),
    ];
    final out = NoteRemindersCardState.order(all, now);
    expect(out.map((e) => e.r.id).toList(), ['b', 'a', 'd']);
    expect(out.first.overdue, isTrue);
  });
}
