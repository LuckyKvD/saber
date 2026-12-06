import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Feder Akku-Check: wie Android die App im Hintergrund behandelt (nur Android).
class BatteryStatus {
  const BatteryStatus({required this.ignoring, required this.powerSave, required this.restricted, this.bucket});

  /// Von der Akku-Optimierung ausgenommen (darf im Hintergrund frei laufen).
  final bool ignoring;
  final bool powerSave;

  /// Hintergrund in Android ausdrücklich eingeschränkt.
  final bool restricted;

  /// Standby-Gruppe (Android-Wert: 10 aktiv, 20 Arbeitsgruppe, 30 häufig, 40 selten, 45 eingeschränkt).
  final int? bucket;

  String get bucketName => switch (bucket) {
    null => 'unbekannt',
    <= 10 => 'aktiv',
    <= 20 => 'Arbeitsgruppe',
    <= 30 => 'häufig genutzt',
    <= 40 => 'selten genutzt',
    _ => 'eingeschränkt',
  };

  static BatteryStatus parse(Map<Object?, Object?> m) => BatteryStatus(
    ignoring: m['ignoring'] == true,
    powerSave: m['powerSave'] == true,
    restricted: m['restricted'] == true,
    bucket: (m['bucket'] as num?)?.toInt(),
  );
}

abstract class BatteryCheck {
  static const _ch = MethodChannel('de.luckykvd.feder/battery');
  static bool get supported => !kIsWeb && Platform.isAndroid;

  static Future<BatteryStatus?> status() async {
    if (!supported) return null;
    final m = await _ch.invokeMethod<Map<Object?, Object?>>('status');
    return m == null ? null : BatteryStatus.parse(m);
  }

  static Future<void> openOptimization() => _ch.invokeMethod<void>('openOptimization');
  static Future<void> openUsage() => _ch.invokeMethod<void>('openUsage');
  static Future<void> openAppDetails() => _ch.invokeMethod<void>('openAppDetails');
}
