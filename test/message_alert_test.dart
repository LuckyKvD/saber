import 'package:flutter_test/flutter_test.dart';
import 'package:saber/data/launcher/message_alert.dart';

void main() {
  test('Meldung aus der Plattform-Karte, Leerraum wird entfernt', () {
    final m = MessageAlert.fromMap({'package': 'com.whatsapp', 'title': ' Anna ', 'text': 'Hallo\n'});
    expect(m.title, 'Anna');
    expect(m.text, 'Hallo');
    expect(m.isEmpty, isFalse);
    expect(MessageAlert.fromMap({'package': 'x'}).isEmpty, isTrue);
    expect(MessageAlert.fromMap({'title': 'a'}).isEmpty, isTrue);
  });

  test('Gewählte Apps: leer/kaputt = keine, Umschalten', () {
    expect(MessageApps.parse(''), isEmpty);
    expect(MessageApps.parse('{kaputt'), isEmpty);
    expect(MessageApps.parse(MessageApps.encode(['a', 'b'])), ['a', 'b']);
    expect(MessageApps.toggled(['a'], 'b'), ['a', 'b']);
    expect(MessageApps.toggled(['a', 'b'], 'a'), ['b']);
  });

  test('Gleiche Meldung kurz hintereinander nur einmal, nach Ablauf wieder, leere nie', () {
    final d = MessageDedupe(window: const Duration(seconds: 8));
    final t0 = DateTime(2026, 12, 12, 12);
    const m = MessageAlert(package: 'p', title: 'Anna', text: 'Hi');
    expect(d.accept(m, t0), isTrue);
    expect(d.accept(m, t0.add(const Duration(seconds: 3))), isFalse);
    expect(d.accept(const MessageAlert(package: 'p', title: 'Anna', text: 'Noch eine'), t0.add(const Duration(seconds: 3))), isTrue);
    expect(d.accept(m, t0.add(const Duration(seconds: 20))), isTrue);
    expect(d.accept(const MessageAlert(package: 'p', title: '', text: ''), t0), isFalse);
  });
}
