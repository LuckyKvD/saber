import 'dart:async';

import 'package:flutter/services.dart';
import 'package:saber/data/prefs.dart';

/// Rüttler von Tiefenlicht. Die Muster nennen Wucht und Feines getrennt, gesendet wird der stärkere Wert.
abstract final class TlRumble {
  static const _channel = MethodChannel('de.luckykvd.feder/rumble');

  /// Ereignis → Impulse (Dauer ms, tief 0–255, hoch 0–255, Pause davor ms).
  static const patterns = <String, List<(int, int, int, int)>>{
    'wall': [(60, 0, 140, 0)],
    'hit': [(130, 220, 160, 0)],
    'hurt': [(150, 200, 180, 0)],
    'shoot': [(40, 0, 90, 0)],
    'bomb': [(180, 230, 150, 0)],
    'kill': [(90, 0, 200, 0)],
    'plant': [(70, 150, 0, 0)],
    'destroyed': [(500, 255, 255, 0), (300, 200, 120, 80), (500, 230, 90, 80)],
    'grab': [(60, 0, 190, 0), (60, 0, 190, 70)],
    'release': [(60, 0, 120, 0)],
    'rescue': [(70, 0, 160, 0), (90, 0, 220, 60)],
    'delivered': [(100, 140, 0, 0), (140, 200, 0, 60)],
    'swing': [(60, 90, 0, 0)],
    'clink': [(60, 0, 150, 0)],
    'broken': [(200, 200, 200, 0)],
    'crash': [(300, 255, 220, 0), (250, 170, 90, 30), (300, 110, 40, 30)],
    'low': [(90, 160, 0, 0), (90, 130, 0, 120)],
    'lantern': [(120, 100, 0, 0), (160, 170, 40, 0), (240, 220, 90, 0)],
    'secret': [(60, 0, 150, 0), (60, 0, 200, 80)],
    'won': [(200, 150, 150, 0), (200, 200, 200, 90), (450, 240, 200, 90)],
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
        // Derselbe Weg wie in Pyrojet: beide Motoren gemeinsam mit dem stärkeren Wert.
        final strong = amp(low) > amp(high) ? amp(low) : amp(high);
        final ok = await _channel.invokeMethod<bool>('rumble', {'ms': ms, 'amp': strong}) ?? false;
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
