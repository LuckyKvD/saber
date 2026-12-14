import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:logging/logging.dart';
import 'package:saber/data/file_manager/file_manager.dart';
import 'package:saber/data/games/saved_games.dart';
import 'package:saber/data/pdf_library/pdf_state_sync.dart';
import 'package:saber/data/prefs.dart';

/// Ergebnis eines Abgleichs der Spielstände.
class GameMerge {
  const GameMerge(this.games, this.del);

  final List<SavedGame> games;
  final Map<String, int> del;
}

/// Spielstände über Nextcloud zwischen den Geräten abgleichen.
///
/// Jedes Gerät schreibt nur seine eigene Datei `/_Spiele/spiele.<Gerät>.json` und liest die der anderen,
/// also nie Schreibkonflikte. Je Partie gewinnt der neuere Stand; gelöschte Partien werden mit Zeitpunkt
/// vermerkt, damit sie nicht wiederkommen. Die Dateien laufen durch den normalen, verschlüsselten Feder-Sync.
/// Inhalt: nur Spielzüge, Namen der Mitspieler am Tisch und Einstellungen der Partie.
abstract class GameSync {
  static final _log = Logger('GameSync');

  static const dirName = '_Spiele';
  static const version = 1;
  static final _name = RegExp(r'^spiele\.([A-Za-z0-9]+)\.json$');

  static Timer? _timer;
  static StreamSubscription<FileOperation>? _sub;
  static var _running = false;
  static var _again = false;

  /// Dateiinhalt dieses Geräts.
  static String encode(List<SavedGame> games, Map<String, int> del) =>
      jsonEncode({'v': version, 'games': [for (final g in games) g.toJson()], 'del': del});

  /// Liest eine Datei; `null`, wenn sie kaputt oder aus einer neueren, unbekannten Version ist.
  static ({List<SavedGame> games, Map<String, int> del})? tryParse(String text) {
    try {
      final j = jsonDecode(text);
      if (j is! Map || j['v'] is! int || (j['v'] as int) > version) return null;
      final games = <SavedGame>[];
      for (final e in (j['games'] as List? ?? const [])) {
        if (e is Map) {
          final g = SavedGame.fromJson(e);
          if (g != null) games.add(g);
        }
      }
      final del = <String, int>{};
      final d = j['del'];
      if (d is Map) {
        for (final e in d.entries) {
          if (e.key is String && e.value is int) del[e.key as String] = e.value as int;
        }
      }
      return (games: games, del: del);
    } on Object {
      return null;
    }
  }

  /// Führt den eigenen Stand mit den Ständen anderer Geräte zusammen. Je Partie gewinnt der neuere;
  /// eine Löschung gilt, wenn sie jünger ist als der letzte Stand der Partie.
  static GameMerge merge(List<SavedGame> mine, Map<String, int> myDel, List<({List<SavedGame> games, Map<String, int> del})> others) {
    final del = {...myDel};
    for (final o in others) {
      o.del.forEach((id, t) {
        if ((del[id] ?? 0) < t) del[id] = t;
      });
    }
    final byId = <String, SavedGame>{for (final g in mine) g.id: g};
    for (final o in others) {
      for (final g in o.games) {
        final cur = byId[g.id];
        if (cur == null || g.updated.isAfter(cur.updated)) byId[g.id] = g;
      }
    }
    byId.removeWhere((id, g) => (del[id] ?? 0) > g.updated.millisecondsSinceEpoch);
    final list = byId.values.toList()..sort((a, b) => b.updated.compareTo(a.updated));
    if (list.length > SavedGames.maxGames) list.removeRange(SavedGames.maxGames, list.length);
    return GameMerge(list, del);
  }

  static void start() {
    SavedGames.onChanged = schedule;
    _sub ??= FileManager.fileWriteStream.stream.listen((op) {
      if (op.filePath.startsWith('/$dirName/spiele.')) schedule();
    });
    schedule(delay: const Duration(seconds: 6));
  }

  static void schedule({Duration delay = const Duration(seconds: 4)}) {
    _timer?.cancel();
    _timer = Timer(delay, () => unawaited(run()));
  }

  static Future<void> run() async {
    if (!stows.loggedIn) return;
    if (_running) {
      _again = true;
      return;
    }
    _running = true;
    try {
      final me = PdfStateSync.deviceId;
      final others = <({List<SavedGame> games, Map<String, int> del})>[];
      final dir = Directory('${FileManager.documentsDirectory}/$dirName');
      if (dir.existsSync()) {
        for (final e in dir.listSync().whereType<File>()) {
          final base = e.path.split(Platform.pathSeparator).last;
          final m = _name.firstMatch(base);
          if (m == null || m.group(1) == me) continue;
          try {
            final bytes = await FileManager.readFile('/$dirName/$base');
            if (bytes == null || bytes.isEmpty) continue;
            final s = tryParse(utf8.decode(bytes));
            if (s != null) others.add(s);
          } on Object catch (err) {
            _log.warning('Spielstand von $base nicht lesbar: $err');
          }
        }
      }
      final before = encode(SavedGames.all(), SavedGames.tombstones());
      final merged = merge(SavedGames.all(), SavedGames.tombstones(), others);
      final after = encode(merged.games, merged.del);
      if (after != before) SavedGames.replaceAll(merged.games, merged.del);
      final own = '/$dirName/spiele.$me.json';
      final old = await FileManager.readFile(own);
      if (merged.games.isNotEmpty || merged.del.isNotEmpty) {
        if (old == null || utf8.decode(old, allowMalformed: true) != after) {
          await FileManager.writeFile(own, utf8.encode(after), awaitWrite: true);
        }
      }
    } on Object catch (e, st) {
      _log.warning('Spielstand-Abgleich fehlgeschlagen: $e', e, st);
    } finally {
      _running = false;
      if (_again) {
        _again = false;
        schedule(delay: const Duration(seconds: 1));
      }
    }
  }
}
