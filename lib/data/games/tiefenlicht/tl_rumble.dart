import 'dart:async';

import 'package:flutter/services.dart';
import 'package:saber/data/prefs.dart';

/// Rüttler von Tiefenlicht. Die Muster nennen Wucht und Feines getrennt, gesendet wird der stärkere Wert.
abstract final class TlRumble {
  static const _channel = MethodChannel('de.luckykvd.feder/rumble');

  /// Ereignis → Impulse (Dauer ms, tief 0–255, hoch 0–255, Pause davor ms).
  static const patterns = <String, List<(int, int, int, int)>>{
    'hurt': [(260, 255, 255, 0)],
    'shoot': [(90, 0, 190, 0)],
    'bomb': [(280, 255, 220, 0)],
    'break': [(220, 255, 230, 0)],
    'kill': [(180, 0, 255, 0)],
    'plant': [(150, 240, 0, 0)],
    'destroyed': [(600, 255, 255, 0), (400, 255, 200, 60), (600, 255, 120, 60)],
    'rescue': [(130, 0, 230, 0), (160, 0, 255, 60)],
    'delivered': [(180, 220, 0, 0), (240, 255, 0, 60)],
    'refuel': [(130, 200, 0, 0)],
    'crash': [(700, 255, 255, 0), (500, 255, 90, 40)],
    'ghost': [(200, 150, 150, 0), (200, 200, 200, 120)],
    'power0': [(150, 0, 230, 0)],
    'power1': [(150, 0, 230, 0)],
    'power2': [(150, 0, 230, 0)],
    'power3': [(150, 0, 230, 0), (220, 255, 255, 60)],
    'low': [(160, 230, 0, 0), (160, 230, 0, 120)],
    'won': [(300, 220, 220, 0), (300, 255, 255, 90), (700, 255, 200, 90)],
  };

  /// Stärke je Einstellung: aus, schwach, normal, stark.
  static const strength = [0.0, 0.7, 1.15, 1.6];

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
        // Derselbe Weg wie in Pyrojet: beide Motoren gemeinsam mit dem stärkeren Wert.
        final strong = amp(low) > amp(high) ? amp(low) : amp(high);
        final ok = await _channel.invokeMethod<bool>('rumble', {'ms': ms, 'amp': strong}) ?? false;
        if (!ok && stows.tlDeviceRumble.value) unawaited(low > 200 ? HapticFeedback.heavyImpact() : HapticFeedback.lightImpact());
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
