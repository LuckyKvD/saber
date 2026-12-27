import 'dart:convert';
import 'dart:io';

import 'package:logging/logging.dart';
import 'package:saber/data/day_log.dart';
import 'package:saber/data/file_manager/file_manager.dart';
import 'package:saber/data/games/game_stats.dart';
import 'package:saber/data/games/game_trophies.dart';
import 'package:saber/data/pdf_library/pdf_state_sync.dart';
import 'package:saber/data/prefs.dart';

/// Wann und wo ein Spielpokal erreicht wurde. [earlier]: stammt aus Partien von vor den Pokalen.
class GameAward {
  const GameAward(this.at, {this.place, this.earlier = false});
  final int at;
  final String? place;
  final bool earlier;

  List<Object?> toJson() => [at, place, earlier];

  static GameAward? fromJson(Object? j) =>
      j is List && j.length >= 3 && j[0] is num ? GameAward((j[0] as num).toInt(), place: j[1] is String ? j[1] as String : null, earlier: j[2] == true) : null;
}

/// Erreichte Spielpokale, über den normalen verschlüsselten Sync abgeglichen. Jedes Gerät schreibt
/// nur seine eigene Datei `/_Spielpokale/<Gerät>.json`; je Pokal zählt der früheste Zeitpunkt.
abstract class GameAwards {
  static final _log = Logger('Spielpokale');
  static const folder = '/_Spielpokale';
  static final _name = RegExp(r'^[A-Za-z0-9]+\.json$');

  static Map<String, GameAward> parse(String text) {
    try {
      final j = jsonDecode(text) as Map<String, dynamic>;
      return {
        for (final e in j.entries)
          if (GameAward.fromJson(e.value) case final a?) e.key: a,
      };
    } on Object {
      return {};
    }
  }

  static Map<String, GameAward> merge(Iterable<Map<String, GameAward>> files) {
    final out = <String, GameAward>{};
    for (final f in files) {
      for (final e in f.entries) {
        if (out[e.key] == null || e.value.at < out[e.key]!.at) out[e.key] = e.value;
      }
    }
    return out;
  }

  /// Was die Bestenliste hergibt und noch nirgends vermerkt ist.
  static List<GameTrophy> fresh(GameStats stats, Map<String, GameAward> known) => [
    for (final l in gameTrophies.values)
      for (final t in l)
        if (!known.containsKey(t.trophy.id) && t.reached(stats)) t,
  ];

  static Future<Map<String, GameAward>> _read(String name) async {
    final bytes = await FileManager.readFile('$folder/$name');
    return bytes == null ? {} : parse(utf8.decode(bytes));
  }

  static Future<Map<String, GameAward>> all() async {
    final dir = Directory('${FileManager.documentsDirectory}$folder');
    if (!dir.existsSync()) return {};
    return merge([
      for (final f in dir.listSync().whereType<File>())
        if (f.path.split(Platform.pathSeparator).last case final n when _name.hasMatch(n)) await _read(n),
    ]);
  }

  static Future<List<GameTrophy>> _queue = Future.value(const []);

  /// Prüft die Bestenliste und liefert die gerade neu erreichten Pokale (zum Feiern). Beim allerersten
  /// Lauf eines Geräts wird nur festgehalten, was früher schon erreicht war.
  static Future<List<GameTrophy>> check() => _queue = _queue.then((_) => _check());

  static Future<List<GameTrophy>> _check() async {
    try {
      final name = '${PdfStateSync.deviceId}.json';
      final first = !File('${FileManager.documentsDirectory}$folder/$name').existsSync();
      final got = fresh(GameStats.parse(stows.gameStats.value), await all());
      if (got.isEmpty && !first) return const [];
      final now = DateTime.now();
      final place = first ? null : DayLogs.placeFrom(stows.weatherHome.value, now);
      final mine = await _read(name);
      for (final t in got) {
        mine[t.trophy.id] = GameAward(now.millisecondsSinceEpoch, place: place, earlier: first);
      }
      await FileManager.writeFile('$folder/$name', utf8.encode(jsonEncode({for (final e in mine.entries) e.key: e.value.toJson()})), awaitWrite: true);
      return first ? const [] : got;
    } on Object catch (e) {
      _log.warning('Spielpokale fehlgeschlagen: ${e.runtimeType}');
      return const [];
    }
  }
}
