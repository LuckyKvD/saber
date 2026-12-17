import 'dart:convert';

import 'package:saber/data/prefs.dart';

/// Ein gemerkter Wetter-Ort. Koordinaten sind auf zwei Stellen (etwa 1 km) gerundet.
class WxPlace {
  const WxPlace({required this.name, required this.lat, required this.lon, this.detail = ''});

  final String name;

  /// Region und Land zur Unterscheidung gleichnamiger Orte (z. B. „Rheinland-Pfalz, Deutschland“).
  final String detail;
  final double lat, lon;

  String get key => '${lat.toStringAsFixed(2)},${lon.toStringAsFixed(2)}';

  Map<String, Object?> toJson() => {'n': name, 'd': detail, 'la': lat, 'lo': lon};

  static WxPlace? fromJson(Object? m) {
    if (m is! Map) return null;
    final n = m['n'], la = m['la'], lo = m['lo'];
    if (n is! String || n.trim().isEmpty || la is! num || lo is! num) return null;
    final d = m['d'];
    return WxPlace(name: n.trim(), detail: d is String ? d : '', lat: la.toDouble(), lon: lo.toDouble());
  }
}

/// Die gemerkten Orte (höchstens [max]) in den Einstellungen.
abstract class WxPlaces {
  static const max = 5;

  static List<WxPlace> parse(String raw) {
    if (raw.isEmpty) return const [];
    try {
      final j = jsonDecode(raw);
      if (j is! List) return const [];
      final out = <WxPlace>[];
      for (final m in j) {
        final p = WxPlace.fromJson(m);
        if (p != null && !out.any((x) => x.key == p.key)) out.add(p);
        if (out.length >= max) break;
      }
      return out;
    } on Object {
      return const [];
    }
  }

  static String encode(List<WxPlace> l) => jsonEncode([for (final p in l) p.toJson()]);

  static List<WxPlace> load() {
    try {
      return parse(stows.weatherPlaces.value);
    } on Object {
      return const [];
    }
  }

  /// Merkt den Ort. `false`, wenn schon [max] Orte da sind oder der Ort (gleiche Koordinaten) schon fehlt.
  static bool add(WxPlace p) {
    final l = [...load()];
    if (l.length >= max || l.any((x) => x.key == p.key)) return false;
    stows.weatherPlaces.value = encode([...l, p]);
    return true;
  }

  static void remove(String key) {
    stows.weatherPlaces.value = encode([
      for (final p in load())
        if (p.key != key) p,
    ]);
  }
}
