import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:logging/logging.dart';
import 'package:saber/data/prefs.dart';
import 'package:saber/data/viewport_guard.dart';

/// Gegenstück zum Wächter in Kotlin (`RenderWatchdog`): erzwingt alle paar Sekunden ein Bild und meldet,
/// dass es gezeichnet wurde. Bleibt die Meldung im Vordergrund lange aus, beendet der Wächter den Prozess
/// (Android startet Feder als Startbildschirm von selbst neu). Ein-/Ausschalter: `stows.watchdog`.
abstract class Watchdog {
  const Watchdog._();

  static const _channel = MethodChannel('de.luckykvd.feder/watchdog');
  static final _log = Logger('Watchdog');
  static Timer? _timer;

  /// Abstand der Meldungen. Der Wächter in Kotlin wartet 25 s.
  static const interval = Duration(seconds: 4);

  /// Gibt es überhaupt einen Wächter (nur Android, nicht im Test).
  static bool get supported => !kIsWeb && Platform.isAndroid && !Platform.environment.containsKey('FLUTTER_TEST');

  /// Nur im Vordergrund melden: sonst wird kein Bild gezeichnet, und der Wächter meldet nichts.
  static bool shouldBeat(AppLifecycleState? s) => s == null || s == AppLifecycleState.resumed;

  static Future<void> start() async {
    if (!supported || _timer != null) return;
    await stows.watchdog.waitUntilRead();
    unawaited(_logLastRestart());
    _timer = Timer.periodic(interval, (_) => _beat());
    _beat();
    unawaited(ViewportGuard.start());
  }

  static void _beat() {
    final on = stows.watchdog.value;
    final state = WidgetsBinding.instance.lifecycleState;
    if (!shouldBeat(state)) return;
    if (!on) {
      unawaited(_send(false));
      return;
    }
    // Ein Bild erzwingen und erst melden, wenn es wirklich gezeichnet wurde.
    SchedulerBinding.instance.scheduleFrame();
    SchedulerBinding.instance.addPostFrameCallback((_) => unawaited(_send(true)));
  }

  static Future<void> _send(bool on) async {
    try {
      await _channel.invokeMethod<void>('beat', {'on': on});
    } catch (_) {}
  }

  static Future<void> _logLastRestart() async {
    try {
      final r = await _channel.invokeMethod<Map<Object?, Object?>>('lastRestart');
      if (r != null) {
        _log.warning('Wächter hat Feder neu gestartet: ${r['reason']}');
      }
    } catch (_) {}
  }
}
