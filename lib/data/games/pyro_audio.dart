import 'dart:async';

import 'package:flutter/services.dart';
import 'package:saber/data/prefs.dart';

/// Töne, Musik und Controller-Rüttler von Pyrojet. Ohne Android-Seite (Tests) passiert nichts.
class PyroAudio {
  PyroAudio._();

  static const _snd = MethodChannel('de.luckykvd.feder/gamesound');
  static const _mus = MethodChannel('de.luckykvd.feder/gamemusic');
  static const _rum = MethodChannel('de.luckykvd.feder/rumble');

  /// Ereignis des Spielkerns -> Klangdatei (ohne `.wav`).
  static const sounds = {
    'shoot': 'pyro_laser',
    'bomb': 'pyro_bomb',
    'bang': 'pyro_bang',
    'fuelbang': 'pyro_fuelbang',
    'fireball': 'pyro_fireball',
    'low': 'pyro_low',
    'die': 'pyro_die',
    'extra': 'pyro_extra',
    'clear': 'pyro_clear',
    'hit': 'pyro_bang',
    'thud': 'pyro_bang',
    'eshot': 'pyro_laser',
    'missile': 'pyro_bomb',
    'power': 'pyro_extra',
    'blast': 'pyro_bang',
  };

  /// Lautstärkefaktor je Ereignis (Standard 1).
  static const soundScale = {'bang': 0.8, 'hit': 0.5, 'thud': 0.5, 'eshot': 0.35, 'missile': 0.8};

  /// Rüttler je Ereignis: (Dauer in ms, Stärke 1 bis 255).
  static const rumbles = {
    'bang': (90, 200),
    'hit': (50, 150),
    'thud': (30, 80),
    'fuelbang': (180, 230),
    'die': (1400, 255),
    'clear': (900, 255),
    'won': (1200, 255),
    'extra': (80, 150),
    'power': (120, 180),
    'blast': (220, 235),
  };

  static void sfx(String name, {double scale = 1}) {
    if (!stows.pyroSfx.value) return;
    unawaited(_play(name, (stows.pyroSfxVol.value * scale).clamp(0.0, 1.0)));
  }

  static Future<void> _play(String name, double volume) async {
    try {
      final ok = await _snd.invokeMethod<bool>('play', {'name': name, 'volume': volume});
      if (ok == false) {
        await Future<void>.delayed(const Duration(milliseconds: 250));
        await _snd.invokeMethod<bool>('play', {'name': name, 'volume': volume});
      }
    } on MissingPluginException {
      // kein Ton auf diesem System
    } on PlatformException {
      // ignorieren
    }
  }

  /// Lädt die Töne vor (Lautstärke 0), damit schon der erste Schuss klingt.
  static void preload() {
    for (final n in sounds.values) {
      unawaited(_play(n, 0));
    }
    unawaited(_play('pyro_ufo', 0));
  }

  static Future<void> musicStart() async {
    if (!stows.pyroMusic.value) return;
    await _music('start', {'path': stows.pyroMusicPath.value.isEmpty ? null : stows.pyroMusicPath.value, 'volume': stows.pyroMusicVol.value});
  }

  static Future<void> musicVolume() => _music('volume', {'volume': stows.pyroMusicVol.value});
  static Future<void> musicPause() => _music('pause', const {});
  static Future<void> musicResume() => stows.pyroMusic.value ? _music('resume', const {}) : Future.value();
  static Future<void> musicStop() => _music('stop', const {});

  static Future<void> _music(String m, Map<String, Object?> args) async {
    try {
      await _mus.invokeMethod<bool>(m, args);
    } on MissingPluginException {
      // keine Musik auf diesem System
    } on PlatformException {
      // ignorieren
    }
  }

  static void rumble(String event) {
    final r = rumbles[event];
    if (r == null || !stows.pyroRumble.value) return;
    unawaited(rumbleNow(r.$1, r.$2));
  }

  static Future<bool> rumbleNow(int ms, int amp) async {
    try {
      return await _rum.invokeMethod<bool>('rumble', {'ms': ms, 'amp': amp}) ?? false;
    } on MissingPluginException {
      return false;
    } on PlatformException {
      return false;
    }
  }

  /// Ist ein Controller verbunden, der Gamepad-Tasten meldet?
  static Future<bool> controllerPresent() async {
    try {
      return await _rum.invokeMethod<bool>('has') ?? false;
    } on MissingPluginException {
      return false;
    } on PlatformException {
      return false;
    }
  }
}
