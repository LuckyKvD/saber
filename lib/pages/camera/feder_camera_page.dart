import 'dart:async';
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:saber/components/navbar/global_nav.dart';
import 'package:saber/pages/camera/camera_backend.dart';

/// Feder-Kamera für das Tagebuch: startet immer mit der Frontkamera (Selfie),
/// umschalten geht per Knopf. Liefert per `Navigator.pop` den Pfad der aufgenommenen
/// Datei (JPEG oder MP4) oder null bei Abbruch. Der Aufrufer löscht die Datei danach.
class FederCameraPage extends StatefulWidget {
  const FederCameraPage({super.key, required this.video, this.backend = const PluginCameraBackend(), this.maxSeconds = 120});

  final bool video;
  final CameraBackend backend;

  /// Längste Videoaufnahme; danach stoppt sie von selbst.
  final int maxSeconds;

  /// Öffnet die Kamera und gibt den Dateipfad zurück (oder null).
  static Future<String?> open(BuildContext context, {required bool video, CameraBackend backend = const PluginCameraBackend()}) {
    return Navigator.of(context).push<String>(
      MaterialPageRoute(fullscreenDialog: true, builder: (_) => FederCameraPage(video: video, backend: backend)),
    );
  }

  @override
  State<FederCameraPage> createState() => _FederCameraPageState();
}

class _FederCameraPageState extends State<FederCameraPage> with WidgetsBindingObserver {
  List<CameraLens> _lenses = const [];
  var _index = 0;
  CameraSession? _session;
  String? _error;
  var _busy = true;
  var _recording = false;
  var _elapsed = 0;
  Timer? _tick;

  @override
  void initState() {
    super.initState();
    NavSuppress.enter();
    WidgetsBinding.instance.addObserver(this);
    unawaited(_start());
  }

  Future<void> _start() async {
    try {
      final lenses = await widget.backend.lenses();
      if (lenses.isEmpty) throw StateError('Keine Kamera gefunden.');
      final front = lenses.indexWhere((l) => l.front);
      _lenses = lenses;
      _index = front < 0 ? 0 : front;
      await _openCurrent();
    } on Object catch (e) {
      if (mounted) setState(() => _error = _explain(e));
    }
  }

  String _explain(Object e) {
    final t = e.toString();
    if (t.contains('Denied') || t.contains('denied') || t.contains('Permission')) {
      return 'Ohne Erlaubnis für die Kamera (und beim Video das Mikrofon) geht es nicht. Android-Einstellungen → Apps → Feder → Berechtigungen.';
    }
    return 'Kamera nicht verfügbar: $t';
  }

  Future<void> _openCurrent() async {
    setState(() => _busy = true);
    final old = _session;
    _session = null;
    await old?.dispose();
    final s = await widget.backend.open(_lenses[_index], video: widget.video);
    if (!mounted) {
      await s.dispose();
      return;
    }
    setState(() {
      _session = s;
      _busy = false;
    });
  }

  Future<void> _switch() async {
    if (_lenses.length < 2 || _recording || _busy) return;
    _index = (_index + 1) % _lenses.length;
    try {
      await _openCurrent();
    } on Object catch (e) {
      if (mounted) setState(() => _error = _explain(e));
    }
  }

  Future<void> _shutter() async {
    final s = _session;
    if (s == null || _busy) return;
    try {
      if (!widget.video) {
        setState(() => _busy = true);
        final path = await s.takePhoto();
        if (mounted) Navigator.of(context).pop(path);
        return;
      }
      if (!_recording) {
        await s.startVideo();
        _elapsed = 0;
        _tick = Timer.periodic(const Duration(seconds: 1), (_) {
          if (!mounted) return;
          setState(() => _elapsed++);
          if (_elapsed >= widget.maxSeconds) unawaited(_shutter());
        });
        setState(() => _recording = true);
      } else {
        _tick?.cancel();
        setState(() {
          _recording = false;
          _busy = true;
        });
        final path = await s.stopVideo();
        if (mounted) Navigator.of(context).pop(path);
      }
    } on Object catch (e) {
      if (mounted) setState(() => _error = _explain(e));
    }
  }

  Future<void> _close() async {
    final s = _session;
    _tick?.cancel();
    if (_recording && s != null) {
      _recording = false;
      try {
        final path = await s.stopVideo();
        await File(path).delete();
      } on Object {
        // Abbruch: die halbe Aufnahme wird verworfen
      }
    }
    if (mounted) Navigator.of(context).pop();
  }

  /// Geht die App in den Hintergrund, wird sofort alles beendet: eine laufende
  /// Videoaufnahme stoppt (das bis dahin Aufgenommene bleibt erhalten), die Kamera schließt.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.hidden && state != AppLifecycleState.paused) return;
    if (_leaving) return;
    _leaving = true;
    unawaited(_stopForBackground());
  }

  var _leaving = false;

  Future<void> _stopForBackground() async {
    final s = _session;
    _tick?.cancel();
    String? path;
    if (_recording && s != null) {
      _recording = false;
      try {
        path = await s.stopVideo();
      } on Object {
        path = null;
      }
    }
    if (mounted) Navigator.of(context).pop(path);
  }

  @override
  void dispose() {
    NavSuppress.exit();
    WidgetsBinding.instance.removeObserver(this);
    _tick?.cancel();
    unawaited(_session?.dispose());
    super.dispose();
  }

  String _clock(int s) => '${s ~/ 60}:${(s % 60).toString().padLeft(2, '0')}';

  @override
  Widget build(BuildContext context) {
    final lens = _lenses.isEmpty ? null : _lenses[_index];
    return PopScope(
      canPop: !_recording,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) unawaited(_close());
      },
      child: Scaffold(
        backgroundColor: Colors.black,
        body: SafeArea(
          child: _error != null
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(_error!, textAlign: TextAlign.center, style: const TextStyle(color: Colors.white)),
                        const SizedBox(height: 16),
                        FilledButton(key: const Key('camera-close'), onPressed: () => Navigator.of(context).pop(), child: const Text('Schließen')),
                      ],
                    ),
                  ),
                )
              : Stack(
                  children: [
                    Positioned.fill(child: Center(child: _session == null ? const CircularProgressIndicator() : _session!.preview())),
                    Positioned(
                      left: 8,
                      top: 8,
                      child: IconButton(
                        key: const Key('camera-cancel'),
                        color: Colors.white,
                        icon: const Icon(Icons.close),
                        tooltip: 'Abbrechen',
                        onPressed: _close,
                      ),
                    ),
                    if (_recording)
                      Positioned(
                        top: 16,
                        left: 0,
                        right: 0,
                        child: Center(
                          child: Text(
                            '● ${_clock(_elapsed)} / ${_clock(widget.maxSeconds)}',
                            key: const Key('camera-clock'),
                            style: const TextStyle(color: Colors.redAccent, fontSize: 18, fontWeight: FontWeight.w600),
                          ),
                        ),
                      ),
                    Positioned(
                      left: 0,
                      right: 0,
                      bottom: 24,
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                        children: [
                          const SizedBox(width: 56),
                          GestureDetector(
                            key: const Key('camera-shutter'),
                            onTap: _shutter,
                            child: Container(
                              width: 76,
                              height: 76,
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                border: Border.all(color: Colors.white, width: 4),
                              ),
                              padding: const EdgeInsets.all(6),
                              child: DecoratedBox(
                                decoration: BoxDecoration(
                                  color: widget.video ? Colors.red : Colors.white,
                                  shape: _recording ? BoxShape.rectangle : BoxShape.circle,
                                  borderRadius: _recording ? BorderRadius.circular(8) : null,
                                ),
                              ),
                            ),
                          ),
                          SizedBox(
                            width: 56,
                            child: _lenses.length > 1 && !_recording
                                ? IconButton(
                                    key: const Key('camera-switch'),
                                    color: Colors.white,
                                    iconSize: 32,
                                    tooltip: lens != null && lens.front ? 'Hauptkamera' : 'Selfie-Kamera',
                                    icon: const Icon(Icons.cameraswitch),
                                    onPressed: _switch,
                                  )
                                : null,
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
        ),
      ),
    );
  }
}
