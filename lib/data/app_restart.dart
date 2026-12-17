import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:logging/logging.dart';

/// Geordneter Neustart von Feder: erst alles speichern, was offen ist, dann den Prozess beenden
/// (als Startbildschirm startet Android Feder sofort neu).
abstract class AppRestart {
  const AppRestart._();

  static const _channel = MethodChannel('de.luckykvd.feder/watchdog');
  static final _log = Logger('AppRestart');

  /// Speicher-Aufgaben, die vor dem Neustart laufen müssen (zum Beispiel offene Notizen).
  /// Jede liefert `null` bei Erfolg oder einen kurzen Namen dessen, was nicht gespeichert werden konnte.
  static final _savers = <Future<String?> Function()>[];

  static void addSaver(Future<String?> Function() saver) => _savers.add(saver);

  static void removeSaver(Future<String?> Function() saver) => _savers.remove(saver);

  static bool get supported => !kIsWeb && Platform.isAndroid && !Platform.environment.containsKey('FLUTTER_TEST');

  /// Führt alle Speicher-Aufgaben aus (je höchstens [timeout]) und gibt die Namen der gescheiterten zurück.
  static Future<List<String>> saveAll({Duration timeout = const Duration(seconds: 15)}) async {
    final failed = <String>[];
    for (final saver in List.of(_savers)) {
      try {
        final r = await saver().timeout(timeout);
        if (r != null) failed.add(r);
      } catch (e) {
        _log.warning('Speichern vor Neustart fehlgeschlagen: $e');
        failed.add('unbekannt');
      }
    }
    return failed;
  }

  /// Beendet den Prozess über die Kotlin-Seite. Kehrt nur zurück, wenn das scheitert.
  static Future<bool> restartNow() async {
    if (!supported) return false;
    try {
      await _channel.invokeMethod<void>('restart');
      return true;
    } catch (e) {
      _log.warning('Neustart nicht möglich: $e');
      return false;
    }
  }
}
