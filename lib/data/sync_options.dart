import 'package:workmanager/workmanager.dart';

/// Auswahl für Prüf- und Sync-Intervalle sowie die Netz-Bedingungen der Hintergrundläufe.
abstract class SyncOptions {
  /// Minuten; 1440 = einmal am Tag.
  static const intervals = [5, 15, 30, 60, 120, 180, 300, 600, 1440];

  /// Android erlaubt wiederkehrende Hintergrundarbeit frühestens alle 15 Minuten (Fakt).
  static const minBackground = 15;

  static int background(int minutes) => minutes < minBackground ? minBackground : minutes;

  static String label(int m) {
    if (m >= 1440) return 'Einmal am Tag';
    if (m >= 60) return '${m ~/ 60} Std.';
    return '$m Min.';
  }

  /// Aus „Mobile Daten erlaubt“ und „Roaming erlaubt“ die Bedingung für Hintergrundläufe.
  static NetworkType network({required bool mobile, required bool roaming}) {
    if (!mobile) return NetworkType.unmetered;
    return roaming ? NetworkType.connected : NetworkType.notRoaming;
  }
}
