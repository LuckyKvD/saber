import 'dart:convert';

import 'package:saber/data/dash/dash_defaults.dart';
import 'package:saber/data/dash/dash_layout.dart';
import 'package:saber/data/prefs.dart';

/// Ablage der Layouts: lokal auf dem Gerät, ein Eintrag je Ausrichtung und Spaltenzahl.
/// Es gibt keinen Abgleich über Nextcloud.
abstract class DashStore {
  String read();
  void write(String json);

  /// Schlüssel eines Layouts: Ausrichtung (q = quer, h = hoch) und Spaltenzahl.
  static String keyFor({required bool landscape, required int cols}) => '${landscape ? 'q' : 'h'}$cols';

  Map<String, String> _all() {
    try {
      final j = jsonDecode(read());
      if (j is Map) return {for (final e in j.entries) if (e.value is String) e.key as String: e.value as String};
    } on Object {
      // unlesbar: wie leer behandeln
    }
    return {};
  }

  /// Gespeichertes Layout oder null (nichts gespeichert, defekt oder unbekannte Version).
  DashLayout? load(String key, {bool Function(String type)? known}) {
    final l = DashLayout.tryDecode(_all()[key], known: known);
    if (l == null) return null;
    return DashGrid.normalize(l, l.cols);
  }

  void save(String key, DashLayout layout) {
    final m = _all();
    m[key] = layout.encode();
    write(jsonEncode(m));
  }

  void remove(String key) {
    final m = _all()..remove(key);
    write(jsonEncode(m));
  }

  /// Gespeichertes oder Standard-Layout für [cols] Spalten.
  DashLayout loadOrDefault(String key, int cols, {bool Function(String type)? known}) {
    final l = load(key, known: known);
    if (l != null && l.cols == cols) return l;
    return DashDefaults.forCols(cols);
  }
}

class PrefsDashStore extends DashStore {
  @override
  String read() {
    try {
      return stows.dashLayouts.value;
    } on Object {
      return '';
    }
  }

  @override
  void write(String json) {
    try {
      stows.dashLayouts.value = json;
    } on Object {
      // Ablage nicht verfügbar (Test): Layout bleibt nur im Speicher.
    }
  }
}

class MemoryDashStore extends DashStore {
  MemoryDashStore([this.raw = '']);
  String raw;

  @override
  String read() => raw;

  @override
  void write(String json) => raw = json;
}
