import 'dart:async';
import 'dart:io';

import 'package:camera/camera.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/components/navbar/global_nav.dart';

/// Kamera für Zählerfotos: Rückkamera, Tippen zum Scharfstellen, Zoom und zuschaltbares Dauerlicht.
/// Liefert den Pfad der JPEG-Datei (der Aufrufer löscht sie) oder `null`.
class MeterCameraPage extends StatefulWidget {
  const MeterCameraPage({super.key});

  static Future<String?> open(BuildContext context) =>
      Navigator.of(context).push<String>(MaterialPageRoute(fullscreenDialog: true, builder: (_) => const MeterCameraPage()));

  @override
  State<MeterCameraPage> createState() => _MeterCameraPageState();
}

class _MeterCameraPageState extends State<MeterCameraPage> with WidgetsBindingObserver {
  CameraController? _camera;
  String? _error, _shot;
  var _torch = false, _busy = false;
  double _zoom = 1, _minZoom = 1, _maxZoom = 1;

  @override
  void initState() {
    super.initState();
    NavSuppress.enter();
    WidgetsBinding.instance.addObserver(this);
    unawaited(_start());
  }

  @override
  void dispose() {
    NavSuppress.exit();
    WidgetsBinding.instance.removeObserver(this);
    unawaited(_camera?.dispose());
    // Nicht verwendete Aufnahme sofort löschen.
    _discard();
    super.dispose();
  }

  void _discard() {
    final shot = _shot;
    _shot = null;
    if (shot == null) return;
    try {
      File(shot).deleteSync();
    } on FileSystemException {
      // schon weg
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.inactive) {
      final old = _camera;
      _camera = null;
      unawaited(old?.dispose());
      if (mounted) setState(() {});
    } else if (state == AppLifecycleState.resumed && _camera == null && _shot == null) {
      unawaited(_start());
    }
  }

  Future<void> _start() async {
    try {
      final all = await availableCameras();
      if (all.isEmpty) throw CameraException('none', 'Keine Kamera gefunden.');
      final back = all.firstWhere((c) => c.lensDirection == CameraLensDirection.back, orElse: () => all.first);
      final c = CameraController(back, ResolutionPreset.veryHigh, enableAudio: false);
      await c.initialize();
      final min = await c.getMinZoomLevel(), max = await c.getMaxZoomLevel();
      if (!mounted) {
        await c.dispose();
        return;
      }
      setState(() {
        _camera = c;
        _minZoom = min;
        _maxZoom = max > 8 ? 8 : max;
        _zoom = min;
        _torch = false;
        _error = null;
      });
    } on Object {
      if (mounted) {
        setState(() => _error = 'Die Kamera ist nicht verfügbar. Prüfe die Erlaubnis unter Android-Einstellungen → Apps → Feder → Berechtigungen. Die Erfassung geht auch ohne Foto.');
      }
    }
  }

  Future<void> _try(Future<void> Function(CameraController c) action) async {
    final c = _camera;
    if (c == null) return;
    try {
      await action(c);
    } on CameraException {
      // Gerät kann das nicht: ohne weiter.
    }
  }

  Future<void> _take() async {
    final c = _camera;
    if (c == null || _busy) return;
    setState(() => _busy = true);
    try {
      final file = await c.takePicture();
      await _try((c) => c.setFlashMode(FlashMode.off));
      if (mounted) {
        setState(() {
          _shot = file.path;
          _torch = false;
        });
      }
    } on CameraException {
      if (mounted) setState(() => _error = 'Die Aufnahme ist fehlgeschlagen.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final shot = _shot, camera = _camera;
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(title: const Text('Zählerfoto')),
      body: SafeArea(
        child: shot != null
            ? Column(
                children: [
                  Expanded(child: InteractiveViewer(maxScale: 6, child: Image.file(File(shot), cacheWidth: 2000))),
                  OverflowBar(
                    alignment: MainAxisAlignment.center,
                    spacing: 16,
                    children: [
                      OutlinedButton(
                        onPressed: () => setState(() {
                          _discard();
                          if (_camera == null) unawaited(_start());
                        }),
                        child: const Text('Neu aufnehmen'),
                      ),
                      FilledButton(
                        onPressed: () {
                          final path = _shot;
                          _shot = null;
                          Navigator.of(context).pop(path);
                        },
                        child: const Text('Verwenden'),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                ],
              )
            : _error != null
            ? Center(child: Padding(padding: const EdgeInsets.all(24), child: Text(_error!, style: const TextStyle(color: Colors.white))))
            : camera == null
            ? const Center(child: CircularProgressIndicator())
            : Column(
                children: [
                  Expanded(
                    child: Center(
                      child: CameraPreview(
                        camera,
                        child: LayoutBuilder(
                          builder: (_, size) => GestureDetector(
                            behavior: HitTestBehavior.opaque,
                            onTapDown: (d) {
                              final point = Offset(d.localPosition.dx / size.maxWidth, d.localPosition.dy / size.maxHeight);
                              unawaited(
                                _try((c) async {
                                  await c.setFocusPoint(point);
                                  await c.setExposurePoint(point);
                                }),
                              );
                            },
                          ),
                        ),
                      ),
                    ),
                  ),
                  if (_maxZoom > _minZoom)
                    Slider(
                      min: _minZoom,
                      max: _maxZoom,
                      value: _zoom,
                      onChanged: (v) {
                        setState(() => _zoom = v);
                        unawaited(_try((c) => c.setZoomLevel(v)));
                      },
                    ),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                    children: [
                      IconButton.filledTonal(
                        tooltip: _torch ? 'Licht aus' : 'Licht an',
                        isSelected: _torch,
                        iconSize: 30,
                        icon: Icon(_torch ? Icons.flashlight_on : Icons.flashlight_off),
                        onPressed: () {
                          setState(() => _torch = !_torch);
                          unawaited(_try((c) => c.setFlashMode(_torch ? FlashMode.torch : FlashMode.off)));
                        },
                      ),
                      IconButton.filled(tooltip: 'Aufnehmen', iconSize: 44, icon: const Icon(Icons.camera_alt), onPressed: _busy ? null : _take),
                      const SizedBox(width: 48),
                    ],
                  ),
                  const SizedBox(height: 12),
                ],
              ),
      ),
    );
  }
}
