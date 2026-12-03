import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/data/kino/kino_library.dart';
import 'package:saber/data/kino/kino_parse.dart';
import 'package:video_player/video_player.dart';

/// Feder-Kino: eigener Player. Querformat = Vollbild mit Steuerung zum Einblenden;
/// Hochformat = Bild oben, darunter Steuerung, Titel und bei Serien die Folgen.
class KinoPlayerPage extends StatefulWidget {
  const KinoPlayerPage({super.key, required this.file, required this.title, this.queue = const [], this.overview = ''});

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

class _KinoPlayerPageState extends State<KinoPlayerPage> with WidgetsBindingObserver {
  static const _screen = MethodChannel('de.luckykvd.feder/screen');
  final lib = KinoLibrary.instance;

  late KinoFile _file = widget.file;
  VideoPlayerController? _c;
  String? _error;
  var _controls = true;
  var _speed = 1.0;
  Timer? _hide;
  Timer? _save;
  var _finishing = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    unawaited(SystemChrome.setPreferredOrientations(DeviceOrientation.values));
    unawaited(_keepOn(true));
    unawaited(_open(_file));
    _save = Timer.periodic(const Duration(seconds: 5), (_) => _persist());
  }

  Future<void> _keepOn(bool on) async {
    try {
      await _screen.invokeMethod<void>('keepOn', {'on': on});
    } on Object {
      // nicht Android: egal
    }
  }

  Future<void> _open(KinoFile f) async {
    final old = _c;
    _persist();
    setState(() {
      _file = f;
      _error = null;
      _c = null;
      _finishing = false;
    });
    await old?.dispose();
    final c = VideoPlayerController.contentUri(Uri.parse(f.uri));
    try {
      await c.initialize();
    } on Object catch (e) {
      await c.dispose();
      if (mounted) setState(() => _error = 'Diese Datei lässt sich nicht abspielen (Format oder Codec): $e');
      return;
    }
    if (!mounted) {
      await c.dispose();
      return;
    }
    final resume = lib.progressOf(f).posMs;
    if (resume > 5000 && resume < c.value.duration.inMilliseconds) {
      await c.seekTo(Duration(milliseconds: resume));
    }
    await c.setPlaybackSpeed(_speed);
    c.addListener(_tick);
    setState(() => _c = c);
    await c.play();
    _scheduleHide();
  }

  void _tick() {
    final c = _c;
    if (c == null || !mounted) return;
    final v = c.value;
    if (!_finishing && v.duration > Duration.zero && v.position >= v.duration - const Duration(milliseconds: 500) && !v.isPlaying) {
      _finishing = true;
      unawaited(_next());
    }
    setState(() {});
  }

  void _persist() {
    final c = _c;
    if (c == null || !c.value.isInitialized) return;
    unawaited(lib.saveProgress(_file, c.value.position.inMilliseconds, c.value.duration.inMilliseconds));
  }

  KinoFile? get _nextFile {
    final i = widget.queue.indexWhere((f) => f.rel == _file.rel);
    return i >= 0 && i + 1 < widget.queue.length ? widget.queue[i + 1] : null;
  }

  Future<void> _next() async {
    final c = _c;
    if (c != null) {
      await lib.saveProgress(_file, c.value.duration.inMilliseconds, c.value.duration.inMilliseconds);
    }
    final n = _nextFile;
    if (n != null && mounted) {
      await _open(n);
    } else if (mounted) {
      Navigator.of(context).maybePop();
    }
  }

  void _scheduleHide() {
    _hide?.cancel();
    _hide = Timer(const Duration(seconds: 4), () {
      if (mounted && (_c?.value.isPlaying ?? false)) setState(() => _controls = false);
    });
  }

  void _toggleControls() {
    setState(() => _controls = !_controls);
    if (_controls) _scheduleHide();
  }

  Future<void> _seekBy(int sec) async {
    final c = _c;
    if (c == null) return;
    final t = c.value.position + Duration(seconds: sec);
    await c.seekTo(t < Duration.zero ? Duration.zero : (t > c.value.duration ? c.value.duration : t));
    _scheduleHide();
  }

  Future<void> _playPause() async {
    final c = _c;
    if (c == null) return;
    if (c.value.isPlaying) {
      await c.pause();
      _hide?.cancel();
    } else {
      await c.play();
      _scheduleHide();
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused) {
      _persist();
      unawaited(_c?.pause());
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _hide?.cancel();
    _save?.cancel();
    _persist();
    _c?.removeListener(_tick);
    unawaited(_c?.dispose());
    unawaited(_keepOn(false));
    unawaited(SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge));
    super.dispose();
  }

  Widget _video() {
    final c = _c;
    if (_error != null) {
      return Center(child: Padding(padding: const EdgeInsets.all(24), child: Text(_error!, style: const TextStyle(color: Colors.white), textAlign: TextAlign.center)));
    }
    if (c == null) return const Center(child: CircularProgressIndicator());
    return Center(
      child: AspectRatio(aspectRatio: c.value.aspectRatio == 0 ? 16 / 9 : c.value.aspectRatio, child: VideoPlayer(c)),
    );
  }

  Widget _bar({required bool dark}) {
    final c = _c;
    final fg = dark ? Colors.white : Theme.of(context).colorScheme.onSurface;
    final dur = c?.value.duration ?? Duration.zero;
    final pos = c?.value.position ?? Duration.zero;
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
                onChanged: c == null ? null : (v) => unawaited(c.seekTo(Duration(milliseconds: v.toInt()))),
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
                _speed = v;
                unawaited(_c?.setPlaybackSpeed(v));
                setState(() {});
              },
              itemBuilder: (_) => [for (final s in const [0.75, 1.0, 1.25, 1.5, 2.0]) PopupMenuItem(value: s, child: Text('${s}x'))],
            ),
            IconButton(key: const Key('kino-back10'), tooltip: '10 Sekunden zurück', icon: Icon(Icons.replay_10, color: fg), onPressed: () => _seekBy(-10)),
            IconButton(
              key: const Key('kino-play'),
              iconSize: 44,
              tooltip: 'Abspielen / Pause',
              icon: Icon((c?.value.isPlaying ?? false) ? Icons.pause_circle : Icons.play_circle, color: fg),
              onPressed: _playPause,
            ),
            IconButton(key: const Key('kino-fwd30'), tooltip: '30 Sekunden vor', icon: Icon(Icons.forward_30, color: fg), onPressed: () => _seekBy(30)),
            if (_nextFile != null) IconButton(key: const Key('kino-next'), tooltip: 'Nächste Folge', icon: Icon(Icons.skip_next, color: fg), onPressed: _next),
          ],
        ),
      ],
    );
  }

  Widget _landscape() {
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
    return Scaffold(
      backgroundColor: Colors.black,
      body: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: _toggleControls,
        child: Stack(
          children: [
            Positioned.fill(child: _video()),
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
    if (n.kind == KinoKind.episode) {
      final s = (n.season ?? 0).toString().padLeft(2, '0');
      final e = (n.episode ?? 0).toString().padLeft(2, '0');
      return '${widget.title}  ·  S${s}E$e${n.episodeTitle.isEmpty ? '' : '  ·  ${n.episodeTitle}'}';
    }
    return widget.title;
  }

  Widget _portrait() {
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    final cs = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(title: Text(widget.title, maxLines: 1, overflow: TextOverflow.ellipsis)),
      body: SafeArea(
        child: Column(
          children: [
            GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: _playPause,
              child: Container(color: Colors.black, height: MediaQuery.sizeOf(context).width * 9 / 16, width: double.infinity, child: _video()),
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

  @override
  Widget build(BuildContext context) {
    final landscape = MediaQuery.orientationOf(context) == Orientation.landscape;
    return PopScope(
      onPopInvokedWithResult: (_, _) => _persist(),
      child: landscape ? _landscape() : _portrait(),
    );
  }
}
