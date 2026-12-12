import 'package:flutter_test/flutter_test.dart';
import 'package:saber/data/launcher/launcher_api.dart';

void main() {
  test('Beendigungsgrund: Zeile mit Zeit, Grund, Speicher und Beschreibung; kaputte Einträge fallen weg', () {
    final t = DateTime(2026, 12, 13, 21, 4).millisecondsSinceEpoch;
    final e = ExitReason.fromMap({'time': t, 'reason': 'Zu wenig Speicher (vom System beendet)', 'description': 'lmkd', 'rssKb': 831488})!;
    expect(e.line, '13.12. 21:04 · Zu wenig Speicher (vom System beendet) · 812 MB belegt\nlmkd');
    final o = ExitReason.fromMap({'time': t, 'reason': 'Absturz (Java/Kotlin)'})!;
    expect(o.line, '13.12. 21:04 · Absturz (Java/Kotlin)');
    expect(ExitReason.fromMap({'reason': 'x'}), isNull);
    expect(ExitReason.fromMap('kaputt'), isNull);
    expect(ExitReason.fromMap({'time': 'x', 'reason': 'y'}), isNull);
  });
}
