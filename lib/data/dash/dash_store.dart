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
  /// [fine] = feinere Einteilung (halbe Zellen, schmale Bildschirme): eigener Schlüssel, damit alte
  /// Layouts mit gleicher Spaltenzahl nicht verwechselt werden.
  static String keyFor({required bool landscape, required int cols, bool fine = false}) => '${landscape ? 'q' : 'h'}${fine ? 'f' : ''}$cols';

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

  /// Alle gespeicherten Layouts. [complete] ist false, wenn ein Eintrag nicht lesbar war
  /// (dann darf nichts aufgeräumt werden, was nur dort stehen könnte).
  ({List<DashLayout> layouts, bool complete}) loadAll() {
    final out = <DashLayout>[];
    var complete = true;
    for (final raw in _all().values) {
      final l = DashLayout.tryDecode(raw);
      if (l == null) {
        complete = false;
      } else {
        out.add(l);
      }
    }
    return (layouts: out, complete: complete);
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
  ///
  /// Mit [scale] > 1 (feinere Einteilung): fehlt das Layout, wird das bisherige unter [legacyKey]
  /// (Spalten = [cols] / [scale]) übernommen und in Lage und Breite mit [scale] multipliziert;
  /// gibt es auch das nicht, gilt das auf [scale] gebrachte Standard-Layout.
  DashLayout loadOrDefault(String key, int cols, {bool Function(String type)? known, String? legacyKey, int scale = 1}) {
    final l = load(key, known: known);
    if (l != null && l.cols == cols) return l;
    if (scale > 1) {
      final old = legacyKey == null ? null : load(legacyKey, known: known);
      if (old != null && old.cols * scale == cols) {
        return DashGrid.normalize(
          DashLayout(cols: cols, items: [for (final i in old.items) i.copyWith(x: i.x * scale, w: i.w * scale)]),
          cols,
        );
      }
      return DashDefaults.scaled(cols ~/ scale, scale);
    }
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
