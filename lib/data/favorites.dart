import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:logging/logging.dart';
import 'package:saber/data/documents.dart';
import 'package:saber/data/file_manager/file_manager.dart';
import 'package:saber/data/pdf_library/pdf_library.dart';
import 'package:saber/data/pdf_library/pdf_state_sync.dart';
import 'package:saber/data/prefs.dart';
import 'package:saber/data/routes.dart';
import 'package:saber/data/sheets.dart';

/// Art eines Favoriten.
enum FavKind { note, pdf }

/// Ein Eintrag der Favoritenliste (für Anzeige und Öffnen).
class FavItem {
  const FavItem(this.kind, this.key);

  final FavKind kind;

  /// Notiz: Pfad ohne Endung; PDF: Schlüssel der Lesestube.
  final String key;

  String get title {
    if (kind == FavKind.pdf) {
      final name = key.contains('/') ? key.substring(key.lastIndexOf('/') + 1) : key;
      return name.replaceAll(RegExp(r'\.pdf$', caseSensitive: false), '');
    }
    return key.substring(key.lastIndexOf('/') + 1);
  }

  String get route => switch (kind) {
    FavKind.note => RoutePaths.editFilePath(key),
    FavKind.pdf => '${RoutePaths.pdfRead}?key=${Uri.encodeQueryComponent(key)}',
  };
}

/// Feder: Favoriten über alle Bereiche. Notizen, Tabellen und Dokumente stehen
/// in [stows.favItems] (mit Zeitstempel je Eintrag, damit der Abgleich zwischen
/// Geräten je Eintrag die neuere Änderung nimmt). PDFs kommen aus den Favoriten
/// der Lesestube und werden nur dazugemischt.
class Favorites extends ChangeNotifier {
  Favorites._();
  static final instance = Favorites._();

  static final _log = Logger('Favorites');

  Map<String, List<int>>? _cache;

  Map<String, List<int>> get _map {
    var m = _cache;
    if (m != null) return m;
    m = <String, List<int>>{};
    try {
      final raw = stows.favItems.value;
      if (raw.isNotEmpty) {
        (jsonDecode(raw) as Map).forEach((k, v) {
          final l = (v as List).cast<int>();
          m![k as String] = [l[0], l[1]];
        });
      }
    } catch (e) {
      _log.warning('Favoriten nicht lesbar: $e');
    }
    return _cache = m;
  }

  void _save() {
    stows.favItems.value = jsonEncode(_map);
    notifyListeners();
    onChanged?.call();
  }

  /// Wird nach jeder lokalen Änderung aufgerufen (setzt der Abgleich).
  void Function()? onChanged;

  bool isFav(String path) => _map[path]?[0] == 1;

  /// Dateien der Ablage stehen mit ihrer festen Kennung darin: Umbenennen, Verschieben und
  /// Bearbeiten ändern daran nichts. Sie erscheinen nur in der Ablage, nicht in [own].
  static const ablagePrefix = 'ablage:';

  bool isAblageFav(String id) => isFav('$ablagePrefix$id');

  Future<void> toggleAblage(String id) => toggle('$ablagePrefix$id');

  /// Ordner der Ablage haben keine feste Kennung; hier zählt der Pfad.
  static const ablageFolderPrefix = 'ablage-dir:';

  bool isAblageFolderFav(String path) => isFav('$ablageFolderPrefix$path');

  Future<void> toggleAblageFolder(String path) => toggle('$ablageFolderPrefix$path');

  List<String> get ablageFolders => [
    for (final e in _map.entries)
      if (e.value[0] == 1 && e.key.startsWith(ablageFolderPrefix)) e.key.substring(ablageFolderPrefix.length),
  ];

  /// Ordner wurde umbenannt oder verschoben: Sterne darauf und darunter mitnehmen.
  void ablageFolderMoved(String from, String to) {
    final hit = [for (final p in ablageFolders) if (p == from || p.startsWith('$from/')) p];
    if (hit.isEmpty) return;
    final now = DateTime.now().millisecondsSinceEpoch;
    for (final p in hit) {
      _map['$ablageFolderPrefix$p'] = [0, now];
      _map['$ablageFolderPrefix$to${p.substring(from.length)}'] = [1, now];
    }
    _save();
  }

  Future<void> toggle(String path) async {
    _map[path] = [isFav(path) ? 0 : 1, DateTime.now().millisecondsSinceEpoch];
    _save();
  }

  /// Notiz-Favoriten, die es noch gibt; die zuletzt
  /// markierten zuerst.
  List<FavItem> get own {
    final entries = _map.entries.where((e) => e.value[0] == 1).toList()
      ..sort((a, b) => b.value[1].compareTo(a.value[1]));
    return [
      for (final e in entries)
        // Frühere Favoriten auf Dokumente und Tabellen haben keine .sbn2-Datei und fallen weg.
        if (!e.key.startsWith(ablagePrefix) && !e.key.startsWith(ablageFolderPrefix) && !e.key.startsWith('${Documents.root}/') && !e.key.startsWith('${Sheets.root}/') && FileManager.doesFileExist('${e.key}.sbn2'))
          FavItem(FavKind.note, e.key),
    ];
  }

  /// Nur Notizen (für das Favoriten-Regal).
  List<String> get ownNotes => [
    for (final f in own)
      if (f.kind == FavKind.note) f.key,
  ];

  /// Alle Favoriten für die Startseite: erst die eigenen, dann die der Lesestube.
  List<FavItem> get all {
    final pdf = [
      for (final k in (PdfLibrary.instance.favorites.toList()..sort()))
        FavItem(FavKind.pdf, k),
    ];
    return [...own, ...pdf];
  }

  /// Notiz wurde umbenannt/verschoben: Favorit mitnehmen.
  void moved(String from, String to) {
    final v = _map[from];
    if (v == null || v[0] != 1) return;
    final now = DateTime.now().millisecondsSinceEpoch;
    _map[from] = [0, now];
    _map[to] = [1, now];
    _save();
  }

  Map<String, Object?> toJson() => {
    'fav': {
      for (final k in (_map.keys.toList()..sort())) k: _map[k],
    },
  };

  /// Mischt den Stand eines anderen Geräts ein: je Eintrag gewinnt die neuere Zeit.
  bool merge(Map<String, dynamic> other) {
    var changed = false;
    final fav = other['fav'];
    if (fav is! Map) return false;
    fav.forEach((k, v) {
      if (k is! String || v is! List || v.length < 2) return;
      final on = v[0] as int;
      final ms = v[1] as int;
      final mine = _map[k];
      if (mine == null || ms > mine[1]) {
        _map[k] = [on, ms];
        changed = true;
      }
    });
    if (changed) {
      stows.favItems.value = jsonEncode(_map);
      notifyListeners();
    }
    return changed;
  }

  @visibleForTesting
  void reset() {
    _cache = null;
    stows.favItems.value = '';
  }
}

/// Feder: Favoriten über Nextcloud abgleichen, wie [PdfStateSync]: jedes Gerät
/// schreibt nur seine eigene Datei `/_PDF/start.<Gerät>.json` und liest die der
/// anderen. So gibt es keine Schreibkonflikte.
abstract class FavoritesSync {
  static final _log = Logger('FavoritesSync');
  static final _name = RegExp(r'^start\.([A-Za-z0-9]+)\.json$');

  static Timer? _timer;
  static StreamSubscription<FileOperation>? _sub;
  static var _running = false;
  static var _again = false;
  static var _started = false;

  static void start() {
    if (_started) return;
    _started = true;
    Favorites.instance.onChanged = schedule;
    _sub ??= FileManager.fileWriteStream.stream.listen((op) {
      if (op.filePath.startsWith('/${PdfStateSync.dirName}/start.')) schedule();
    });
    schedule(delay: const Duration(seconds: 1));
  }

  static void schedule({Duration delay = const Duration(seconds: 3)}) {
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
      final fav = Favorites.instance;
      final me = PdfStateSync.deviceId;
      final dir = Directory('${FileManager.documentsDirectory}/${PdfStateSync.dirName}');
      if (dir.existsSync()) {
        for (final e in dir.listSync().whereType<File>()) {
          final base = e.path.split(Platform.pathSeparator).last;
          final m = _name.firstMatch(base);
          if (m == null || m.group(1) == me) continue;
          try {
            final bytes = await FileManager.readFile('/${PdfStateSync.dirName}/$base');
            if (bytes == null || bytes.isEmpty) continue;
            final j = jsonDecode(utf8.decode(bytes));
            if (j is Map<String, dynamic>) fav.merge(j);
          } on Object catch (err) {
            _log.warning('Favoriten von $base nicht lesbar: $err');
          }
        }
      }
      final own = '/${PdfStateSync.dirName}/start.$me.json';
      final json = jsonEncode(fav.toJson());
      final old = await FileManager.readFile(own);
      if (old == null || utf8.decode(old, allowMalformed: true) != json) {
        await FileManager.writeFile(own, utf8.encode(json), awaitWrite: true);
      }
    } on Object catch (e, st) {
      _log.warning('Favoriten-Abgleich fehlgeschlagen: $e', e, st);
    } finally {
      _running = false;
      if (_again) {
        _again = false;
        schedule(delay: const Duration(seconds: 1));
      }
    }
  }
}
