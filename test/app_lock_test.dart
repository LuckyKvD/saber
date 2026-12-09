import 'package:flutter_test/flutter_test.dart';
import 'package:saber/components/security/app_lock.dart';

void main() {
  final now = DateTime(2026, 12, 9, 14, 0);
  int ms(DateTime d) => d.millisecondsSinceEpoch;

  test('sofort: immer fragen', () {
    expect(AppLock.due(interval: 0, lastUnlockMs: ms(now), now: now), isTrue);
  });

  test('ohne frühere Entsperrung: fragen', () {
    expect(AppLock.due(interval: 15, lastUnlockMs: 0, now: now), isTrue);
    expect(AppLock.due(interval: -1, lastUnlockMs: 0, now: now), isTrue);
  });

  test('Minuten: erst nach Ablauf wieder fragen', () {
    final last = now.subtract(const Duration(minutes: 4));
    expect(AppLock.due(interval: 5, lastUnlockMs: ms(last), now: now), isFalse);
    expect(AppLock.due(interval: 5, lastUnlockMs: ms(now.subtract(const Duration(minutes: 5))), now: now), isTrue);
    expect(AppLock.due(interval: 60, lastUnlockMs: ms(now.subtract(const Duration(minutes: 59))), now: now), isFalse);
    expect(AppLock.due(interval: 60, lastUnlockMs: ms(now.subtract(const Duration(minutes: 61))), now: now), isTrue);
  });

  test('einmal am Tag: gleicher Kalendertag nicht, nächster Tag ja', () {
    expect(AppLock.due(interval: -1, lastUnlockMs: ms(DateTime(2026, 12, 9, 6, 0)), now: now), isFalse);
    expect(AppLock.due(interval: -1, lastUnlockMs: ms(DateTime(2026, 12, 8, 23, 59)), now: now), isTrue);
  });

  test('Uhr zurückgestellt: sicherheitshalber fragen', () {
    expect(AppLock.due(interval: 15, lastUnlockMs: ms(now.add(const Duration(hours: 1))), now: now), isTrue);
  });
}
