import 'dart:io';

import 'package:flutter/services.dart';

/// Eine App, die Schritte in Health Connect schreibt (z. B. Uhren-App, Samsung Health).
class StepsSource {
  const StepsSource({required this.pkg, required this.label, required this.steps});

  final String pkg;
  final String label;
  final int steps;
}

/// Stand des Schrittewidgets (kommt von der Android-Seite, siehe HealthChannel.kt).
class StepsStatus {
  const StepsStatus({
    required this.sdk,
    required this.granted,
    required this.background,
    required this.state,
    required this.total,
    required this.goal,
    required this.mode,
    required this.selected,
    required this.sources,
  });

  /// Health Connect ist bereit (SDK_AVAILABLE = 3).
  static const sdkAvailable = 3;

  final int sdk;
  final bool granted;
  final bool background;

  /// ok, perm (Berechtigung fehlt), nohc (Health Connect fehlt), err
  final String state;
  final int total;
  final int goal;

  /// max, avg, sum, min
  final String mode;
  final Set<String> selected;
  final List<StepsSource> sources;

  bool get available => sdk == sdkAvailable;

  factory StepsStatus.fromMap(Map<Object?, Object?> m) {
    int i(Object? v, int d) => v is num ? v.toInt() : d;
    final src = <StepsSource>[];
    final raw = m['sources'];
    if (raw is List) {
      for (final e in raw) {
        if (e is Map) {
          src.add(StepsSource(
            pkg: '${e['pkg'] ?? ''}',
            label: '${e['label'] ?? e['pkg'] ?? ''}',
            steps: i(e['steps'], 0),
          ));
        }
      }
    }
    final sel = m['selected'];
    return StepsStatus(
      sdk: i(m['sdk'], 0),
      granted: m['granted'] == true,
      background: m['background'] == true,
      state: '${m['state'] ?? ''}',
      total: i(m['total'], 0),
      goal: i(m['goal'], 10000),
      mode: '${m['mode'] ?? 'max'}',
      selected: sel is List ? sel.map((e) => '$e').toSet() : <String>{},
      sources: src,
    );
  }
}

/// Brücke zum Schrittewidget (nur Android). Liest nur Schritte, nur lesend, nur auf diesem Gerät.
abstract final class HealthSteps {
  static const _channel = MethodChannel('de.luckykvd.feder/health');

  static const modes = <String, String>{
    'max': 'Höchster Wert',
    'avg': 'Durchschnitt',
    'sum': 'Summe',
    'min': 'Niedrigster Wert',
  };

  static Future<StepsStatus?> _call(String method, [Object? args]) async {
    if (!Platform.isAndroid) return null;
    try {
      final r = await _channel.invokeMethod<Map<Object?, Object?>>(method, args);
      return r == null ? null : StepsStatus.fromMap(r);
    } on PlatformException {
      return null;
    } on MissingPluginException {
      return null;
    }
  }

  static Future<StepsStatus?> status() => _call('status');

  static Future<StepsStatus?> request() => _call('request');

  static Future<StepsStatus?> save({required int goal, required String mode, required Set<String> sources}) =>
      _call('config', {'goal': goal, 'mode': mode, 'sources': sources.toList()});

  static Future<void> openHealthConnect() async {
    if (!Platform.isAndroid) return;
    try {
      await _channel.invokeMethod<void>('openHealthConnect');
    } on PlatformException {
      // egal
    }
  }
}
