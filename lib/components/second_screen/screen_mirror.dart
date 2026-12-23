import 'dart:async';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart' show RenderRepaintBoundary;
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/data/pptx/second_screen.dart';

/// Spiegelt einen Ausschnitt der Oberfläche auf den zweiten Bildschirm
/// (Smart View, Kabel). Gezeigt wird nur, was in [area] liegt; das Gerät
/// bleibt das Steuerpult. Nur auf Knopfdruck.
class ScreenMirror {
  final _boundary = GlobalKey();
  final on = ValueNotifier(false);
  Timer? _timer;
  var _busy = false;
  Uint32List? _last;
  BuildContext? _context;

  /// Es gibt nur einen zweiten Bildschirm: ein neuer Spiegel löst den alten ab.
  static ScreenMirror? _active;

  static const interval = Duration(milliseconds: 400);
  static const _keepScreen = MethodChannel('de.luckykvd.feder/screen');

  /// Ersatz für das Abfotografieren in Tests.
  @visibleForTesting
  static Future<(Uint8List, int, int)?> Function()? debugCapture;

  /// Der Bereich, der gespiegelt werden kann.
  Widget area(Widget child, {Color? background}) => RepaintBoundary(
    key: _boundary,
    child: Builder(
      builder: (context) => ColoredBox(color: background ?? Theme.of(context).scaffoldBackgroundColor, child: child),
    ),
  );

  Widget button({Color? color}) => ValueListenableBuilder<bool>(
    valueListenable: on,
    builder: (context, active, _) => IconButton(
      key: const Key('mirror-button'),
      tooltip: active ? 'Zweiten Bildschirm beenden' : 'Auf zweiten Bildschirm',
      color: color,
      isSelected: active,
      icon: Icon(active ? Icons.cast_connected : Icons.cast),
      onPressed: () => unawaited(active ? stop() : start(context)),
    ),
  );

  Future<void> start(BuildContext context) async {
    _context = context;
    final screens = await SecondScreen.displays();
    if (!screens.any((s) => s.usable)) {
      unawaited(SecondScreen.choose());
      _say(['Kein nutzbarer zweiter Bildschirm. Bitte in der Auswahl verbinden (oder Kabel) und dann noch einmal tippen.', for (final s in screens) s.description].join('\n'));
      return;
    }
    await _active?.stop();
    _active = this;
    _last = null;
    on.value = true;
    unawaited(_keepOn(true));
    _timer = Timer.periodic(interval, (_) => unawaited(_send()));
    await _send();
  }

  Future<void> stop() async {
    _timer?.cancel();
    _timer = null;
    _last = null;
    if (!on.value) return;
    on.value = false;
    if (identical(_active, this)) _active = null;
    unawaited(_keepOn(false));
    await SecondScreen.close();
  }

  void dispose() {
    if (on.value) {
      _timer?.cancel();
      if (identical(_active, this)) _active = null;
      unawaited(_keepOn(false));
      unawaited(SecondScreen.close());
    }
    _context = null;
    on.dispose();
  }

  Future<void> _keepOn(bool value) async {
    try {
      await _keepScreen.invokeMethod<void>('keepOn', {'on': value});
    } on PlatformException {
      // nur Komfort
    } on MissingPluginException {
      // nur Komfort
    }
  }

  void _say(String message) {
    final context = _context;
    if (context == null || !context.mounted) return;
    ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(content: Text(message)));
  }

  /// Überträgt nur, wenn sich das Bild geändert hat.
  Future<void> _send() async {
    if (_busy || !on.value) return;
    _busy = true;
    try {
      final shot = await (debugCapture ?? _capture)();
      if (shot == null || !on.value) return;
      final (bytes, width, height) = shot;
      final words = bytes.buffer.asUint32List(bytes.offsetInBytes, bytes.lengthInBytes ~/ 4);
      if (_last != null && listEquals(_last, words)) return;
      final problem = await SecondScreen.showRaw(bytes, width, height);
      if (problem != null) {
        _say(problem);
        await stop();
        return;
      }
      _last = words;
    } finally {
      _busy = false;
    }
  }

  Future<(Uint8List, int, int)?> _capture() async {
    final box = _boundary.currentContext?.findRenderObject();
    if (box is! RenderRepaintBoundary || !box.hasSize || box.size.isEmpty) return null;
    final ratio = [1920 / box.size.width, 1080 / box.size.height].reduce((a, b) => a < b ? a : b);
    try {
      final image = await box.toImage(pixelRatio: ratio);
      try {
        final data = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
        return data == null ? null : (data.buffer.asUint8List(), image.width, image.height);
      } finally {
        image.dispose();
      }
    } catch (_) {
      // Gerade nicht darstellbar (z. B. verdeckt): beim nächsten Takt wieder.
      return null;
    }
  }
}
