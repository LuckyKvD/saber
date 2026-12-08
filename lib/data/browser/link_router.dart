import 'dart:convert';

/// Reine Logik des Feder-Browsers (ohne Flutter, gut testbar).
class BrowserInput {
  BrowserInput._();

  static const searchUrl = 'https://duckduckgo.com/?q=';

  /// Suchmaschinen: Kennung → (Name, Adresse mit Suchbegriff am Ende).
  static const engines = <String, (String, String)>{
    'duckduckgo': ('DuckDuckGo', 'https://duckduckgo.com/?q='),
    'google': ('Google', 'https://www.google.com/search?q='),
    'bing': ('Bing', 'https://www.bing.com/search?q='),
    'startpage': ('Startpage', 'https://www.startpage.com/do/search?q='),
    'ecosia': ('Ecosia', 'https://www.ecosia.org/search?q='),
    'brave': ('Brave Search', 'https://search.brave.com/search?q='),
    'qwant': ('Qwant', 'https://www.qwant.com/?q='),
  };

  /// Macht aus Adressleisten-Eingabe eine URL: Adresse oder Suchbegriff.
  static Uri resolve(String input, {String engine = 'duckduckgo'}) {
    final t = input.trim();
    if (t.isEmpty) return Uri.parse('about:blank');
    if (RegExp(r'^[a-zA-Z][a-zA-Z0-9+.-]*://').hasMatch(t)) return Uri.parse(t);
    final looksHost = !t.contains(' ') &&
        (RegExp(r'^[\w-]+(\.[\w-]+)+(:\d+)?([/?#].*)?$').hasMatch(t) ||
            RegExp(r'^localhost(:\d+)?([/?#].*)?$').hasMatch(t));
    if (looksHost) return Uri.parse('https://$t');
    final base = (engines[engine] ?? engines['duckduckgo']!).$2;
    return Uri.parse('$base${Uri.encodeQueryComponent(t)}');
  }

  /// Nur http(s) darf im Feder-Browser geöffnet werden.
  static bool isWeb(Uri u) => u.scheme == 'http' || u.scheme == 'https';

  /// Entscheidet, ob ein Link im Feder-Browser landet.
  static bool openInFeder(Uri u, {required bool pref}) => pref && isWeb(u);

  /// Wertet die Rückgabe von `runJavaScriptReturningResult` aus (Android
  /// liefert Strings JSON-kodiert, ggf. doppelt).
  static Object? unwrapJs(Object? r) {
    var v = r;
    for (var i = 0; i < 3 && v is String; i++) {
      final s = v.trim();
      if (!(s.startsWith('"') || s.startsWith('[') || s.startsWith('{'))) break;
      try {
        v = jsonDecode(s);
      } on FormatException {
        break;
      }
    }
    return v;
  }

  /// Tabs für die Merkliste: nur Web-Adressen, höchstens [max].
  static String encodeTabs(List<String> urls, int current, {int max = 10}) {
    final keep = <String>[];
    var cur = 0;
    for (var i = 0; i < urls.length && keep.length < max; i++) {
      final u = Uri.tryParse(urls[i]);
      if (u == null || !isWeb(u)) continue;
      if (i == current) cur = keep.length;
      keep.add(urls[i]);
    }
    return jsonEncode({'u': keep, 'c': cur});
  }

  static ({List<String> urls, int current}) decodeTabs(String s) {
    try {
      final j = jsonDecode(s);
      if (j is Map && j['u'] is List) {
        final u = [for (final e in j['u'] as List) e.toString()].where((e) => isWeb(Uri.tryParse(e) ?? Uri())).toList();
        final c = (j['c'] is int) ? j['c'] as int : 0;
        return (urls: u, current: u.isEmpty ? 0 : c.clamp(0, u.length - 1));
      }
    } on FormatException {
      // leer oder kaputt
    }
    return (urls: <String>[], current: 0);
  }
}
