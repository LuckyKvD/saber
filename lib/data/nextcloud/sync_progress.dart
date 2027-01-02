import 'package:flutter/foundation.dart';

/// Feder: Was der Abgleich gerade tut. Ohne Anzeige sah eine lange Serverprüfung aus wie ein Hänger.
abstract class SyncProgress {
  const SyncProgress._();

  /// `null`: keine Prüfung läuft.
  static final server = ValueNotifier<SyncStep?>(null);
  static final local = ValueNotifier<SyncStep?>(null);

  /// Was gerade am ehesten interessiert: der Server, sonst das Gerät.
  static SyncStep? get current => server.value ?? local.value;

  /// Fehlgeschlagene Übertragungen (nur Pfade, im Speicher); sie werden von selbst wiederholt.
  static final failedUploads = <String>{};
  static final failedDownloads = <String>{};

  /// Warum die letzte Prüfung nicht möglich war, sonst `null`.
  static String? problem;

  static Future<T> track<T>(Set<String> failed, String path, Future<T> Function() run) async {
    try {
      final result = await run();
      failed.remove(path);
      return result;
    } catch (_) {
      failed.add(path);
      rethrow;
    }
  }

  static void reset() {
    server.value = null;
    local.value = null;
    failedUploads.clear();
    failedDownloads.clear();
    problem = null;
  }
}

class SyncStep {
  const SyncStep(this.what, this.done, [this.total]);

  final String what;
  final int done;
  final int? total;

  double? get fraction => total == null || total == 0 ? null : (done / total!).clamp(0, 1).toDouble();

  String get text => total == null ? '$what: $done' : '$what: $done von $total';
}
