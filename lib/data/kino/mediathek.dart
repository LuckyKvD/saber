import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:saber/data/kino/kino_library.dart';
import 'package:saber/data/prefs.dart';

/// Ein Beitrag aus den Mediatheken der öffentlich-rechtlichen Sender (über die Suche von MediathekViewWeb).
class MediathekItem {
  const MediathekItem({
    required this.id,
    required this.channel,
    required this.topic,
    required this.title,
    this.description = '',
    this.timestamp = 0,
    this.duration = 0,
    this.url = '',
    this.urlHd = '',
    this.urlLow = '',
    this.website = '',
  });

  final String id, channel, topic, title, description;

  /// Sendezeit (Sekunden seit 1970) und Länge (Sekunden).
  final int timestamp, duration;
  final String url, urlHd, urlLow, website;

  /// Android blockiert unverschlüsselte Adressen; die meisten Sender liefern dieselbe Datei auch per https.
  static String secure(String u) => u.startsWith('http://') ? 'https://${u.substring(7)}' : u;

  /// Beste Qualität zuerst: HD, normal, niedrig.
  String get bestUrl => secure([urlHd, url, urlLow].firstWhere((u) => u.isNotEmpty, orElse: () => ''));

  bool get playable => bestUrl.isNotEmpty;

  /// Als Kino-Datei, damit Player, Fortschritt und Weiterschauen wie bei eigenen Filmen funktionieren.
  KinoFile toFile() => KinoFile(rel: 'mediathek:$id', uri: bestUrl, size: 0, modified: timestamp * 1000);

  /// Anzeige: „Tatort · 90 Min · ARD“.
  String get subtitle => [
    if (topic.isNotEmpty && topic != title) topic,
    if (duration > 0) '${(duration / 60).round()} Min',
    channel,
  ].join(' · ');

  Map<String, dynamic> toJson() => {
    'i': id, 'c': channel, 'p': topic, 't': title, 'd': description, 's': timestamp, 'l': duration,
    'u': url, 'h': urlHd, 'o': urlLow, 'w': website,
  };

  static MediathekItem? fromJson(Object? o) {
    if (o is! Map) return null;
    String s(String k) => (o[k] as String?) ?? '';
    int n(String k) => (o[k] as num?)?.toInt() ?? 0;
    final id = s('i');
    if (id.isEmpty) return null;
    return MediathekItem(
      id: id, channel: s('c'), topic: s('p'), title: s('t'), description: s('d'), timestamp: n('s'), duration: n('l'),
      url: s('u'), urlHd: s('h'), urlLow: s('o'), website: s('w'),
    );
  }

  /// Ein Eintrag der Antwort von `/api/query`.
  static MediathekItem? fromApi(Object? o) {
    if (o is! Map) return null;
    String s(String k) => (o[k] as String?) ?? '';
    int n(String k) => (o[k] as num?)?.toInt() ?? 0;
    final id = s('id').isNotEmpty ? s('id') : '${s('channel')}|${s('title')}|${n('timestamp')}';
    return MediathekItem(
      id: id, channel: s('channel'), topic: s('topic'), title: s('title'), description: s('description'),
      timestamp: n('timestamp'), duration: n('duration'), url: s('url_video'), urlHd: s('url_video_hd'),
      urlLow: s('url_video_low'), website: s('url_website'),
    );
  }
}

class MediathekResult {
  const MediathekResult(this.items, this.total);
  final List<MediathekItem> items;

  /// Treffer insgesamt (nicht nur auf dieser Seite).
  final int total;
}

abstract class MediathekApi {
  static const endpoint = 'https://mediathekviewweb.de/api/query';
  static const pageSize = 30;

  /// Sender, die in der Suche zur Auswahl stehen (Schreibweise wie in der Liste).
  static const channels = ['ARD', 'ZDF', 'ARTE.DE', '3Sat', 'KiKA', 'BR', 'HR', 'MDR', 'NDR', 'RBB', 'SR', 'SWR', 'WDR', 'phoenix', 'ZDFneo', 'DW'];

  /// Anzeigename: die Suche führt den Sender noch unter dem alten Namen.
  static String channelLabel(String c) => c == 'ZDFneo' ? 'neo' : c;

  /// Der JSON-Rumpf der Anfrage. Mehrere Bedingungen gelten zusammen (UND), mehrere Felder einer Bedingung alternativ (ODER).
  static String body({String text = '', String? channel, int minMinutes = 0, int offset = 0, int size = pageSize}) => jsonEncode({
    'queries': [
      if (text.trim().isNotEmpty) {'fields': ['title', 'topic'], 'query': text.trim()},
      if (channel != null && channel.isNotEmpty) {'fields': ['channel'], 'query': channel},
    ],
    'sortBy': 'timestamp',
    'sortOrder': 'desc',
    // Vorab veröffentlichte Folgen tragen den späteren TV-Termin: bei einer
    // Suche nach Titel gehören sie dazu, beim Stöbern ohne Begriff nicht.
    'future': text.trim().isNotEmpty,
    'offset': offset,
    'size': size,
    if (minMinutes > 0) 'duration_min': minMinutes * 60,
  });

  /// Antwort lesen. Der Dienst hat schon einmal Latin-1 statt UTF-8 geliefert; darum erst UTF-8, sonst Latin-1.
  static MediathekResult parse(List<int> bytes) {
    String text;
    try {
      text = utf8.decode(bytes);
    } on FormatException {
      text = latin1.decode(bytes);
    }
    final j = jsonDecode(text);
    if (j is! Map) throw const FormatException('Unerwartete Antwort der Mediathek-Suche.');
    final err = j['err'];
    if (err != null) throw FormatException('Mediathek-Suche meldet einen Fehler: $err');
    final r = j['result'];
    if (r is! Map) throw const FormatException('Antwort der Mediathek-Suche ohne Ergebnis.');
    final items = [for (final e in (r['results'] as List?) ?? const []) ?MediathekItem.fromApi(e)].where((i) => i.playable).toList();
    final info = r['queryInfo'];
    final total = info is Map ? ((info['totalResults'] as num?)?.toInt() ?? items.length) : items.length;
    return MediathekResult(items, total);
  }

  static Future<MediathekResult> search({String text = '', String? channel, int minMinutes = 0, int offset = 0, http.Client? client}) async {
    final c = client ?? http.Client();
    try {
      final res = await c
          .post(
            Uri.parse(endpoint),
            // „text/plain“ vermeidet die Vorabfrage (CORS) und wird von der Schnittstelle so erwartet.
            headers: const {'Content-Type': 'text/plain'},
            body: body(text: text, channel: channel, minMinutes: minMinutes, offset: offset),
          )
          .timeout(const Duration(seconds: 20));
      if (res.statusCode != 200) throw StateError('Mediathek-Suche antwortet mit Fehler ${res.statusCode}.');
      return parse(res.bodyBytes);
    } finally {
      if (client == null) c.close();
    }
  }
}

/// Gemerkte Mediathek-Beiträge (lokal, als JSON).
abstract class MediathekFavs {
  /// Speicher; in Tests austauschbar.
  static String Function() read = () => stows.kinoMediathekFavs.value;
  static void Function(String) write = (v) => stows.kinoMediathekFavs.value = v;

  static List<MediathekItem> load() {
    final raw = read();
    if (raw.isEmpty) return [];
    try {
      return [for (final e in jsonDecode(raw) as List) ?MediathekItem.fromJson(e)];
    } on Object {
      return [];
    }
  }

  static bool contains(MediathekItem i) => load().any((x) => x.id == i.id);

  /// Merkt den Beitrag oder entfernt ihn wieder. Gibt zurück, ob er danach gemerkt ist.
  static bool toggle(MediathekItem i) {
    final l = load();
    final had = l.any((x) => x.id == i.id);
    if (had) {
      l.removeWhere((x) => x.id == i.id);
    } else {
      l.insert(0, i);
    }
    write(jsonEncode([for (final x in l) x.toJson()]));
    return !had;
  }
}
