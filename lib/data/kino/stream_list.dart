import 'dart:convert';

import 'package:saber/data/kino/live_tv.dart';

/// `hls` läuft im Kino-Player, `web` als Seite im Feder-Browser.
enum StationKind { hls, web }

/// Eine fest mitgelieferte Übertragung einer Rubrik unter der Senderliste.
class Station {
  const Station(this.group, this.name, this.kind, this.url, {this.alt});

  final String group, name;
  final StationKind kind;
  final String url;

  /// Ausweichadresse, immer eine Webseite.
  final String? alt;
}

/// Gemeinsames Verhalten von „Parlamente“ und „Sport“: geänderte Adressen und Wischen.
class StationList {
  const StationList({required this.relPrefix, required this.all, required this.read, required this.write});

  /// Schlüssel im Player: eigener Vorsatz, damit Wischen die Rubrik nie verlässt.
  final String relPrefix;
  final List<Station> all;

  /// Nur Änderungen werden gespeichert (Name → Adresse).
  final String Function() read;
  final void Function(String) write;

  Map<String, String> _changes() {
    final raw = read();
    if (raw.isEmpty) return {};
    try {
      return {for (final e in (jsonDecode(raw) as Map).entries) '${e.key}': '${e.value}'};
    } on Object {
      return {};
    }
  }

  String urlOf(Station s) => _changes()[s.name] ?? s.url;
  bool changed(Station s) => _changes().containsKey(s.name);

  /// Leer oder die ursprüngliche Adresse setzt zurück. Falsch, wenn die Adresse nicht taugt.
  bool setUrl(Station s, String url) {
    final u = LiveChannel.cleanUrl(url);
    final m = _changes();
    if (u.isEmpty || u == s.url) {
      m.remove(s.name);
    } else {
      if (!LiveChannel(s.name, u).valid) return false;
      m[s.name] = u;
    }
    write(m.isEmpty ? '' : jsonEncode(m));
    return true;
  }

  LiveChannel channel(Station s) => LiveChannel(s.name, urlOf(s));

  /// Nachbar beim Wischen: nur die Streams dieser Rubrik, im Kreis.
  LiveChannel? neighbor(String name, int step) => LiveTv.neighbor(name, step, [for (final s in all) if (s.kind == StationKind.hls) channel(s)]);

  Station? byRel(String rel) => rel.startsWith(relPrefix) ? all.where((s) => s.name == rel.substring(relPrefix.length)).firstOrNull : null;
}
