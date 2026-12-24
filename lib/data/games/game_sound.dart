import 'dart:async';

import 'package:flutter/services.dart';
import 'package:saber/data/prefs.dart';

/// Leise Spielgeräusche über die Android-Seite (SoundPool). Ohne Plugin (Tests, andere Systeme) passiert nichts.
class GameSound {
  GameSound._();

  static const _ch = MethodChannel('de.luckykvd.feder/gamesound');

  /// Namen: `card`, `piece`, `dice`, `win`.
  static void play(String name, {double volume = 0.6}) {
    if (!stows.gameSound.value) return;
    unawaited(_play(name, volume));
  }

  /// Geräusch zur Wetter-Animation (`thunder`, `rain`, `wind`, `sizzle`,
  /// `snow`, `crickets`); unabhängig vom Spielton-Schalter.
  static void weather(String name, {double volume = 0.6}) => unawaited(_play(name, volume));

  static Future<void> _play(String name, double volume) async {
    try {
      // Der erste Aufruf lädt nur; deshalb einmal kurz nachfassen.
      final ok = await _ch.invokeMethod<bool>('play', {'name': name, 'volume': volume});
      if (ok == false) {
        await Future<void>.delayed(const Duration(milliseconds: 250));
        await _ch.invokeMethod<bool>('play', {'name': name, 'volume': volume});
      }
    } on MissingPluginException {
      // kein Ton auf diesem System
    } on PlatformException {
      // ignorieren
    }
  }
}
