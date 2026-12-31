import 'dart:async';

import 'package:flutter/services.dart';
import 'package:saber/data/prefs.dart';

/// Rüttler von Tiefenlicht: tiefer Motor für Wucht, hoher für Feines.
abstract final class TlRumble {
  static const _channel = MethodChannel('de.luckykvd.feder/rumble');

  /// Ereignis → Impulse (Dauer ms, tief 0–255, hoch 0–255, Pause davor ms).
  static const patterns = <String, List<(int, int, int, int)>>{
    'wall': [(30, 0, 110, 0)],
    'hit': [(90, 180, 120, 0)],
    'grab': [(35, 0, 170, 0), (35, 0, 170, 60)],
    'release': [(25, 0, 90, 0)],
    'swing': [(25, 55, 0, 0)],
    'clink': [(30, 0, 140, 0)],
    'broken': [(200, 200, 200, 0)],
    'crash': [(250, 255, 220, 0), (200, 170, 90, 10), (250, 90, 40, 10)],
    'low': [(70, 150, 0, 0), (70, 110, 0, 110)],
    'lantern': [(120, 60, 0, 0), (140, 120, 40, 0), (220, 200, 90, 0)],
    'secret': [(40, 0, 120, 0), (40, 0, 180, 70)],
    'won': [(150, 120, 120, 0), (150, 170, 170, 90), (400, 230, 200, 90)],
  };

  /// Stärke je Einstellung: aus, schwach, normal, stark.
  static const strength = [0.0, 0.55, 1.0, 1.4];

  static var _run = 0;

  static Future<void> play(String event) async {
    final level = stows.tlRumble.value.clamp(0, 3);
    final pattern = patterns[event];
    if (level == 0 || pattern == null) return;
    final run = _run;
    int amp(int v) => (v * strength[level]).round().clamp(0, 255);
    var wait = 0;
    for (final (ms, low, high, gap) in pattern) {
      wait += gap;
      if (wait > 0) await Future<void>.delayed(Duration(milliseconds: wait));
      if (run != _run) return;
      wait = ms;
      try {
        final ok = await _channel.invokeMethod<bool>('rumble2', {'ms': ms, 'low': amp(low), 'high': amp(high)}) ?? false;
        if (!ok && stows.tlDeviceRumble.value) unawaited(low > 150 ? HapticFeedback.heavyImpact() : HapticFeedback.lightImpact());
      } on MissingPluginException {
        return;
      } on PlatformException {
        return;
      }
    }
  }

  /// Sofort still: bei Pause, Verlassen und Hintergrund.
  static Future<void> stop() async {
    _run++;
    try {
      await _channel.invokeMethod<bool>('cancel');
    } on MissingPluginException {
      // nichts zu stoppen
    } on PlatformException {
      // ignorieren
    }
  }
}
