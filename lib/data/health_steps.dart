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
    this.systolic,
    this.diastolic,
    this.bpAt,
    this.pulse,
    this.spo2,
    this.spo2At,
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

  /// Weitere Werte (nur wenn erlaubt und in Health Connect vorhanden): letzter Blutdruck und Blutsauerstoff
  /// der letzten 7 Tage, durchschnittlicher Puls von heute.
  final int? systolic, diastolic;
  final DateTime? bpAt;
  final int? pulse;
  final double? spo2;
  final DateTime? spo2At;

  bool get hasBloodPressure => systolic != null && diastolic != null;

  bool get available => sdk == sdkAvailable;

  /// Derselbe Stand mit anderer Schrittzahl.
  StepsStatus withTotal(int total) => StepsStatus(
    sdk: sdk,
    granted: granted,
    background: background,
    state: state,
    total: total,
    goal: goal,
    mode: mode,
    selected: selected,
    sources: sources,
    systolic: systolic,
    diastolic: diastolic,
    bpAt: bpAt,
    pulse: pulse,
    spo2: spo2,
    spo2At: spo2At,
  );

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
    final v = m['vitals'] is Map ? m['vitals'] as Map : const {};
    int? oi(Object? x) => x is num ? x.round() : null;
    DateTime? ot(Object? x) => x is num ? DateTime.fromMillisecondsSinceEpoch(x.toInt()) : null;
    return StepsStatus(
      systolic: oi(v['sys']),
      diastolic: oi(v['dia']),
      bpAt: ot(v['bpAt']),
      pulse: oi(v['pulse']),
      spo2: v['spo2'] is num ? (v['spo2'] as num).toDouble() : null,
      spo2At: ot(v['spo2At']),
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

  /// Fragt zusätzlich die Leserechte für „Bewegung“ an.
  static Future<StepsStatus?> moveRequest() => _call('moveRequest');

  /// Tageswerte je App für „Bewegung“.
  static Future<Map<Object?, Object?>?> moveDays(int days, [int back = 0]) async {
    if (!Platform.isAndroid) return null;
    try {
      return await _channel.invokeMethod<Map<Object?, Object?>>('moveDays', {'days': days, 'back': back});
    } on PlatformException {
      return null;
    } on MissingPluginException {
      return null;
    }
  }

  /// Die letzten zehn Blutdruck-Messungen dieses Geräts, alt nach neu.
  static Future<List<(DateTime, double, double)>> recentPressure() async {
    if (!Platform.isAndroid) return const [];
    try {
      final r = await _channel.invokeMethod<Map<Object?, Object?>>('bpRecent');
      return [
        for (final e in (r?['list'] as List? ?? const []))
          if (e is Map && e['at'] is num && e['sys'] is num && e['dia'] is num)
            (DateTime.fromMillisecondsSinceEpoch((e['at'] as num).toInt()), (e['sys'] as num).toDouble(), (e['dia'] as num).toDouble()),
      ];
    } on PlatformException {
      return const [];
    } on MissingPluginException {
      return const [];
    }
  }

  static Future<void> ranking(List<String> apps) => _call('ranking', {'apps': apps});

  /// Zeichnet das Schrittewidget neu (nach einem neuen zusammengeführten Wert).
  static Future<void> renderWidget() async {
    if (!Platform.isAndroid) return;
    try {
      await _channel.invokeMethod<void>('renderWidget');
    } on PlatformException {
      // egal
    } on MissingPluginException {
      // egal (Hintergrundlauf)
    }
  }

  static Future<void> openHealthConnect() async {
    if (!Platform.isAndroid) return;
    try {
      await _channel.invokeMethod<void>('openHealthConnect');
    } on PlatformException {
      // egal
    }
  }
}
