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
  /// Startliste. Stand der Adressen: iptv-org und öffentliche Senderlisten (Dezember 2026), von hier aus nicht
  /// abgespielt; Sender ändern sie gelegentlich. Zum Jahreswechsel 2026/27 entfallen tagesschau24, ONE und ARD alpha;
  /// aus ZDFneo und ZDFinfo werden neo und info (gemeinsam von ARD und ZDF). Alles ist in der App änderbar und löschbar. „Geo-blocked“ in der Quelle = nur aus Deutschland.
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
    LiveChannel('neo', _neo),
    LiveChannel('info', _info),
    LiveChannel('phoenix', 'https://zdf-hls-19.akamaized.net/hls/live/2016502/de/high/master.m3u8'),
    LiveChannel('3sat', 'https://zdf-hls-18.akamaized.net/hls/live/2016501/dach/high/master.m3u8'),
    LiveChannel('DW Deutsch', 'https://dwamdstream111.akamaized.net/hls/live/2017972/dwstream111/index.m3u8'),
  ];

  static const _neo = 'https://zdf-hls-16.akamaized.net/hls/live/2016499/de/high/master.m3u8';
  static const _info = 'https://zdf-hls-17.akamaized.net/hls/live/2016500/de/high/master.m3u8';
  static const _closed = 'https://tagesschau.akamaized.net/hls/live/2020115/tagesschau/tagesschau_1/master.m3u8';

  /// Stand der Senderliste; eine selbst geänderte Liste wird einmal nachgezogen.
  static const version = 2;
  static int Function() readVersion = () => stows.kinoLiveVersion.value;
  static void Function(int) writeVersion = (v) => stows.kinoLiveVersion.value = v;

  /// Zieht eine gespeicherte Liste nach: eingestellter Sender raus, neue Namen, neue Sender hinten an.
  /// Eigene Adressen und Namen bleiben, wie sie sind.
  static List<LiveChannel> upgrade(List<LiveChannel> old) {
    final out = [
      for (final c in old)
        if (c.url != _closed && !const {'one', 'ard alpha', 'tagesschau24'}.contains(c.name.trim().toLowerCase()))
          if (c.name == 'ZDFneo' && c.url == _neo)
            const LiveChannel('neo', _neo)
          else if (c.name == 'ZDFinfo' && c.url == _info)
            const LiveChannel('info', _info)
          else
            c,
    ];
    final names = {for (final c in out) c.name.toLowerCase()};
    out.addAll([for (final c in defaults) if ((c.name == 'phoenix' || c.name == 'DW Deutsch') && !names.contains(c.name.toLowerCase())) c]);
    return out;
  }

  /// Speicher; in Tests austauschbar. Leer = noch nie geändert → Startliste.
  static String Function() read = () => stows.kinoLiveCustom.value;
  static void Function(String) write = (v) => stows.kinoLiveCustom.value = v;

  /// Die Senderliste, wie sie der Nutzer sieht (Startliste, solange nichts geändert wurde).
  static List<LiveChannel> all() {
    final raw = read();
    if (raw.isEmpty) return List.of(defaults);
    try {
      final list = [
        for (final e in jsonDecode(raw) as List)
          if (e is Map && e['n'] is String && e['u'] is String) LiveChannel(e['n'] as String, e['u'] as String),
      ];
      // Eine leere Liste ist so gewollt und bleibt leer.
      if (readVersion() >= version || list.isEmpty) return list;
      final upgraded = upgrade(list);
      _save(upgraded);
      return upgraded;
    } on Object {
      return List.of(defaults);
    }
  }

  static void _save(List<LiveChannel> l) {
    writeVersion(version);
    write(jsonEncode([for (final x in l) x.toJson()]));
  }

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
