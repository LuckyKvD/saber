import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/components/phone_call_button.dart';
import 'package:saber/data/phone_number.dart';

void main() {
  test('Telefonnummern werden erkannt und wählfertig gemacht', () {
    expect(PhoneNumber.clean('0171 234-5678'), '01712345678');
    expect(PhoneNumber.clean('+49 (0) 6701 1234'), '+4967011234');
    expect(PhoneNumber.clean('0049 6701 1234'), '+4967011234');
    expect(PhoneNumber.clean('(06701) 12 34 5'), '06701 12345'.replaceAll(' ', ''));
    expect(PhoneNumber.clean('6701 1234'), '67011234');
  });

  test('Kein Telefon: Daten, Postleitzahl, Jahr, Uhrzeit, kurze Zahlen', () {
    for (final s in ['10.12.2026', '55576', '2026', '10:30', '12345', 'Hallo', '', '1.234,56', '1234567890123456']) {
      expect(PhoneNumber.clean(s), isNull, reason: s);
    }
  });

  test('Nummern im Fließtext, ohne Doppelte', () {
    final l = PhoneNumber.findAll('Rückruf unter 0171 234-5678 oder +49 6701 1234, wie gesagt 0171 2345678. Am 10.12.2026 um 10:30.');
    expect(l, ['01712345678', '+4967011234']);
    expect(PhoneNumber.contains('PLZ 55576 Sprendlingen'), isFalse);
  });

  test('Handschrift: Buchstaben-Verwechslungen in Ziffern wandeln', () {
    expect(PhoneNumber.fromHandwriting('O171 2S4-S678'), ['01712545678']);
    expect(PhoneNumber.fromHandwriting('Ol7l 234 5b78'), ['01712345678']);
  });

  testWidgets('Anruf-Symbol erscheint erst bei einer Nummer', (tester) async {
    final c = TextEditingController();
    await tester.pumpWidget(
      MaterialApp(home: Scaffold(body: TextField(controller: c, decoration: withPhoneCall(const InputDecoration(labelText: 'x'), c)))),
    );
    expect(find.byKey(const Key('phone-call')), findsNothing);
    c.text = 'Anna 0171 234-5678';
    await tester.pump();
    expect(find.byKey(const Key('phone-call')), findsOneWidget);
    c.text = 'Anna';
    await tester.pump();
    expect(find.byKey(const Key('phone-call')), findsNothing);
  });
}
