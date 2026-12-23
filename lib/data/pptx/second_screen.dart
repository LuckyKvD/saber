import 'package:flutter/services.dart';

/// Ein Bildschirm, wie Android ihn meldet.
class ScreenInfo {
  const ScreenInfo({required this.name, required this.width, required this.height, this.own = false, this.usable = false});
  final String name;
  final int width;
  final int height;

  /// Der Bildschirm, auf dem Feder gerade läuft.
  final bool own;

  /// Android erlaubt hier eine eigene Darstellung.
  final bool usable;

  String get description => '$name · $width × $height${own ? ' · hier läuft Feder' : usable ? ' · nutzbar' : ' · nicht nutzbar'}';
}

/// Zeigt ein Bild allein auf einem zweiten Bildschirm (Smart View, Kabel).
abstract class SecondScreen {
  static const channel = MethodChannel('de.luckykvd.feder/secondscreen');

  static Future<List<ScreenInfo>> displays() async {
    try {
      final raw = await channel.invokeListMethod<Map<Object?, Object?>>('displays') ?? const [];
      return [
        for (final m in raw)
          ScreenInfo(
            name: m['name'] as String? ?? '',
            width: m['width'] as int? ?? 0,
            height: m['height'] as int? ?? 0,
            own: m['own'] == true,
            usable: m['usable'] == true,
          ),
      ];
    } on PlatformException {
      return const [];
    } on MissingPluginException {
      return const [];
    }
  }

  /// Liefert `null` bei Erfolg, sonst den Grund.
  static Future<String?> show(Uint8List png, {String transition = '', int ms = 0}) async {
    try {
      final ok = await channel.invokeMethod<bool>('show', {'image': png, 'transition': transition, 'ms': ms});
      return ok == true ? null : 'Kein nutzbarer zweiter Bildschirm gefunden.';
    } on PlatformException catch (e) {
      return e.message ?? 'Der zweite Bildschirm hat die Darstellung abgelehnt.';
    } on MissingPluginException {
      return 'Auf diesem Gerät nicht verfügbar.';
    }
  }

  /// Wie [show], mit unkomprimierten Bildpunkten (RGBA) für die Spiegelung.
  static Future<String?> showRaw(Uint8List rgba, int width, int height) async {
    try {
      final ok = await channel.invokeMethod<bool>('showRaw', {'image': rgba, 'width': width, 'height': height});
      return ok == true ? null : 'Kein nutzbarer zweiter Bildschirm gefunden.';
    } on PlatformException catch (e) {
      return e.message ?? 'Der zweite Bildschirm hat die Darstellung abgelehnt.';
    } on MissingPluginException {
      return 'Auf diesem Gerät nicht verfügbar.';
    }
  }

  /// Öffnet die Bildschirmauswahl des Systems; false, wenn das nicht ging.
  static Future<bool> choose() async {
    try {
      return await channel.invokeMethod<bool>('cast') == true;
    } on PlatformException {
      return false;
    } on MissingPluginException {
      return false;
    }
  }

  static Future<void> close() async {
    try {
      await channel.invokeMethod<void>('close');
    } on PlatformException {
      // nichts zu schließen
    } on MissingPluginException {
      // nichts zu schließen
    }
  }
}
