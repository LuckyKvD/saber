import 'dart:async';

import 'package:saber/data/kino/big_video.dart';
import 'package:saber/data/net/net_policy.dart';
import 'package:saber/data/prefs.dart';
import 'package:saber/data/data_saver.dart';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:saber/data/kino/kino_library.dart';
import 'package:saber/data/kino/live_tv.dart';
import 'package:saber/data/kino/sport_channels.dart';
import 'package:video_player/video_player.dart';

/// Schlüssel des Haupt-Navigators (für das Mini-Fenster, das über dem Navigator liegt).
final kinoNavigatorKey = GlobalKey<NavigatorState>();

/// Feder-Kino: der laufende Film lebt hier, nicht in der Wiedergabeseite. So läuft er
/// weiter, wenn die Seite zum schwebenden Mini-Fenster verkleinert wird, und lässt sich
/// beim Verlassen der App ins System-Bild-in-Bild übergeben.
class KinoPlayerService extends ChangeNotifier {
  KinoPlayerService._();
  static final instance = KinoPlayerService._();

  static const _screen = MethodChannel('de.luckykvd.feder/screen');
  static const _pip = MethodChannel('de.luckykvd.feder/pip');

  final lib = KinoLibrary.instance;

  KinoFile? file;
  String title = '';
  String overview = '';
  List<KinoFile> queue = const [];
  VideoPlayerController? controller;
  String? error;
  double speed = 1.0;

  /// Verkleinert: Die Seite ist zu, das Mini-Fenster zeigt den Film.
  bool mini = false;

  /// Mini-Fenster: linke obere Ecke und Breite (Pixel in Feder-Koordinaten).
  Offset miniPos = const Offset(16, 96);
  double miniWidth = 240;

  /// Android hat das Feder-Fenster ins System-Bild-in-Bild verkleinert.
  bool inPip = false;

  bool _finishing = false;
  bool _wasPlaying = false;
  Timer? _save;
  Timer? _pauseLater;
  bool _inited = false;

  /// Video läuft auf dem zweiten Bildschirm, das Gerät ist die Fernbedienung.
  final big = BigVideo();
  bool remote = false;

  bool get active => file != null;
  bool get playing => remote ? big.playing : controller?.value.isPlaying ?? false;
  bool get ready => remote ? big.active : controller != null;
  Duration get position => remote ? big.position : controller?.value.position ?? Duration.zero;
  Duration get duration => remote ? big.duration : controller?.value.duration ?? Duration.zero;

  void _init() {
    if (_inited) return;
    _inited = true;
    _pip.setMethodCallHandler((call) async {
      if (call.method == 'home-from-pip') {
        homeFromPip();
      } else if (call.method == 'pip') {
        inPip = (call.arguments as bool?) ?? false;
        if (inPip) _pauseLater?.cancel();
        notifyListeners();
      }
    });
  }

  /// Home-Taste beim Videofenster: Feder wird groß, der Film läuft im Mini-Fenster weiter.
  @visibleForTesting
  void homeFromPip() {
    if (!active) return;
    _pauseLater?.cancel();
    inPip = false;
    mini = true;
    notifyListeners();
    // Danach gilt das automatische Bild-in-Bild wieder.
    Timer(const Duration(seconds: 2), () => unawaited(_syncPip()));
  }

  /// Startet [f]. Läuft dieselbe Datei schon, wird einfach weitergespielt.
  Future<void> start({required KinoFile f, required String title, List<KinoFile> queue = const [], String overview = ''}) async {
    _init();
    this.title = title;
    this.queue = queue;
    this.overview = overview;
    mini = false;
    if (file?.rel == f.rel && (controller != null || remote)) {
      notifyListeners();
      return;
    }
    _save ??= Timer.periodic(const Duration(seconds: 5), (_) => persist());
    unawaited(_keepOn(true));
    await open(f);
  }

  bool get isLive => file?.rel.startsWith('live:') ?? false;

  /// Live-TV: zum nächsten ([step] 1) oder vorherigen (-1) Sender der Liste, im Kreis.
  Future<void> switchLive(int step) async {
    final f = file;
    if (f == null || !isLive) return;
    // Parlamente und Sport wechseln nur untereinander, sonst gilt die Senderliste.
    final list = stationListOf(f.rel);
    final c = list != null ? list.neighbor(f.rel.substring(list.relPrefix.length), step) : LiveTv.neighbor(f.rel.substring(5), step);
    if (c == null) return;
    title = c.name;
    await open(list == null ? c.toFile() : KinoFile(rel: '${list.relPrefix}${c.name}', uri: c.url, size: 0, modified: 0));
  }

  Future<void> open(KinoFile f, {Duration? from}) async {
    final old = controller;
    persist();
    old?.removeListener(_tick);
    file = f;
    error = null;
    controller = null;
    _finishing = false;
    notifyListeners();
    await old?.dispose();
    if (f.uri.startsWith('http')) {
      final why = DataSaver.blockMessage('Dieser Beitrag') ?? await NetPolicy.gate('Dieser Beitrag');
      if (why != null) {
        error = why;
        notifyListeners();
        return;
      }
    }
    final start = from ?? Duration(milliseconds: f.rel.startsWith('live:') ? 0 : lib.progressOf(f).posMs);
    if (remote) {
      final keep = lib.progressOf(f).watched && from == null;
      if (await big.open(f.uri, start: keep ? Duration.zero : start, speed: speed)) {
        notifyListeners();
        return;
      }
      _leaveRemote();
    }
    final view = stows.videoNative.value ? VideoViewType.platformView : VideoViewType.textureView;
    final c = f.uri.startsWith('http') ? VideoPlayerController.networkUrl(Uri.parse(f.uri), viewType: view) : VideoPlayerController.contentUri(Uri.parse(f.uri), viewType: view);
    try {
      await c.initialize();
    } on Object catch (e) {
      await c.dispose();
      if (file?.rel == f.rel) {
        error = f.uri.startsWith('http') ? 'Dieser Beitrag lässt sich nicht abspielen (offline, abgelaufen oder vom Sender gesperrt): $e' : 'Diese Datei lässt sich nicht abspielen (Format oder Codec): $e';
        notifyListeners();
      }
      return;
    }
    if (file?.rel != f.rel) {
      await c.dispose();
      return;
    }
    final resume = start.inMilliseconds;
    if (resume > 5000 && resume < c.value.duration.inMilliseconds) {
      await c.seekTo(Duration(milliseconds: resume));
    }
    await c.setPlaybackSpeed(speed);
    c.addListener(_tick);
    controller = c;
    notifyListeners();
    await c.play();
    unawaited(_syncPip());
  }

  void _tick() {
    final c = controller;
    if (c == null) return;
    final v = c.value;
    if (!_finishing && !(file?.rel.startsWith('live:') ?? false) && v.duration > Duration.zero && v.position >= v.duration - const Duration(milliseconds: 500) && !v.isPlaying) {
      _finishing = true;
      unawaited(next());
    }
    if (v.isPlaying != _wasPlaying) {
      _wasPlaying = v.isPlaying;
      unawaited(_syncPip());
    }
    notifyListeners();
  }

  void persist() {
    final f = file;
    if (f == null || f.rel.startsWith('live:')) return;
    if (!remote && !(controller?.value.isInitialized ?? false)) return;
    // Ohne Gesamtlänge (noch am Laden) nichts überschreiben.
    if (duration <= Duration.zero) return;
    unawaited(lib.saveProgress(f, position.inMilliseconds, duration.inMilliseconds));
  }

  void _onBig() {
    if (!remote) return;
    if (big.error != null) error = 'Der zweite Bildschirm kann diesen Beitrag nicht abspielen (${big.error}).';
    if (big.ended && !_finishing && !isLive) {
      _finishing = true;
      unawaited(next());
      return;
    }
    notifyListeners();
  }

  void _leaveRemote() {
    remote = false;
    big.removeListener(_onBig);
    big.onLost = null;
  }

  /// Weiter auf dem zweiten Bildschirm. Liefert false, wenn keiner nutzbar ist.
  Future<bool> toBigScreen() async {
    final f = file;
    if (f == null || remote) return remote;
    final at = isLive ? Duration.zero : controller?.value.position ?? Duration.zero;
    final wasPlaying = controller?.value.isPlaying ?? true;
    if (!await big.open(f.uri, start: at, speed: speed, play: wasPlaying)) return false;
    remote = true;
    error = null;
    _finishing = false;
    big
      ..addListener(_onBig)
      ..onLost = () => unawaited(toDevice(paused: true));
    final old = controller;
    old?.removeListener(_tick);
    controller = null;
    notifyListeners();
    await old?.dispose();
    await _setPip(false, 16, 9);
    return true;
  }

  /// Zurück auf dieses Gerät, an derselben Stelle.
  Future<void> toDevice({bool paused = false}) async {
    if (!remote) return;
    persist();
    big.onLost = null;
    final at = await big.close();
    _leaveRemote();
    final f = file;
    if (f == null) return;
    await open(f, from: at);
    if (paused) await controller?.pause();
  }

  KinoFile? get previousFile {
    final f = file;
    if (f == null) return null;
    final i = queue.indexWhere((x) => x.rel == f.rel);
    return i > 0 ? queue[i - 1] : null;
  }

  KinoFile? get nextFile {
    final f = file;
    if (f == null) return null;
    final i = queue.indexWhere((x) => x.rel == f.rel);
    return i >= 0 && i + 1 < queue.length ? queue[i + 1] : null;
  }

  /// Folge zu Ende: speichern und die nächste starten, sonst schließen.
  Future<void> next() async {
    final c = controller;
    final f = file;
    if ((c != null || remote) && f != null && !f.rel.startsWith('live:') && duration > Duration.zero) {
      await lib.saveProgress(f, duration.inMilliseconds, duration.inMilliseconds);
    }
    final n = nextFile;
    if (n != null) {
      await open(n);
    } else {
      await close();
    }
  }

  /// Videodarstellung wechseln und an derselben Stelle weiterspielen.
  Future<void> toggleNative() async {
    stows.videoNative.value = !stows.videoNative.value;
    final f = file;
    if (f == null || remote) return;
    await open(f, from: isLive ? Duration.zero : position);
  }

  Future<void> seekTo(Duration to) async {
    if (remote) return big.seekTo(to);
    await controller?.seekTo(to);
  }

  Future<void> seekBy(int sec) async {
    if (remote) return big.seekTo(big.position + Duration(seconds: sec));
    final c = controller;
    if (c == null) return;
    final t = c.value.position + Duration(seconds: sec);
    await c.seekTo(t < Duration.zero ? Duration.zero : (t > c.value.duration ? c.value.duration : t));
  }

  Future<void> playPause() async {
    if (remote) return big.playPause();
    final c = controller;
    if (c == null) return;
    if (c.value.isPlaying) {
      await c.pause();
    } else {
      await c.play();
    }
  }

  Future<void> setSpeed(double v) async {
    speed = v;
    await controller?.setPlaybackSpeed(v);
    if (remote) await big.setSpeed(v);
    notifyListeners();
  }

  /// Seite zu, Film läuft im Mini-Fenster weiter.
  void minimize() {
    mini = true;
    notifyListeners();
  }

  void expand() {
    mini = false;
    notifyListeners();
  }

  void cycleMiniSize() {
    miniWidth = miniWidth < 280 ? 340 : (miniWidth < 400 ? 460 : 240);
    notifyListeners();
  }

  Future<void> close() async {
    persist();
    _save?.cancel();
    _save = null;
    _pauseLater?.cancel();
    if (remote) {
      _leaveRemote();
      await big.close();
    }
    final c = controller;
    c?.removeListener(_tick);
    controller = null;
    file = null;
    mini = false;
    inPip = false;
    error = null;
    _wasPlaying = false;
    notifyListeners();
    await c?.dispose();
    await _keepOn(false);
    await _setPip(false, 16, 9);
  }

  /// App im Hintergrund: läuft der Film, übernimmt das System-Bild-in-Bild (siehe [_syncPip]);
  /// sonst wird nach kurzer Wartezeit pausiert.
  void onAppPaused() {
    if (!active) return;
    persist();
    // Auf dem zweiten Bildschirm läuft der Film weiter.
    if (remote) return;
    _pauseLater?.cancel();
    _pauseLater = Timer(const Duration(milliseconds: 900), () {
      if (!inPip) unawaited(controller?.pause());
    });
  }

  void onAppResumed() => _pauseLater?.cancel();

  // ------------------------------------------------------------------ nativ

  Future<void> _keepOn(bool on) async {
    try {
      await _screen.invokeMethod<void>('keepOn', {'on': on});
    } on Object {
      // nicht Android: egal
    }
  }

  Future<void> _setPip(bool enabled, int w, int h) async {
    try {
      await _pip.invokeMethod<void>('set', {'enabled': enabled, 'w': w, 'h': h});
    } on Object {
      // nicht Android oder kein PiP: egal
    }
  }

  /// Automatisches Bild-in-Bild nur, solange ein Film läuft.
  Future<void> _syncPip() async {
    final v = controller?.value;
    var w = 16;
    var h = 9;
    if (v != null && v.isInitialized && v.size.width > 0 && v.size.height > 0) {
      w = v.size.width.round();
      h = v.size.height.round();
    }
    await _setPip(playing, w, h);
  }
}
