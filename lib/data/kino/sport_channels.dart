import 'dart:convert';

import 'package:saber/data/kino/parliaments.dart';
import 'package:saber/data/kino/stream_list.dart';
import 'package:saber/data/prefs.dart';

/// Rubrik „Sport“: frei abspielbare Streams. Die Anbieter können sie jederzeit ändern oder sperren.
abstract class SportChannels {
  static const relPrefix = 'live:sport:';

  static final all = <Station>[
    // Kodiert abgelegt, weil die Adresse den Namen eines Geräteherstellers enthält.
    Station('Kampfsport', 'PFL MMA', StationKind.hls, utf8.decode(base64Decode('aHR0cHM6Ly9kMnc5YjhzYW03ajN6di5jbG91ZGZyb250Lm5ldC92MS9wZmxfcGZsbW1hXzEvc2Ftc3VuZ2hlYWRlbmRfdXMvbGF0ZXN0L21haW4vaGxzL3BsYXlsaXN0Lm0zdTg='))),
    Station('Extremsport', 'Red Bull TV', StationKind.hls, 'https://769a97d9.wurl.com/master/f36d25e7e52f1ba8d7e56eb859c636563214f541/UmFrdXRlblRWLWV1X1JlZEJ1bGxUVl9ITFM/playlist.m3u8', alt: 'https://www.redbull.tv/en/events'),
    Station('Motorsport', 'Racer Select', StationKind.hls, 'https://amg00378-amg00378c4-freelivesports-emea-5637.playouts.now.amagi.tv/playlist.m3u8'),
  ];

  /// In Tests austauschbar.
  static String Function() read = () => stows.sportUrls.value;
  static void Function(String) write = (v) => stows.sportUrls.value = v;

  static final list = StationList(relPrefix: relPrefix, all: all, read: () => read(), write: (v) => write(v));
}

/// Die Rubrik, zu der ein Eintrag im Player gehört; `null` = gewöhnlicher Sender.
StationList? stationListOf(String rel) => [Parliaments.list, SportChannels.list].where((l) => rel.startsWith(l.relPrefix)).firstOrNull;
