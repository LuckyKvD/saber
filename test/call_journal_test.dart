import 'package:flutter_test/flutter_test.dart';
import 'package:saber/data/call_journal.dart';
import 'package:saber/data/call_log.dart';
import 'package:saber/data/call_notes.dart';

void main() {
  final t = DateTime(2026, 3, 10, 9, 30);
  CallEntry call(String number, DateTime date, {int duration = 10}) => CallEntry(number: number, type: 1, date: date, duration: duration);

  test('Journal: ohne Doppelte, ohne Obergrenze, ohne Anrufe ohne Nummer', () {
    final many = [for (var i = 0; i < 1200; i++) call('01710000001', t.add(Duration(hours: i)))];
    final merged = CallJournal.mergeEntries(many, [call('01710000001', t, duration: 99), call('', t)]);
    expect(merged.length, 1200);
    expect(merged.first.duration, 99);
    final back = CallJournal.tryParse(CallJournal.encode(merged))!;
    expect(back.length, 1200);
    expect(CallJournal.tryParse('kaputt'), isNull);
  });

  test('Derselbe Anruf von zwei Geräten erscheint einmal', () {
    final out = CallJournal.select(
      [call('+49 171 0000001', t), call('01710000001', t.add(const Duration(seconds: 3))), call('01710000002', t)],
      {'710000001'},
    );
    expect(out.length, 1);
  });

  test('Gelöschte Notizseiten werden nicht mehr angeboten, verschobene gefunden', () {
    CallNoteLink link(DateTime d, String mark) => CallNoteLink(tail: '710000001', start: d.millisecondsSinceEpoch, page: 0, bookmark: mark);
    final later = t.add(const Duration(days: 1));
    final last = t.add(const Duration(days: 2));
    final out = CallNotes.resolve(
      [link(t, 'weg'), link(later, 'da'), link(last, 'umbenannt')],
      [(bookmark: null, text: ''), (bookmark: 'da', text: ''), (bookmark: 'neu', text: 'Anruf von X · ${CallNotes.dateLabel(last)}')],
    );
    expect([for (final l in out) l.page], [1, 2]);
  });

  test('Löschmarke gilt bis zum Zeitpunkt, spätere Anrufe bleiben', () {
    final ms = t.millisecondsSinceEpoch;
    final marks = CallJournal.mergeMarks([
      {'710000001': ms - 1000},
      CallJournal.tryParseMarks(CallJournal.encodeMarks({'710000001': ms}))!,
    ]);
    expect(CallJournal.isDeleted('710000001', ms, marks), isTrue);
    expect(CallJournal.isDeleted('710000001', ms + 1, marks), isFalse);
    expect(CallJournal.isDeleted('710000002', ms, marks), isFalse);
    expect(CallJournal.tryParseMarks('kaputt'), isNull);
  });

  test('Notiz-Sprung folgt dem Lesezeichen', () {
    expect(CallNotes.takeJump(CallNotes.notebook, ['a', 'b']), isNull);
  });
}
