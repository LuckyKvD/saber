import 'package:camera/camera.dart';
import 'package:flutter/widgets.dart';

/// Eine Kamera des Geräts (vorn oder hinten).
class CameraLens {
  const CameraLens(this.id, {required this.front});

  /// Kennung des Plug-ins; für den Aufrufer undurchsichtig.
  final Object id;
  final bool front;
}

/// Eine geöffnete Kamera.
abstract class CameraSession {
  Widget preview();

  /// Nimmt ein Foto auf und gibt den Pfad der JPEG-Datei zurück.
  Future<String> takePhoto();

  Future<void> startVideo();

  /// Beendet die Aufnahme und gibt den Pfad der MP4-Datei zurück.
  Future<String> stopVideo();

  Future<void> dispose();
}

/// Die Kamera-Anbindung. Eine eigene Schicht, damit Oberfläche und Ablauf ohne
/// echte Kamera getestet werden können.
abstract class CameraBackend {
  Future<List<CameraLens>> lenses();

  /// Öffnet [lens]. Video: 720p mit mäßiger Datenrate (rund 3 MB pro Minute Bild und
  /// Ton), damit ein Zwei-Minuten-Video klein genug für Verschlüsselung und
  /// Nextcloud-Abgleich bleibt. Foto: 1080p, ohne Ton.
  Future<CameraSession> open(CameraLens lens, {required bool video});
}

/// Echte Kamera über das Paket `camera` (CameraX auf Android).
class PluginCameraBackend implements CameraBackend {
  const PluginCameraBackend();

  @override
  Future<List<CameraLens>> lenses() async {
    final all = await availableCameras();
    return [
      for (final c in all)
        if (c.lensDirection != CameraLensDirection.external) CameraLens(c, front: c.lensDirection == CameraLensDirection.front),
    ];
  }

  @override
  Future<CameraSession> open(CameraLens lens, {required bool video}) async {
    final controller = CameraController(
      lens.id as CameraDescription,
      video ? ResolutionPreset.high : ResolutionPreset.veryHigh,
      enableAudio: video,
      videoBitrate: video ? 3000000 : null,
    );
    await controller.initialize();
    return _PluginSession(controller);
  }
}

class _PluginSession implements CameraSession {
  _PluginSession(this._c);
  final CameraController _c;

  @override
  Widget preview() => CameraPreview(_c);

  @override
  Future<String> takePhoto() async => (await _c.takePicture()).path;

  @override
  Future<void> startVideo() => _c.startVideoRecording();

  @override
  Future<String> stopVideo() async => (await _c.stopVideoRecording()).path;

  @override
  Future<void> dispose() => _c.dispose();
}
