import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/components/dock/feder_dock.dart';
import 'package:saber/data/kino/sport_channels.dart';
import 'package:saber/pages/kino/parliament_section.dart';
import 'package:saber/components/launcher/media_popup.dart';
import 'package:saber/components/navbar/global_nav.dart';
import 'package:saber/components/second_screen/remote_control.dart';
import 'package:saber/data/kino/kino_library.dart';
import 'package:saber/data/kino/kino_parse.dart';
import 'package:saber/data/kino/kino_player_service.dart';
import 'package:saber/data/pptx/second_screen.dart';
import 'package:saber/data/prefs.dart';
import 'package:saber/pages/kino/video_stats.dart';
import 'package:video_player/video_player.dart';

/// Feder-Kino: eigener Player. Querformat = Vollbild mit Steuerung zum Einblenden;
/// Hochformat = Bild oben, darunter Steuerung, Titel und bei Serien die Folgen.
class KinoPlayerPage extends StatefulWidget {
  const KinoPlayerPage({super.key, required this.file, required this.title, this.queue = const [], this.overview = '', this.big = false});

  /// Gleich auf dem zweiten Bildschirm starten.
  final bool big;

  final KinoFile file;
  final String title;

  /// Folgen derselben Serie in Abspielreihenfolge (leer bei Filmen).
  final List<KinoFile> queue;
  final String overview;

  static String clock(Duration d) {
    final h = d.inHours;
    final m = d.inMinutes.remainder(60).toString().padLeft(2, '0');
    final s = d.inSeconds.remainder(60).toString().padLeft(2, '0');
    return h > 0 ? '$h:$m:$s' : '$m:$s';
  }

  @override
  State<KinoPlayerPage> createState() => _KinoPlayerPageState();
}

class _KinoPlayerPageState extends State<KinoPlayerPage> {
  final svc = KinoPlayerService.instance;
  final lib = KinoLibrary.instance;

  var _controls = true;
  var _stats = false;
  var _started = false;
  Timer? _hide;

  VideoPlayerController? get _c => svc.controller;
  KinoFile get _file => svc.file ?? widget.file;
  String? get _error => svc.error;
  double get _speed => svc.speed;
  KinoFile? get _nextFile => svc.nextFile;

  @override
  void initState() {
    super.initState();
    FederDock.suppress();
    MediaPopup.hide();
    svc.addListener(_changed);
    unawaited(SystemChrome.setPreferredOrientations(DeviceOrientation.values));
    // erst nach dem Aufbau, sonst baut das Mini-Fenster mitten im Aufbau um
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _started = true;
      if (mounted) unawaited(_startPlayback());
    });
  }

  Future<void> _startPlayback() async {
    await svc.start(f: widget.file, title: widget.title, queue: widget.queue, overview: widget.overview);
    if (widget.big && mounted && !svc.remote && svc.ready) await _toggleBig();
  }

  void _changed() {
    if (!mounted) return;
    // Zu Ende (keine nächste Folge): Seite schließen
    if (_started && !svc.active && !svc.mini) {
      Navigator.of(context).maybePop();
      return;
    }
    setState(() {});
  }

  Future<void> _open(KinoFile f) => svc.open(f);
  Future<void> _next() => svc.next();

  String get _title => svc.title.isEmpty ? widget.title : svc.title;

  /// Live-TV: Wischen nach links = nächster Sender, nach rechts = vorheriger (im Kreis).
  void _swipe(DragEndDetails d) {
    final v = d.primaryVelocity ?? 0;
    if (!svc.isLive || v.abs() < 300) return;
    setState(() => _controls = true);
    unawaited(svc.switchLive(v < 0 ? 1 : -1));
    _scheduleHide();
  }

  void _scheduleHide() {
    _hide?.cancel();
    _hide = Timer(const Duration(seconds: 4), () {
      if (mounted && svc.playing) setState(() => _controls = false);
    });
  }

  void _toggleControls() {
    setState(() => _controls = !_controls);
    if (_controls) _scheduleHide();
  }

  /// Auf den zweiten Bildschirm. Ohne verbundenen Bildschirm öffnet sich die Auswahl.
  Future<void> _toggleBig() async {
    if (await svc.toBigScreen()) {
      _hide?.cancel();
      if (mounted) setState(() => _controls = true);
      return;
    }
    final opened = await SecondScreen.choose();
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(opened ? 'Bildschirm verbinden, dann noch einmal auf das Fernseher-Zeichen tippen.' : 'Kein zweiter Bildschirm verbunden.')));
  }

  Widget _bigButton(Color? color) => IconButton(
    key: const Key('kino-big-btn'),
    tooltip: 'Auf zweitem Bildschirm abspielen',
    icon: Icon(Icons.tv, color: color),
    onPressed: _toggleBig,
  );

  Future<void> _seekBy(int sec) async {
    await svc.seekBy(sec);
    _scheduleHide();
  }

  Future<void> _playPause() async {
    await svc.playPause();
    if (svc.playing) {
      _scheduleHide();
    } else {
      _hide?.cancel();
    }
  }

  /// Film als schwebendes Mini-Fenster weiterlaufen lassen und zu Feder zurück.
  void _minimize() {
    svc.minimize();
    Navigator.of(context).maybePop();
  }

  @override
  void dispose() {
    FederDock.release();
    if (_navHidden) NavSuppress.exit();
    _navHidden = false;
    svc.removeListener(_changed);
    _hide?.cancel();
    // Seite weg ohne Verkleinern (z. B. Zurück): Wiedergabe beenden
    if (!svc.mini) unawaited(svc.close());
    unawaited(SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge));
    MediaPopup.unhide();
    super.dispose();
  }

  /// Zwei Knöpfe zum Eingrenzen von Ruckeln: Darstellung wechseln und Messwerte zeigen.
  List<Widget> _diagButtons(Color? color) => [
    IconButton(
      key: const Key('kino-native-btn'),
      tooltip: 'Videodarstellung wechseln (gegen Ruckeln)',
      icon: Icon(stows.videoNative.value ? Icons.hd : Icons.hd_outlined, color: color),
      onPressed: () {
        unawaited(svc.toggleNative());
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Videodarstellung: ${stows.videoNative.value ? 'Android' : 'Feder (wie bisher)'}')));
      },
    ),
    IconButton(key: const Key('kino-stats-btn'), tooltip: 'Messwerte', icon: Icon(Icons.monitor_heart_outlined, color: color), onPressed: () => setState(() => _stats = !_stats)),
  ];

  Widget _video() {
    final c = _c;
    if (_error != null) {
      final rel = svc.file?.rel ?? '';
      final list = stationListOf(rel);
      final alt = list?.byRel(rel)?.alt;
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(_error!, style: const TextStyle(color: Colors.white), textAlign: TextAlign.center),
              if (alt != null) ...[
                const SizedBox(height: 16),
                FilledButton(key: Key(rel.startsWith(SportChannels.relPrefix) ? 'sport-web' : 'parl-web'), onPressed: () => unawaited(ParliamentSection.openWeb(context, alt)), child: const Text('Webseite öffnen')),
              ],
            ],
          ),
        ),
      );
    }
    if (c == null) return const Center(child: CircularProgressIndicator());
    return Center(
      child: AspectRatio(aspectRatio: c.value.aspectRatio == 0 ? 16 / 9 : c.value.aspectRatio, child: VideoPlayer(c, key: ObjectKey(c))),
    );
  }

  Widget _bar({required bool dark}) {
    final has = svc.ready;
    final fg = dark ? Colors.white : Theme.of(context).colorScheme.onSurface;
    final dur = svc.duration;
    final pos = svc.position;
    final maxMs = dur.inMilliseconds <= 0 ? 1.0 : dur.inMilliseconds.toDouble();
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          children: [
            Text(KinoPlayerPage.clock(pos), style: TextStyle(color: fg, fontSize: 12)),
            Expanded(
              child: Slider(
                key: const Key('kino-seek'),
                value: pos.inMilliseconds.clamp(0, maxMs.toInt()).toDouble(),
                max: maxMs,
                onChanged: !has ? null : (v) => unawaited(svc.seekTo(Duration(milliseconds: v.toInt()))),
                onChangeEnd: (_) => _scheduleHide(),
              ),
            ),
            Text(KinoPlayerPage.clock(dur), style: TextStyle(color: fg, fontSize: 12)),
          ],
        ),
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            PopupMenuButton<double>(
              tooltip: 'Geschwindigkeit',
              icon: Icon(Icons.speed, color: fg),
              initialValue: _speed,
              onSelected: (v) {
                unawaited(svc.setSpeed(v));
              },
              itemBuilder: (_) => [for (final s in const [0.75, 1.0, 1.25, 1.5, 2.0]) PopupMenuItem(value: s, child: Text('${s}x'))],
            ),
            IconButton(key: const Key('kino-back10'), tooltip: '10 Sekunden zurück', icon: Icon(Icons.replay_10, color: fg), onPressed: () => _seekBy(-10)),
            IconButton(
              key: const Key('kino-play'),
              iconSize: 44,
              tooltip: 'Abspielen / Pause',
              icon: Icon(svc.playing ? Icons.pause_circle : Icons.play_circle, color: fg),
              onPressed: _playPause,
            ),
            IconButton(key: const Key('kino-fwd30'), tooltip: '30 Sekunden vor', icon: Icon(Icons.forward_30, color: fg), onPressed: () => _seekBy(30)),
            if (_nextFile != null) IconButton(key: const Key('kino-next'), tooltip: 'Nächste Folge', icon: Icon(Icons.skip_next, color: fg), onPressed: _next),
          ],
        ),
      ],
    );
  }

  /// Video läuft auf dem zweiten Bildschirm: Das Gerät zeigt die Fernbedienung.
  Widget _remote() {
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    final previous = svc.previousFile;
    return Scaffold(
      backgroundColor: Colors.black,
      body: SafeArea(
        child: RemoteControl(
          video: svc.big,
          title: _error ?? _heading(),
          live: svc.isLive,
          speed: _speed,
          onSpeed: (v) => unawaited(svc.setSpeed(v)),
          onDevice: () => unawaited(svc.toDevice()),
          onStop: () => unawaited(svc.toDevice(paused: true)),
          onBack: () => Navigator.of(context).maybePop(),
          onMini: _minimize,
          onPrevious: svc.isLive ? () => unawaited(svc.switchLive(-1)) : (previous == null ? null : () => unawaited(_open(previous))),
          onNext: svc.isLive ? () => unawaited(svc.switchLive(1)) : (_nextFile == null ? null : () => unawaited(_next())),
        ),
      ),
    );
  }

  Widget _landscape() {
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
    return Scaffold(
      backgroundColor: Colors.black,
      body: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: _toggleControls,
        onHorizontalDragEnd: _swipe,
        child: Stack(
          children: [
            Positioned.fill(child: _video()),
            if (_stats) Positioned(left: 12, top: 72, child: VideoStats(native: stows.videoNative.value)),
            if (_controls) ...[
              Positioned(
                top: 0,
                left: 0,
                right: 0,
                child: Container(
                  decoration: const BoxDecoration(gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Colors.black87, Colors.transparent])),
                  padding: const EdgeInsets.fromLTRB(8, 8, 8, 24),
                  child: SafeArea(
                    bottom: false,
                    child: Row(
                      children: [
                        IconButton(tooltip: 'Zurück', icon: const Icon(Icons.arrow_back, color: Colors.white), onPressed: () => Navigator.of(context).maybePop()),
                        Expanded(child: Text(_heading(), maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.white, fontSize: 16))),
                        ..._diagButtons(Colors.white),
                        _bigButton(Colors.white),
                        IconButton(key: const Key('kino-mini-btn'), tooltip: 'Videofenster (beim App-Start über der App)', icon: const Icon(Icons.picture_in_picture_alt, color: Colors.white), onPressed: _minimize),
                      ],
                    ),
                  ),
                ),
              ),
              Positioned(
                left: 0,
                right: 0,
                bottom: 0,
                child: Container(
                  decoration: const BoxDecoration(gradient: LinearGradient(begin: Alignment.bottomCenter, end: Alignment.topCenter, colors: [Colors.black87, Colors.transparent])),
                  padding: const EdgeInsets.fromLTRB(16, 24, 16, 8),
                  child: SafeArea(top: false, child: _bar(dark: true)),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  String _heading() {
    final n = _file.name;
    if (!_file.rel.startsWith('mediathek:') && n.kind == KinoKind.episode) {
      final s = (n.season ?? 0).toString().padLeft(2, '0');
      final e = (n.episode ?? 0).toString().padLeft(2, '0');
      return '$_title  ·  S${s}E$e${n.episodeTitle.isEmpty ? '' : '  ·  ${n.episodeTitle}'}';
    }
    return _title;
  }

  Widget _portrait() {
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    final cs = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(
        title: Text(_title, maxLines: 1, overflow: TextOverflow.ellipsis),
        actions: [
          ..._diagButtons(null),
          _bigButton(null),
          IconButton(key: const Key('kino-mini-btn'), tooltip: 'Videofenster (beim App-Start über der App)', icon: const Icon(Icons.picture_in_picture_alt), onPressed: _minimize),
        ],
      ),
      body: SafeArea(
        child: Column(
          children: [
            GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: _playPause,
              onHorizontalDragEnd: _swipe,
              child: Container(
                color: Colors.black,
                height: MediaQuery.sizeOf(context).width * 9 / 16,
                width: double.infinity,
                child: Stack(children: [Positioned.fill(child: _video()), if (_stats) Positioned(left: 4, top: 4, child: VideoStats(native: stows.videoNative.value))]),
              ),
            ),
            Padding(padding: const EdgeInsets.fromLTRB(12, 4, 12, 0), child: _bar(dark: false)),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
                children: [
                  Text(_heading(), style: Theme.of(context).textTheme.titleMedium),
                  if (widget.overview.isNotEmpty) ...[const SizedBox(height: 8), Text(widget.overview, style: TextStyle(color: cs.onSurfaceVariant))],
                  if (widget.queue.length > 1) ...[
                    const SizedBox(height: 16),
                    Text('Folgen', style: Theme.of(context).textTheme.labelLarge),
                    for (final f in widget.queue)
                      ListTile(
                        key: Key('kino-ep-${f.rel}'),
                        dense: true,
                        selected: f.rel == _file.rel,
                        leading: Icon(lib.progressOf(f).watched ? Icons.check_circle : (f.rel == _file.rel ? Icons.play_arrow : Icons.circle_outlined)),
                        title: Text('S${(f.name.season ?? 0).toString().padLeft(2, '0')}E${(f.name.episode ?? 0).toString().padLeft(2, '0')}  ${f.name.episodeTitle}', maxLines: 1, overflow: TextOverflow.ellipsis),
                        onTap: f.rel == _file.rel ? null : () => _open(f),
                      ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// Die obere Leiste von Feder ist nur im Vollbild (Querformat) weg, im Hochformat bleibt sie.
  bool _navHidden = false;

  void _syncNav(bool fullscreen) {
    if (fullscreen == _navHidden) return;
    _navHidden = fullscreen;
    if (fullscreen) {
      NavSuppress.enter();
    } else {
      NavSuppress.exit();
    }
  }

  @override
  Widget build(BuildContext context) {
    final landscape = MediaQuery.orientationOf(context) == Orientation.landscape;
    if (landscape != _navHidden) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _syncNav(landscape);
      });
    }
    if (svc.remote) return _remote();
    return landscape ? _landscape() : _portrait();
  }
}
