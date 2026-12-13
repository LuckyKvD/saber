import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:logging/logging.dart';
import 'package:path_provider/path_provider.dart';
import 'package:saber/data/kino/mediathek.dart';

/// Vorschaubilder für Mediathek-Beiträge: liest das Bild-Tag (`og:image`) aus dem Kopf der Beitragsseite.
/// Die Quelle der Liste liefert selbst keine Bilder. Ob eine Seite das Tag mitliefert, hängt vom Sender ab;
/// ohne Bild bleibt der Platzhalter.
abstract class MediathekThumbs {
  static final _log = Logger('MediathekThumbs');

  /// Für Tests: ersetzt Laden und Speichern.
  static Future<String?> Function(String pageUrl)? fetcher;
  static Future<Map<String, String>> Function() loadStore = _loadFile;
  static Future<void> Function(Map<String, String>) saveStore = _saveFile;

  static final _known = <String, String>{}; // Beitrags-Kennung → Bild-Adresse
  static final _tried = <String>{}; // diese Sitzung schon ohne Erfolg
  static final _running = <String, Future<String?>>{};
  static final _waiting = <Completer<void>>[];
  static var _active = 0;
  static const maxParallel = 3;
  static const maxStored = 2000;
  static var _loaded = false;
  static Timer? _saveTimer;

  /// Meldet, dass sich Bild-Adressen geändert haben (die Zeilen zeichnen sich dann neu).
  static final changed = ValueNotifier<int>(0);

  /// Bekannte Bild-Adresse oder `null`.
  static String? cached(MediathekItem i) => _known[i.id];

  /// Bild-Adresse aus dem Seitenkopf. Sucht `og:image`, dann `twitter:image`; macht relative Adressen
  /// absolut und `http://` zu `https://`. Ohne Treffer `null`.
  static String? parseImage(String html, String pageUrl) {
    String? found;
    final tag = RegExp(r'<meta\s+[^>]*>', caseSensitive: false);
    final attr = RegExp(r'''([a-zA-Z:_-]+)\s*=\s*(?:"([^"]*)"|'([^']*)')''');
    final wanted = {'og:image', 'og:image:url', 'og:image:secure_url', 'twitter:image', 'twitter:image:src'};
    var rank = 99;
    for (final m in tag.allMatches(html)) {
      final a = <String, String>{};
      for (final x in attr.allMatches(m.group(0)!)) {
        a[x.group(1)!.toLowerCase()] = x.group(2) ?? x.group(3) ?? '';
      }
      final key = (a['property'] ?? a['name'] ?? '').toLowerCase();
      final content = (a['content'] ?? '').trim();
      if (!wanted.contains(key) || content.isEmpty) continue;
      final r = key.startsWith('og:') ? 0 : 1;
      if (r < rank) {
        rank = r;
        found = content;
      }
    }
    if (found == null) return null;
    found = found.replaceAll('&amp;', '&');
    try {
      final u = Uri.parse(pageUrl).resolve(found);
      if (u.scheme != 'http' && u.scheme != 'https') return null;
      return u.scheme == 'http' ? u.replace(scheme: 'https').toString() : u.toString();
    } on FormatException {
      return null;
    }
  }

  /// Bild-Adresse für [i] (aus dem Speicher oder von der Seite); `null`, wenn keine zu finden ist.
  static Future<String?> thumbFor(MediathekItem i) async {
    await _ensureLoaded();
    final k = _known[i.id];
    if (k != null) return k;
    if (i.website.isEmpty || _tried.contains(i.id)) return null;
    return _running[i.id] ??= _fetchQueued(i).whenComplete(() {
      _running.remove(i.id); // Block, kein Rückgabewert: sonst wartet whenComplete auf sich selbst
    });
  }

  static Future<String?> _fetchQueued(MediathekItem i) async {
    while (_active >= maxParallel) {
      final c = Completer<void>();
      _waiting.add(c);
      await c.future;
    }
    _active++;
    try {
      final url = await (fetcher ?? _fetchHead)(i.website);
      if (url == null) {
        _tried.add(i.id);
        return null;
      }
      _known[i.id] = url;
      changed.value++;
      _scheduleSave();
      return url;
    } on Object catch (e) {
      _log.fine('Vorschaubild nicht geladen (${i.channel}): $e');
      _tried.add(i.id);
      return null;
    } finally {
      _active--;
      if (_waiting.isNotEmpty) _waiting.removeAt(0).complete();
    }
  }

  /// Lädt nur den Anfang der Seite (bis zu 192 KB oder bis `</head>`).
  static Future<String?> _fetchHead(String pageUrl) async {
    final uri = Uri.parse(pageUrl.startsWith('http://') ? 'https://${pageUrl.substring(7)}' : pageUrl);
    final client = http.Client();
    try {
      final req = http.Request('GET', uri)
        ..headers.addAll(const {
          'User-Agent': 'Mozilla/5.0 (Linux; Android 14) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/124.0 Mobile Safari/537.36',
          'Accept': 'text/html',
          'Accept-Language': 'de-DE,de;q=0.9',
        });
      final res = await client.send(req).timeout(const Duration(seconds: 8));
      if (res.statusCode != 200) return null;
      final buf = BytesBuilder(copy: false);
      await for (final chunk in res.stream.timeout(const Duration(seconds: 8))) {
        buf.add(chunk);
        if (buf.length > 192 * 1024) break;
        final tail = latin1.decode(chunk, allowInvalid: true).toLowerCase();
        if (tail.contains('</head>')) break;
      }
      final html = utf8.decode(buf.takeBytes(), allowMalformed: true);
      return parseImage(html, uri.toString());
    } finally {
      client.close();
    }
  }

  // ------------------------------------------------------------ Speicher

  static Future<void> _ensureLoaded() async {
    if (_loaded) return;
    _loaded = true;
    try {
      _known.addAll(await loadStore());
    } on Object catch (e) {
      _log.fine('Bildliste nicht lesbar: $e');
    }
  }

  static void _scheduleSave() {
    _saveTimer?.cancel();
    _saveTimer = Timer(const Duration(seconds: 3), () async {
      try {
        if (_known.length > maxStored) {
          final keep = _known.entries.toList().sublist(_known.length - maxStored);
          _known
            ..clear()
            ..addEntries(keep);
        }
        await saveStore(Map.of(_known));
      } on Object catch (e) {
        _log.fine('Bildliste nicht gespeichert: $e');
      }
    });
  }

  static Future<File> _file() async => File('${(await getApplicationSupportDirectory()).path}/mediathek_thumbs.json');

  static Future<Map<String, String>> _loadFile() async {
    final f = await _file();
    if (!f.existsSync()) return {};
    final j = jsonDecode(await f.readAsString());
    return j is Map ? {for (final e in j.entries) if (e.value is String) e.key.toString(): e.value as String} : {};
  }

  static Future<void> _saveFile(Map<String, String> m) async => (await _file()).writeAsString(jsonEncode(m));

  /// Nur für Tests: alles zurücksetzen.
  @visibleForTesting
  static void reset() {
    _known.clear();
    _tried.clear();
    _running.clear();
    _loaded = false;
    _saveTimer?.cancel();
    fetcher = null;
    loadStore = _loadFile;
    saveStore = _saveFile;
  }
}
