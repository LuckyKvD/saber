import 'package:flutter_test/flutter_test.dart';
import 'package:saber/data/battery_check.dart';
import 'package:saber/data/notify/reminder_entries.dart';

void main() {
  test('Weiterschauen/-lesen erscheint in der Erinnerungsliste und ist abschaltbar', () {
    final now = DateTime(2026, 12, 6, 12);
    final out = buildReminderEntries(
      now: now,
      notes: const [],
      calendar: const [],
      resume: [(key: 'k:a', when: DateTime(2026, 12, 6, 20), title: 'Weiterschauen: Film', body: 'ab 40 von 90 Min.', extra: {'kind': 'kino', 'entry': 'a'})],
    );
    expect(out.single.kind, ReminderKind.resume);
    expect(out.single.deletable, isTrue);
    expect(out.single.resumeKey, 'k:a');
    expect(out.single.repeatText, 'täglich');
  });

  test('Standby-Gruppe in Worten', () {
    expect(const BatteryStatus(ignoring: false, powerSave: false, restricted: false, bucket: 10).bucketName, 'aktiv');
    expect(const BatteryStatus(ignoring: false, powerSave: false, restricted: false, bucket: 40).bucketName, 'selten genutzt');
    expect(const BatteryStatus(ignoring: false, powerSave: false, restricted: false).bucketName, 'unbekannt');
  });
}
