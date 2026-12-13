import 'dart:convert';

import 'package:saber/data/kino/kino_library.dart';
import 'package:saber/data/prefs.dart';

/// Ein Live-Sender mit Stream-Adresse (HLS).
class LiveChannel {
  const LiveChannel(this.name, this.url);

  final String name;
  final String url;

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
  /// Startliste. Stand der Adressen: iptv-org (Dezember 2026), von hier aus nicht abgespielt; Sender ändern sie
  /// gelegentlich. Alles ist in der App änderbar und löschbar. „Geo-blocked“ in der Quelle = nur aus Deutschland.
  static const defaults = [
    LiveChannel('Das Erste', 'https://daserste-live.ard-mcdn.de/daserste/live/hls/de/master.m3u8'),
    LiveChannel('ZDF', 'https://zdf-hls-15.akamaized.net/hls/live/2016498/de/high/master.m3u8'),
    LiveChannel('Arte', 'https://artesimulcast.akamaized.net/hls/live/2030993/artelive_de/index.m3u8'),
    LiveChannel('NDR Niedersachsen', 'https://mcdn.ndr.de/ndr/hls/ndr_fs/ndr_nds/master.m3u8'),
    LiveChannel('NDR Hamburg', 'https://mcdn.ndr.de/ndr/hls/ndr_fs/ndr_hh/master.m3u8'),
    LiveChannel('SWR RP', 'https://swrrpd-hls.akamaized.net/hls/live/2018676/swrrpd/master.m3u8'),
    LiveChannel('hr', 'https://hrhls.akamaized.net/hls/live/2024525/hrhls/index.m3u8'),
    LiveChannel('WDR Köln', 'https://wdr-live.ard-mcdn.de/wdr/live/hls/de/master.m3u8'),
    LiveChannel('MDR Sachsen', 'https://mdrtvsnhls.akamaized.net/hls/live/2016928/mdrtvsn/index.m3u8'),
    LiveChannel('MDR Sachsen-Anhalt', 'https://mdrtvsahls.akamaized.net/hls/live/2016879/mdrtvsa/index.m3u8'),
    LiveChannel('MDR Thüringen', 'https://mdrtvthhls.akamaized.net/hls/live/2016880/mdrtvth/index.m3u8'),
    LiveChannel('ZDFneo', 'https://zdf-hls-16.akamaized.net/hls/live/2016499/de/high/master.m3u8'),
    LiveChannel('ZDFinfo', 'https://zdf-hls-17.akamaized.net/hls/live/2016500/de/high/master.m3u8'),
    LiveChannel('3sat', 'https://zdf-hls-18.akamaized.net/hls/live/2016501/dach/high/master.m3u8'),
    LiveChannel('tagesschau24', 'https://tagesschau.akamaized.net/hls/live/2020115/tagesschau/tagesschau_1/master.m3u8'),
  ];

  /// Speicher; in Tests austauschbar. Leer = noch nie geändert → Startliste.
  static String Function() read = () => stows.kinoLiveCustom.value;
  static void Function(String) write = (v) => stows.kinoLiveCustom.value = v;

  /// Die Senderliste, wie sie der Nutzer sieht (Startliste, solange nichts geändert wurde).
  static List<LiveChannel> all() {
    final raw = read();
    if (raw.isEmpty) return List.of(defaults);
    try {
      return [
        for (final e in jsonDecode(raw) as List)
          if (e is Map && e['n'] is String && e['u'] is String) LiveChannel(e['n'] as String, e['u'] as String),
      ];
    } on Object {
      return List.of(defaults);
    }
  }

  static void _save(List<LiveChannel> l) => write(jsonEncode([for (final x in l) x.toJson()]));

  /// Neuer Sender; gleicher Name (ohne Groß-/Kleinschreibung) ersetzt den vorhandenen an derselben Stelle.
  static void add(LiveChannel c) {
    final l = all();
    final i = l.indexWhere((x) => x.name.toLowerCase() == c.name.toLowerCase());
    if (i >= 0) {
      l[i] = c;
    } else {
      l.add(c);
    }
    _save(l);
  }

  /// Ändert [old] zu [updated] an derselben Stelle.
  static void update(LiveChannel old, LiveChannel updated) {
    final l = all();
    final i = l.indexWhere((x) => x.name == old.name);
    if (i < 0) {
      add(updated);
      return;
    }
    l[i] = updated;
    // Doppelte Namen vermeiden: ein anderer Eintrag gleichen Namens fällt weg.
    final seen = <String>{};
    _save([for (final x in l) if (seen.add(x.name.toLowerCase())) x]);
  }

  /// Nachbar-Sender von [name] in der Senderliste, im Kreis: [step] 1 = nächster, -1 = vorheriger.
  /// Null, wenn [name] nicht (mehr) in der Liste steht oder es nur einen Sender gibt.
  static LiveChannel? neighbor(String name, int step, [List<LiveChannel>? list]) {
    final l = list ?? all();
    final i = l.indexWhere((x) => x.name == name);
    if (i < 0 || l.length < 2) return null;
    return l[(i + step) % l.length];
  }

  static void remove(LiveChannel c) => _save(all()..removeWhere((x) => x.name == c.name));

  /// Startliste wiederherstellen (eigene Sender und Änderungen gehen verloren).
  static void reset() => write('');
}
