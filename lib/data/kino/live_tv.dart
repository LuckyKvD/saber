import 'dart:convert';

import 'package:saber/data/kino/kino_library.dart';
import 'package:saber/data/prefs.dart';

/// Ein Live-Sender mit Stream-Adresse (HLS).
class LiveChannel {
  const LiveChannel(this.name, this.url, {this.custom = false});

  final String name;
  final String url;
  final bool custom;

  /// Eingabe säubern: Leerzeichen weg, `http://` → `https://` (Android sperrt Klartext).
  static String cleanUrl(String u) => MediathekSecure.secure(u.trim());

  bool get valid => url.startsWith('https://') && url.length > 12 && !url.contains(' ');

  /// Als Kino-Datei („live:“ → kein Speichern des Fortschritts, kein Weiterschauen).
  KinoFile toFile() => KinoFile(rel: 'live:$name', uri: url, size: 0, modified: 0);

  Map<String, dynamic> toJson() => {'n': name, 'u': url};
}

/// Hilfsfunktion ohne Abhängigkeit zur Mediathek-Datei.
abstract class MediathekSecure {
  static String secure(String u) => u.startsWith('http://') ? 'https://${u.substring(7)}' : u;
}

abstract class LiveTv {
  /// Eingebaute Sender. UNSICHER: Adressen aus Foren/Playlists, nicht von hier aus geprüft; Sender ändern sie gelegentlich.
  static const defaults = [
    LiveChannel('Das Erste', 'https://mcdn.daserste.de/daserste/de/master.m3u8'),
    LiveChannel('ZDF', 'https://zdf-hls-15.akamaized.net/hls/live/2016498/de/high/master.m3u8'),
    LiveChannel('ZDFneo', 'https://zdf-hls-16.akamaized.net/hls/live/2016499/de/high/master.m3u8'),
    LiveChannel('ZDFinfo', 'https://zdf-hls-17.akamaized.net/hls/live/2016500/de/high/master.m3u8'),
    LiveChannel('3sat', 'https://zdf-hls-18.akamaized.net/hls/live/2016501/dach/veryhigh/master.m3u8'),
  ];

  /// Speicher; in Tests austauschbar.
  static String Function() read = () => stows.kinoLiveCustom.value;
  static void Function(String) write = (v) => stows.kinoLiveCustom.value = v;

  static List<LiveChannel> custom() {
    final raw = read();
    if (raw.isEmpty) return [];
    try {
      return [
        for (final e in jsonDecode(raw) as List)
          if (e is Map && e['n'] is String && e['u'] is String) LiveChannel(e['n'] as String, e['u'] as String, custom: true),
      ];
    } on Object {
      return [];
    }
  }

  /// Eingebaute Sender, bei gleichem Namen ersetzt durch die eigene Adresse, danach weitere eigene.
  static List<LiveChannel> all() {
    final c = custom();
    final names = {for (final x in c) x.name.toLowerCase()};
    return [
      for (final d in defaults)
        if (!names.contains(d.name.toLowerCase())) d,
      ...c,
    ];
  }

  static void addCustom(LiveChannel c) {
    final l = custom()..removeWhere((x) => x.name.toLowerCase() == c.name.toLowerCase());
    l.add(LiveChannel(c.name, c.url, custom: true));
    write(jsonEncode([for (final x in l) x.toJson()]));
  }

  static void removeCustom(LiveChannel c) {
    final l = custom()..removeWhere((x) => x.name == c.name);
    write(jsonEncode([for (final x in l) x.toJson()]));
  }
}
