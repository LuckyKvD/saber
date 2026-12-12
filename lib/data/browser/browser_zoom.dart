import 'dart:convert';

/// Feder-Browser: Seitenzoom je Webseite (Host), gespeichert als JSON `{"host": Prozent}`.
class BrowserZoom {
  const BrowserZoom._();

  static const min = 50;
  static const max = 250;
  /// Standard für Seiten ohne eigenen Eintrag.
  static const normal = 120;

  static int clamp(num p) => p.round().clamp(min, max);

  /// Schlüssel einer Seite: der Host ohne „www.“; leer für Seiten ohne Host (about:blank).
  static String hostKey(String url) {
    final h = Uri.tryParse(url)?.host.toLowerCase() ?? '';
    return h.startsWith('www.') ? h.substring(4) : h;
  }

  static Map<String, int> decode(String raw) {
    if (raw.isEmpty) return {};
    try {
      final j = jsonDecode(raw);
      if (j is! Map) return {};
      final out = <String, int>{};
      j.forEach((k, v) {
        if (k is String && v is num) out[k] = clamp(v);
      });
      return out;
    } on Object {
      return {};
    }
  }

  static String encode(Map<String, int> m) => jsonEncode(m);

  /// Neuer Stand: der Standardwert löscht den Eintrag, sonst wird er gesetzt. Der Host ist leer? Dann bleibt alles gleich.
  static Map<String, int> set(Map<String, int> m, String host, int percent) {
    if (host.isEmpty) return m;
    final n = Map<String, int>.of(m);
    final p = clamp(percent);
    if (p == normal) {
      n.remove(host);
    } else {
      n[host] = p;
    }
    return n;
  }

  static int of(Map<String, int> m, String url) => m[hostKey(url)] ?? normal;

  /// JavaScript, das den Zoom auf die Seite legt (Chromium-CSS-„zoom“: Text, Bilder und Layout).
  static String js(int percent) =>
      'document.documentElement.style.zoom=${(clamp(percent) / 100).toStringAsFixed(2)};';
}
