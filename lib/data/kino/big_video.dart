import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Video allein auf dem zweiten Bildschirm (Smart View, Kabel). Der Player läuft
/// in Android; hier stehen nur sein Zustand und die Fernbedienung.
class BigVideo extends ChangeNotifier {
  static const channel = MethodChannel('de.luckykvd.feder/bigvideo');

  /// Anhebung der Lautheit in Millibel (0 = aus), gilt bis zum Beenden der App.
  static const boostLevels = [0, 800, 1500];
  static int boost = 800;

  Timer? _poll;
  var _polling = false;

  bool active = false;
  bool playing = false;
  bool ready = false;
  bool ended = false;
  Duration position = Duration.zero;
  Duration duration = Duration.zero;
  String? error;

  /// Der zweite Bildschirm ist weg (abgesteckt, Smart View beendet).
  VoidCallback? onLost;

  /// Liefert false, wenn es keinen nutzbaren zweiten Bildschirm gibt.
  Future<bool> open(String uri, {Duration start = Duration.zero, double speed = 1, bool play = true}) async {
    final ok = await _call<bool>('open', {'uri': uri, 'startMs': start.inMilliseconds, 'speed': speed, 'play': play}) == true;
    if (!ok) return false;
    await _call<void>('boost', {'mb': boost});
    active = true;
    playing = play;
    ready = false;
    ended = false;
    error = null;
    position = start;
    duration = Duration.zero;
    _poll ??= Timer.periodic(const Duration(milliseconds: 500), (_) => unawaited(refresh()));
    notifyListeners();
    return true;
  }

  Future<void> refresh() async {
    if (!active || _polling) return;
    _polling = true;
    try {
      final s = await _call<Map<Object?, Object?>>('state');
      if (s == null || !active) return;
      position = Duration(milliseconds: (s['position'] as num?)?.toInt() ?? 0);
      duration = Duration(milliseconds: (s['duration'] as num?)?.toInt() ?? 0);
      playing = s['playing'] == true;
      ready = s['ready'] == true;
      ended = s['ended'] == true;
      error = s['error'] as String?;
      final lost = s['connected'] != true;
      if (lost) _stopPolling();
      notifyListeners();
      if (lost) onLost?.call();
    } finally {
      _polling = false;
    }
  }

  Future<void> playPause() async {
    playing = !playing;
    notifyListeners();
    await _call<void>(playing ? 'play' : 'pause');
  }

  Future<void> pause() async {
    playing = false;
    notifyListeners();
    await _call<void>('pause');
  }

  Future<void> seekTo(Duration to) async {
    var t = to < Duration.zero ? Duration.zero : to;
    if (duration > Duration.zero && t > duration) t = duration;
    position = t;
    notifyListeners();
    await _call<void>('seek', {'ms': t.inMilliseconds});
  }

  Future<void> cycleBoost() async {
    boost = boostLevels[(boostLevels.indexOf(boost) + 1) % boostLevels.length];
    notifyListeners();
    await _call<void>('boost', {'mb': boost});
  }

  /// Lautstärke des Geräts (und damit des zweiten Bildschirms) einen Schritt rauf oder runter.
  Future<void> volume(int dir) => _call<void>('volume', {'dir': dir});

  Future<void> setSpeed(double v) => _call<void>('speed', {'speed': v});

  /// Beendet die Wiedergabe und liefert die letzte Stelle.
  Future<Duration> close() async {
    if (!active) return position;
    await refresh();
    final at = position;
    _stopPolling();
    await _call<void>('close');
    notifyListeners();
    return at;
  }

  void _stopPolling() {
    _poll?.cancel();
    _poll = null;
    active = false;
    playing = false;
  }

  Future<T?> _call<T>(String method, [Map<String, Object?>? args]) async {
    try {
      return await channel.invokeMethod<T>(method, args);
    } on PlatformException {
      return null;
    } on MissingPluginException {
      return null;
    }
  }
}
