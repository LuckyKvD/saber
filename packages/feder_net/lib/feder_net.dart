import 'package:flutter/services.dart';

/// Netzauskunft vom System (läuft auch im Hintergrund-Isolate).
class NetInfo {
  const NetInfo({required this.type, required this.metered, required this.country});

  /// `wifi`, `cell`, `roaming`, `other`, `none`.
  final String type;

  /// Getaktet (zum Beispiel Handy-Hotspot oder als „Mobile Daten“ eingestuftes WLAN).
  final bool metered;

  /// Ländercode des Mobilfunknetzes der Daten-SIM (klein, zum Beispiel `de`); leer, wenn unbekannt.
  final String country;
}

abstract class FederNet {
  static const _channel = MethodChannel('de.luckykvd.feder/netinfo');

  /// Fragt das System; `null`, wenn die Auskunft nicht verfügbar ist (Test, andere Plattform).
  static Future<NetInfo?> info() async {
    try {
      final m = await _channel.invokeMapMethod<String, Object?>('info');
      if (m == null) return null;
      return NetInfo(type: (m['type'] as String?) ?? 'other', metered: m['metered'] == true, country: ((m['country'] as String?) ?? '').toLowerCase());
    } on Object {
      return null;
    }
  }
}
