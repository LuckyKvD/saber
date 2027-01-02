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

/// Der Ortsdienst kennt nur reine Ortsnamen: Mit Region, „Gemeinde“ oder Postleitzahl daneben findet er nichts.
abstract class PlaceQuery {
  static const _never = {'bad', 'sankt', 'st.', 'st', 'neu', 'alt', 'groß', 'klein', 'ober', 'unter', 'nieder', 'am', 'an', 'der', 'den', 'dem', 'im', 'in', 'bei', 'ob', 'auf', 'gemeinde', 'ortsgemeinde', 'verbandsgemeinde', 'stadt', 'markt', 'landkreis', 'kreis'};

  static List<String> words(String raw) => raw.split(RegExp(r'[\s,;/()]+')).where((w) => w.isNotEmpty).toList();

  static bool _isCode(String w) => RegExp(r'^(D-)?\d{4,5}$', caseSensitive: false).hasMatch(w);

  /// Suchbegriffe der Reihe nach: erst wie getippt, dann ohne Zusätze. Der erste mit Treffern gilt.
  static List<String> variants(String raw) {
    final full = raw.trim();
    final out = <String>[full];
    void add(List<String> w) {
      if (w.isEmpty || w.length == 1 && (w.single.length < 3 || _never.contains(w.single.toLowerCase()))) return;
      final q = w.join(' ');
      if (!out.contains(q)) out.add(q);
    }

    add(words(full.split(RegExp('[,;/(]')).first).where((w) => !_isCode(w)).toList());
    final w = words(full).where((x) => !_isCode(x)).toList();
    for (var n = w.length; n > 0; n--) {
      add(w.sublist(0, n));
    }
    for (var i = 1; i < w.length; i++) {
      add(w.sublist(i));
    }
    return out.take(6).toList();
  }

  /// Treffer, deren Region zu den getippten Zusätzen passt, zuerst; sonst bleibt die Reihenfolge des Dienstes.
  static List<WxPlace> ranked(List<WxPlace> found, String raw) {
    final extra = [for (final w in words(raw.toLowerCase())) if (w.length > 2 && !_isCode(w)) w];
    int score(WxPlace p) => extra.where((w) => p.detail.toLowerCase().contains(w)).length;
    final order = found.indexed.toList()
      ..sort((a, b) {
        final d = score(b.$2) - score(a.$2);
        return d != 0 ? d : a.$1 - b.$1;
      });
    return [for (final (_, p) in order) p];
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
