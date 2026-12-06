import 'package:flutter_test/flutter_test.dart';
import 'package:saber/data/tasks/task_repeat.dart';

void main() {
  test('täglich, wöchentlich, alle 2 Wochen behalten die Uhrzeit', () {
    final d = DateTime(2026, 12, 7, 9, 30); // Montag
    expect(TaskRepeat.next(d, 'FREQ=DAILY'), DateTime(2026, 12, 8, 9, 30));
    expect(TaskRepeat.next(d, 'FREQ=WEEKLY'), DateTime(2026, 12, 14, 9, 30));
    expect(TaskRepeat.next(d, 'FREQ=WEEKLY;INTERVAL=2'), DateTime(2026, 12, 21, 9, 30));
  });

  test('Werktags: Freitag → Montag', () {
    expect(TaskRepeat.next(DateTime(2026, 12, 11, 8), 'FREQ=WEEKLY;BYDAY=MO,TU,WE,TH,FR'), DateTime(2026, 12, 14, 8));
    expect(TaskRepeat.next(DateTime(2026, 12, 7, 8), 'FREQ=WEEKLY;BYDAY=MO,WE'), DateTime(2026, 12, 9, 8));
  });

  test('Monatsende wird gekürzt, Jahreswechsel, UNTIL, unbekannte Regel', () {
    expect(TaskRepeat.next(DateTime(2026, 1, 31), 'FREQ=MONTHLY'), DateTime(2026, 2, 28));
    expect(TaskRepeat.next(DateTime(2026, 12, 15), 'FREQ=MONTHLY'), DateTime(2027, 1, 15));
    expect(TaskRepeat.next(DateTime(2028, 2, 29), 'FREQ=YEARLY'), DateTime(2029, 2, 28));
    expect(TaskRepeat.next(DateTime(2026, 12, 7), 'FREQ=DAILY;UNTIL=20261207'), isNull);
    expect(TaskRepeat.next(DateTime(2026, 12, 7), 'FREQ=SECONDLY'), isNull);
    expect(TaskRepeat.label('FREQ=DAILY'), 'Täglich');
    expect(TaskRepeat.label('FREQ=WEEKLY;BYMONTH=3'), 'Benutzerdefiniert');
  });
}
