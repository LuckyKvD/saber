import 'package:flutter_test/flutter_test.dart';
import 'package:saber/components/security/app_lock.dart';
import 'package:saber/data/gesamtsicherung_reminder.dart';

void main() {
  final now = DateTime.utc(2026, 12, 12, 12);

  test('Erinnerung: aus, nie gesichert, zu alt, frisch, schon gefragt', () {
    bool due({String last = '', String asked = '', int days = 30}) => GesamtsicherungReminder.due(last: last, asked: asked, now: now, days: days);
    expect(due(days: 0), isFalse);
    expect(due(), isTrue, reason: 'noch nie gesichert');
    expect(due(last: now.subtract(const Duration(days: 31)).toIso8601String()), isTrue);
    expect(due(last: now.subtract(const Duration(days: 29)).toIso8601String()), isFalse);
    expect(due(last: now.subtract(const Duration(days: 30)).toIso8601String()), isTrue);
    expect(due(asked: now.subtract(const Duration(hours: 5)).toIso8601String()), isFalse, reason: 'heute schon gefragt');
    expect(due(asked: now.subtract(const Duration(hours: 25)).toIso8601String()), isTrue);
    expect(due(last: 'kaputt'), isTrue);
  });

  test('Auswahl: Aus und feste Tage', () {
    expect(GesamtsicherungReminder.choices.first, 0);
    expect(GesamtsicherungReminder.label(0), 'Aus');
    expect(GesamtsicherungReminder.label(14), 'Nach 14 Tagen');
  });

  test('Bildschirmfotos: gesperrt nur mit App-Sperre und ohne Erlaubnis', () {
    expect(AppLock.secureWanted(lock: true, allowScreenshots: false), isTrue);
    expect(AppLock.secureWanted(lock: true, allowScreenshots: true), isFalse);
    expect(AppLock.secureWanted(lock: false, allowScreenshots: false), isFalse);
    expect(AppLock.secureWanted(lock: false, allowScreenshots: true), isFalse);
  });
}
