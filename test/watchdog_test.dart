import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:saber/data/watchdog.dart';

void main() {
  test('Wächter meldet nur im Vordergrund', () {
    expect(Watchdog.shouldBeat(AppLifecycleState.resumed), isTrue);
    expect(Watchdog.shouldBeat(null), isTrue);
    expect(Watchdog.shouldBeat(AppLifecycleState.paused), isFalse);
    expect(Watchdog.shouldBeat(AppLifecycleState.inactive), isFalse);
    expect(Watchdog.shouldBeat(AppLifecycleState.hidden), isFalse);
    expect(Watchdog.shouldBeat(AppLifecycleState.detached), isFalse);
  });

  test('Wächter ist im Test aus und blockiert nichts', () async {
    expect(Watchdog.supported, isFalse);
    await Watchdog.start(); // darf nichts tun und nicht hängen
  });
}
