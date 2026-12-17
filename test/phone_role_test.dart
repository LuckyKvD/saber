import 'package:flutter_test/flutter_test.dart';
import 'package:saber/data/phone_state.dart';

void main() {
  // Der Testrechner ist kein Android-Gerät: die Rolle gibt es dort nicht, nichts darf abstürzen.
  group('Telefon-Rolle ohne Android', () {
    test('Rolle nicht gehalten', () async {
      expect(await PhoneState.instance.roleHeld(), isFalse);
    });

    test('Anfrage meldet „nicht verfügbar“', () async {
      expect(await PhoneState.instance.requestRole(), PhoneRoleResult.unavailable);
    });

    test('Standard-Apps lassen sich nicht öffnen', () async {
      expect(await PhoneState.instance.openDefaultApps(), isFalse);
    });
  });

  group('Anrufdauer', () {
    test('unter einer Stunde', () {
      expect(PhoneState.duration(const Duration(minutes: 3, seconds: 7)), '03:07');
    });

    test('ab einer Stunde', () {
      expect(PhoneState.duration(const Duration(hours: 1, minutes: 2, seconds: 3)), '1:02:03');
    });
  });
}
