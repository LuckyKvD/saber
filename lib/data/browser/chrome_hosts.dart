import 'dart:convert';

import 'package:saber/data/browser/browser_zoom.dart';

/// Feder-Browser: Webseiten (Hosts), die immer in einem Chrome Custom Tab statt im eingebetteten WebView
/// geöffnet werden, z. B. wenn dort eine Menschprüfung scheitert. Gespeichert als JSON-Liste.
abstract class ChromeHosts {
  static List<String> decode(String raw) {
    if (raw.isEmpty) return [];
    try {
      final j = jsonDecode(raw);
      return [if (j is List) for (final e in j) if (e is String && e.isNotEmpty) e];
    } on Object {
      return [];
    }
  }

  static String encode(List<String> l) => jsonEncode(l);

  /// Gehört [url] zu einem Eintrag? Unterseiten und Subdomains zählen mit (`m.beispiel.de` zu `beispiel.de`).
  static bool contains(List<String> hosts, String url) {
    final h = BrowserZoom.hostKey(url);
    if (h.isEmpty) return false;
    return hosts.any((e) => h == e || h.endsWith('.$e'));
  }

  /// Eintrag für die Seite ein- bzw. ausschalten; ohne Host bleibt alles gleich.
  static List<String> toggle(List<String> hosts, String url) {
    final h = BrowserZoom.hostKey(url);
    if (h.isEmpty) return hosts;
    final l = List<String>.of(hosts);
    if (contains(l, url)) {
      l.removeWhere((e) => h == e || h.endsWith('.$e'));
    } else {
      l.add(h);
    }
    return l;
  }
}
