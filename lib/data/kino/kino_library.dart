import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:logging/logging.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:saber/data/kino/kino_parse.dart';
import 'package:saber/data/kino/tmdb.dart';
import 'package:saber/data/pdf_lab/pdf_lab_native.dart';

/// Eine Videodatei im gewählten Ordner.
class KinoFile {
  KinoFile({required this.rel, required this.uri, required this.size, required this.modified}) : name = parseKinoPath(rel);

  final String rel;
  final String uri;
  final int size;
  final int modified;
  final KinoName name;
}

/// Film oder Serie (Serie = alle Folgen mit gleichem Titel + Jahr).
class KinoEntry {
  KinoEntry({required this.key, required this.isSeries, required this.title, required this.year, required this.files});

  final String key;
  final bool isSeries;
  final String title;
  final int? year;
  final List<KinoFile> files;

  int get added => files.fold(0, (a, f) => f.modified > a ? f.modified : a);

  /// Staffeln (aufsteigend) → Folgen (aufsteigend).
  Map<int, List<KinoFile>> get seasons {
    final m = <int, List<KinoFile>>{};
    for (final f in files) {
      (m[f.name.season ?? 0] ??= []).add(f);
    }
    for (final l in m.values) {
      l.sort((a, b) => (a.name.episode ?? 0).compareTo(b.name.episode ?? 0));
    }
    return Map.fromEntries(m.entries.toList()..sort((a, b) => a.key.compareTo(b.key)));
  }
}

class KinoProgress {
  const KinoProgress({this.posMs = 0, this.durMs = 0, this.watched = false, this.ts = 0});

  final int posMs;
  final int durMs;
  final bool watched;
  final int ts;

  /// Bis auf die letzten ~3 % oder 3 Minuten gesehen gilt als „gesehen“.
  static bool isDone(int pos, int dur) => dur > 0 && (dur - pos < 180000 || pos > dur * 0.97);

  List<Object> toJson() => [posMs, durMs, watched ? 1 : 0, ts];
  static KinoProgress fromJson(List<dynamic> l) => KinoProgress(posMs: (l[0] as num).toInt(), durMs: (l[1] as num).toInt(), watched: l[2] == 1, ts: (l[3] as num).toInt());
}

enum KinoSort { title, year, added, rating, unseen }

/// Feder-Kino: Bibliothek aus einem lokalen Ordner (Videos bleiben dort, nichts wird kopiert).
/// Metadaten und Plakate liegen nur lokal im App-Ordner und werden nicht synchronisiert.
class KinoLibrary extends ChangeNotifier {
  KinoLibrary._();
  static final instance = KinoLibrary._();
  static final _log = Logger('KinoLibrary');

  String? rootUri;
  String rootName = '';
  String tmdbKey = '';
  List<KinoFile> files = [];
  final meta = <String, KinoMeta>{};
  final notFound = <String>{};
  final progress = <String, KinoProgress>{};
  final favorites = <String>{};

  bool loaded = false;
  bool scanning = false;
  String? status;
  String? error;
  int fetchDone = 0;
  int fetchTotal = 0;
  bool _fetching = false;

  late Directory _dir;

  File get _file => File(p.join(_dir.path, 'library.json'));
  Directory get _posterDir => Directory(p.join(_dir.path, 'posters'));

  Future<void> load() async {
    if (loaded) return;
    _dir = Directory(p.join((await getApplicationSupportDirectory()).path, 'kino'));
    await _dir.create(recursive: true);
    try {
      if (_file.existsSync()) {
        final j = (jsonDecode(await _file.readAsString()) as Map).cast<String, Object?>();
        rootUri = j['rootUri'] as String?;
        rootName = (j['rootName'] as String?) ?? '';
        tmdbKey = (j['tmdbKey'] as String?) ?? '';
        files = [
          for (final f in (j['files'] as List? ?? const []))
            KinoFile(rel: (f as Map)['rel'] as String, uri: f['uri'] as String, size: (f['size'] as num).toInt(), modified: (f['mod'] as num).toInt()),
        ];
        for (final e in ((j['meta'] as Map?) ?? const {}).entries) {
          meta[e.key as String] = KinoMeta.fromJson((e.value as Map).cast<String, Object?>());
        }
        notFound.addAll([for (final k in (j['notFound'] as List? ?? const [])) k as String]);
        for (final e in ((j['progress'] as Map?) ?? const {}).entries) {
          progress[e.key as String] = KinoProgress.fromJson(e.value as List);
        }
        favorites.addAll([for (final k in (j['favs'] as List? ?? const [])) k as String]);
      }
    } on Object catch (e) {
      _log.warning('Kino-Bibliothek nicht lesbar: $e');
    }
    loaded = true;
    notifyListeners();
  }

  Future<void> _save() async {
    final j = {
      'rootUri': rootUri,
      'rootName': rootName,
      'tmdbKey': tmdbKey,
      'files': [for (final f in files) {'rel': f.rel, 'uri': f.uri, 'size': f.size, 'mod': f.modified}],
      'meta': {for (final e in meta.entries) e.key: e.value.toJson()},
      'notFound': notFound.toList(),
      'progress': {for (final e in progress.entries) e.key: e.value.toJson()},
      'favs': favorites.toList(),
    };
    try {
      await _file.writeAsString(jsonEncode(j));
    } on Object catch (e) {
      _log.warning('Kino-Bibliothek nicht gespeichert: $e');
    }
  }

  // ---------------------------------------------------------------- Ordner

  Future<String?> pickRoot() async {
    final r = await PdfLabNative.pickTree();
    if (r == null) return null;
    rootUri = r.uri;
    rootName = r.name;
    files = [];
    await _save();
    notifyListeners();
    await rescan();
    return null;
  }

  Future<void> rescan() async {
    final root = rootUri;
    if (root == null || scanning) return;
    scanning = true;
    error = null;
    status = 'Lese Ordner …';
    notifyListeners();
    try {
      final l = await PdfLabNative.listTree(root, kind: 'video');
      files = [
        for (final m in l)
          KinoFile(
            rel: m['rel']! as String,
            uri: m['uri']! as String,
            size: ((m['size'] as num?) ?? -1).toInt(),
            modified: ((m['modified'] as num?) ?? -1).toInt(),
          ),
      ];
      await _save();
      status = '${files.length} Videos';
    } on Object catch (e) {
      error = 'Ordner nicht lesbar: $e';
    } finally {
      scanning = false;
      notifyListeners();
    }
  }

  // --------------------------------------------------------------- Einträge

  List<KinoEntry> get entries {
    final movies = <String, KinoEntry>{};
    final series = <String, KinoEntry>{};
    for (final f in files) {
      final n = f.name;
      if (n.kind == KinoKind.episode) {
        final k = 's|${n.key}';
        (series[k] ??= KinoEntry(key: k, isSeries: true, title: n.title, year: n.year, files: [])).files.add(f);
      } else {
        final k = 'm|${n.key}';
        // Gleicher Film doppelt: die größere Datei zählt (wie bei der Kodi-Ablage).
        final old = movies[k];
        if (old == null || f.size > old.files.first.size) {
          movies[k] = KinoEntry(key: k, isSeries: false, title: n.title, year: n.year, files: [f]);
        }
      }
    }
    return [...movies.values, ...series.values];
  }

  List<KinoEntry> sorted(List<KinoEntry> l, KinoSort s) {
    final out = [...l];
    String t(KinoEntry e) => (meta[e.key]?.title ?? e.title).toLowerCase().replaceFirst(RegExp(r'^(der|die|das|the|ein|eine|a|an) '), '');
    switch (s) {
      case KinoSort.title:
        out.sort((a, b) => t(a).compareTo(t(b)));
      case KinoSort.year:
        out.sort((a, b) => ((meta[b.key]?.year ?? b.year ?? 0)).compareTo(meta[a.key]?.year ?? a.year ?? 0));
      case KinoSort.added:
        out.sort((a, b) => b.added.compareTo(a.added));
      case KinoSort.rating:
        out.sort((a, b) => (meta[b.key]?.rating ?? 0).compareTo(meta[a.key]?.rating ?? 0));
      case KinoSort.unseen:
        out.sort((a, b) {
          final c = (isSeen(a) ? 1 : 0).compareTo(isSeen(b) ? 1 : 0);
          return c != 0 ? c : t(a).compareTo(t(b));
        });
    }
    return out;
  }

  bool isSeen(KinoEntry e) => e.files.isNotEmpty && e.files.every((f) => progress[f.rel]?.watched ?? false);

  KinoProgress progressOf(KinoFile f) => progress[f.rel] ?? const KinoProgress();

  // --------------------------------------------------------------- Wiedergabe

  Future<void> saveProgress(KinoFile f, int posMs, int durMs) async {
    final done = KinoProgress.isDone(posMs, durMs);
    final old = progress[f.rel];
    progress[f.rel] = KinoProgress(posMs: done ? 0 : posMs, durMs: durMs, watched: done || (old?.watched ?? false), ts: DateTime.now().millisecondsSinceEpoch);
    notifyListeners();
    await _save();
  }

  Future<void> setWatched(Iterable<KinoFile> fs, {required bool watched}) async {
    for (final f in fs) {
      final old = progress[f.rel];
      progress[f.rel] = KinoProgress(posMs: 0, durMs: old?.durMs ?? 0, watched: watched, ts: DateTime.now().millisecondsSinceEpoch);
    }
    notifyListeners();
    await _save();
  }

  Future<void> toggleFavorite(KinoEntry e) async {
    if (!favorites.add(e.key)) favorites.remove(e.key);
    notifyListeners();
    await _save();
  }

  /// Zuletzt angesehene, noch nicht fertige Datei (für „Weiterschauen“).
  KinoFile? get resumeFile {
    KinoFile? best;
    var ts = 0;
    for (final f in files) {
      final pr = progress[f.rel];
      if (pr != null && pr.posMs > 0 && pr.ts > ts) {
        ts = pr.ts;
        best = f;
      }
    }
    return best;
  }

  // ---------------------------------------------------------------- Metadaten

  Future<void> setKey(String key) async {
    tmdbKey = key.trim();
    error = null;
    await _save();
    notifyListeners();
  }

  File? posterFile(KinoMeta m) {
    final path = m.posterPath;
    if (path == null) return null;
    final f = File(p.join(_posterDir.path, '${m.tmdbId}_${m.isTv ? 'tv' : 'film'}.jpg'));
    return f.existsSync() ? f : null;
  }

  Future<void> _storePoster(Tmdb api, KinoMeta m) async {
    final path = m.posterPath;
    if (path == null) return;
    final f = File(p.join(_posterDir.path, '${m.tmdbId}_${m.isTv ? 'tv' : 'film'}.jpg'));
    if (f.existsSync()) return;
    final b = await api.poster(path);
    if (b == null) return;
    await _posterDir.create(recursive: true);
    await f.writeAsBytes(b);
  }

  /// Sucht für alle Einträge ohne Metadaten bei TMDB. [retryMissing]: auch frühere Fehlschläge.
  Future<void> fetchMeta({bool retryMissing = false}) async {
    if (_fetching || tmdbKey.isEmpty) return;
    _fetching = true;
    error = null;
    if (retryMissing) notFound.clear();
    final todo = [for (final e in entries) if (!meta.containsKey(e.key) && !notFound.contains(e.key)) e];
    fetchTotal = todo.length;
    fetchDone = 0;
    notifyListeners();
    final api = Tmdb(tmdbKey);
    try {
      for (final e in todo) {
        try {
          var hits = await api.search(e.title, year: e.year, tv: e.isSeries);
          var hit = Tmdb.best(hits, e.title, e.year);
          if (hit == null && e.year != null) {
            hits = await api.search(e.title, tv: e.isSeries);
            hit = Tmdb.best(hits, e.title, e.year);
          }
          if (hit == null) {
            notFound.add(e.key);
          } else {
            final m = await api.details(hit.id, tv: e.isSeries);
            meta[e.key] = m;
            await _storePoster(api, m);
          }
        } on TmdbException catch (x) {
          error = x.message;
          break;
        } on Object catch (x) {
          _log.warning('TMDB für ${e.title}: $x');
          error = 'Netzwerkfehler bei TMDB. Später „Metadaten laden“ erneut starten.';
          break;
        }
        fetchDone++;
        if (fetchDone % 5 == 0) {
          notifyListeners();
          await _save();
        }
      }
    } finally {
      _fetching = false;
      await _save();
      notifyListeners();
    }
  }

  bool get fetching => _fetching;

  /// Manuelle Zuordnung nach „anderer Treffer“.
  Future<void> assign(KinoEntry e, TmdbHit hit) async {
    final api = Tmdb(tmdbKey);
    final m = await api.details(hit.id, tv: e.isSeries);
    meta[e.key] = m;
    notFound.remove(e.key);
    await _storePoster(api, m);
    await _save();
    notifyListeners();
  }

  Future<List<TmdbHit>> search(String q, {required bool tv}) => Tmdb(tmdbKey).search(q, tv: tv);
}
