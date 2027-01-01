import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:logging/logging.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:saber/data/kino/kino_parse.dart';
import 'package:saber/data/kino/kino_secrets.dart';
import 'package:saber/data/kino/series_groups.dart';
import 'package:saber/data/kino/tmdb.dart';
import 'package:saber/data/kino/trakt.dart';
import 'package:saber/data/pdf_lab/pdf_lab_native.dart';
import 'package:saber/data/prefs.dart';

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
  /// „Fertig gesehen“: die letzten 3 % oder, bei langen Filmen (ab 30 Min.), die letzten 3 Minuten
  /// (Abspann). Kurze Videos (eigene Aufnahmen) zählen sonst schon beim Start als gesehen.
  static bool isDone(int pos, int dur) => dur > 0 && (pos > dur * 0.97 || (dur >= 1800000 && dur - pos < 180000));

  List<Object> toJson() => [posMs, durMs, watched ? 1 : 0, ts];
  static KinoProgress fromJson(List<dynamic> l) => KinoProgress(posMs: (l[0] as num).toInt(), durMs: (l[1] as num).toInt(), watched: l[2] == 1, ts: (l[3] as num).toInt());
}

enum KinoSort { title, year, added, rating, myRating, genre, country, unseen }

/// Reiter der Plakatwand. Gespeichert wird nur eine Abweichung von der automatischen Einordnung.
class KinoCat {
  static const film = 'film';
  static const serie = 'serie';
  static const eigene = 'eigene';
}

/// Angefangener Film bzw. angefangene Serie für die Startseite.
class KinoStarted {
  const KinoStarted({required this.entry, required this.file, required this.posMs, required this.durMs, required this.ts});

  final KinoEntry entry;

  /// Datei zum Weiterschauen (bei Serien die angefangene oder nächste Folge).
  final KinoFile file;
  final int posMs;
  final int durMs;
  final int ts;

  double get fraction => durMs > 0 ? (posMs / durMs).clamp(0.0, 1.0) : 0;
}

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
  final categoryOverride = <String, String>{};
  final customTitle = <String, String>{};

  /// Eigene Bewertung in halben Sternen: 1 bis 10 (10 = fünf Sterne). Nur auf diesem Gerät.
  final myRating = <String, int>{};

  /// Von Hand gesetzte Genres (ersetzen die von TMDB).
  final customGenres = <String, List<String>>{};
  final _frameTried = <String>{};

  // Trakt (nur lokal auf diesem Gerät)
  String traktId = '';
  String traktSecret = '';
  String traktAccess = '';
  String traktRefresh = '';
  int traktExpires = 0;
  final traktQueue = <Map<String, Object?>>[];
  String? traktStatus;
  bool _traktFlushing = false;
  bool _traktCancel = false;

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
  Directory get _frameDir => Directory(p.join(_dir.path, 'frames'));

  Future<void> load() async {
    if (loaded) return;
    _dir = Directory(p.join((await getApplicationSupportDirectory()).path, 'kino'));
    await _dir.create(recursive: true);
    var legacy = const KinoSecrets();
    var secrets = const KinoSecrets();
    try {
      await stows.kinoSecrets.waitUntilRead();
      secrets = KinoSecrets.decode(stows.kinoSecrets.value);
    } on Object catch (e) {
      _log.warning('Sicherer Speicher nicht lesbar (${e.runtimeType})');
    }
    try {
      final j = await readLibraryFile(_file);
      if (j != null) {
        rootUri = j['rootUri'] as String?;
        rootName = (j['rootName'] as String?) ?? '';
        legacy = KinoSecrets.fromLegacy(j);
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
        for (final e in ((j['cat'] as Map?) ?? const {}).entries) {
          categoryOverride[e.key as String] = e.value as String;
        }
        for (final e in ((j['ctitle'] as Map?) ?? const {}).entries) {
          customTitle[e.key as String] = e.value as String;
        }
        for (final e in ((j['myr'] as Map?) ?? const {}).entries) {
          myRating[e.key as String] = (e.value as num).toInt();
        }
        for (final e in ((j['cgenre'] as Map?) ?? const {}).entries) {
          customGenres[e.key as String] = [for (final g in e.value as List) g as String];
        }
        final t = ((j['trakt'] as Map?) ?? const {}).cast<String, Object?>();
        traktId = (t['id'] as String?) ?? '';
        traktExpires = ((t['exp'] as num?) ?? 0).toInt();
        for (final q in (t['queue'] as List? ?? const [])) {
          traktQueue.add((q as Map).cast<String, Object?>());
        }
      }
    } on Object catch (e) {
      _log.warning('Kino-Bibliothek nicht lesbar: $e');
    }
    if (secrets.isEmpty) secrets = legacy;
    tmdbKey = secrets.tmdbKey;
    traktSecret = secrets.traktSecret;
    traktAccess = secrets.traktAccess;
    traktRefresh = secrets.traktRefresh;
    loaded = true;
    // Alte Klartext-Werte entfernen: zweimal speichern, damit auch die `.bak` sauber ist.
    if (!legacy.isEmpty) {
      await _save();
      await _save();
    }
    notifyListeners();
  }

  Future<void> _save() async {
    // Erst sicher ablegen, dann die Datei ohne Zugangsdaten schreiben. Klappt das nicht,
    // bleiben sie vorerst in der Datei, damit nichts verloren geht.
    var secured = false;
    try {
      stows.kinoSecrets.value = KinoSecrets(tmdbKey: tmdbKey, traktSecret: traktSecret, traktAccess: traktAccess, traktRefresh: traktRefresh).encode();
      await stows.kinoSecrets.waitUntilWritten();
      secured = true;
    } on Object catch (e) {
      _log.warning('Sicherer Speicher nicht beschreibbar (${e.runtimeType})');
    }
    final j = {
      'rootUri': rootUri,
      'rootName': rootName,
      if (!secured) 'tmdbKey': tmdbKey,
      'files': [for (final f in files) {'rel': f.rel, 'uri': f.uri, 'size': f.size, 'mod': f.modified}],
      'meta': {for (final e in meta.entries) e.key: e.value.toJson()},
      'notFound': notFound.toList(),
      'progress': {for (final e in progress.entries) e.key: e.value.toJson()},
      'favs': favorites.toList(),
      'cat': categoryOverride,
      'ctitle': customTitle,
      'myr': myRating,
      'cgenre': customGenres,
      'trakt': {
        'id': traktId,
        if (!secured) ...{'secret': traktSecret, 'access': traktAccess, 'refresh': traktRefresh},
        'exp': traktExpires,
        'queue': traktQueue,
      },
    };
    final text = jsonEncode(j);
    // Nacheinander und absturzsicher schreiben: gleichzeitiges Speichern (z. B.
    // beim Abspielen) darf die Datei nicht beschädigen.
    return _writing = _writing.then((_) async {
      try {
        await writeLibraryFile(_file, text);
      } on Object catch (e) {
        _log.warning('Kino-Bibliothek nicht gespeichert: $e');
      }
    });
  }

  Future<void> _writing = Future.value();

  /// Erst vollständig daneben schreiben, dann tauschen; der alte Stand bleibt als `.bak`.
  static Future<void> writeLibraryFile(File file, String text) async {
    final tmp = File('${file.path}.tmp');
    await tmp.writeAsString(text, flush: true);
    if (file.existsSync()) await file.rename('${file.path}.bak');
    await tmp.rename(file.path);
  }

  /// Liest den gespeicherten Stand. Eine beschädigte Datei wird als `.defekt`
  /// aufgehoben und, soweit möglich, gerettet; sonst gilt die Sicherung `.bak`.
  static Future<Map<String, Object?>?> readLibraryFile(File file) async {
    if (file.existsSync()) {
      final bytes = await file.readAsBytes();
      final text = utf8.decode(bytes, allowMalformed: true);
      final whole = _object(text);
      if (whole != null) return whole;
      final keep = File('${file.path}.defekt');
      if (!keep.existsSync()) await keep.writeAsBytes(bytes, flush: true);
      final end = _firstObjectEnd(text);
      final part = end == null ? null : _object(text.substring(0, end));
      if (part != null) return part;
    }
    final bak = File('${file.path}.bak');
    if (!bak.existsSync()) return null;
    return _object(utf8.decode(await bak.readAsBytes(), allowMalformed: true));
  }

  static Map<String, Object?>? _object(String text) {
    try {
      final j = jsonDecode(text);
      return j is Map ? j.cast<String, Object?>() : null;
    } on FormatException {
      return null;
    }
  }

  /// Ende des ersten vollständigen JSON-Objekts (wenn dahinter Reste stehen).
  static int? _firstObjectEnd(String text) {
    var depth = 0;
    var inString = false;
    for (var i = 0; i < text.length; i++) {
      final c = text[i];
      if (inString) {
        if (c == '\\') {
          i++;
        } else if (c == '"') {
          inString = false;
        }
      } else if (c == '"') {
        inString = true;
      } else if (c == '{') {
        depth++;
      } else if (c == '}') {
        if (--depth == 0) return i + 1;
      }
    }
    return null;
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
      _mergeSeriesData();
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
    for (final f in files) {
      final n = f.name;
      if (n.kind != KinoKind.episode) {
        final k = 'm|${n.key}';
        // Gleicher Film doppelt: die größere Datei zählt (wie bei der Kodi-Ablage).
        final old = movies[k];
        if (old == null || f.size > old.files.first.size) {
          movies[k] = KinoEntry(key: k, isSeries: false, title: n.title, year: n.year, files: [f]);
        }
      }
    }
    return [...movies.values, for (final g in groupSeries(files.where((f) => f.name.kind == KinoKind.episode))) _seriesEntry(g)];
  }

  /// Der Schlüssel, unter dem die Angaben zur Serie liegen: eigene Eingaben
  /// zuerst, dann Daten der Filmdatenbank, dann der Name mit Jahr.
  String _primaryKey(Map<String, List<KinoFile>> group) {
    int score(String k) =>
        (favorites.contains(k) || myRating.containsKey(k) || customTitle.containsKey(k) || customGenres.containsKey(k) || categoryOverride.containsKey(k) ? 8 : 0) +
        (meta.containsKey(k) ? 4 : 0) +
        (group[k]!.first.name.year != null ? 2 : 0);
    return group.keys.reduce((a, b) => score(b) > score(a) || (score(b) == score(a) && group[b]!.length > group[a]!.length) ? b : a);
  }

  KinoEntry _seriesEntry(Map<String, List<KinoFile>> group) {
    final key = _primaryKey(group);
    final name = group[key]!.first.name;
    return KinoEntry(
      key: key,
      isSeries: true,
      title: name.title,
      year: name.year ?? group.values.map((l) => l.first.name.year).nonNulls.firstOrNull,
      files: [for (final l in group.values) ...l],
    );
  }

  /// Nach dem Neueinlesen: Angaben zusammengeführter Doppel ziehen zum
  /// verbleibenden Eintrag um. Vorhandenes wird nicht überschrieben.
  void _mergeSeriesData() {
    for (final group in groupSeries(files.where((f) => f.name.kind == KinoKind.episode))) {
      if (group.length < 2) continue;
      final to = _primaryKey(group);
      void move<V>(Map<String, V> m, String from) {
        final v = m.remove(from);
        if (v != null) m.putIfAbsent(to, () => v);
      }

      for (final from in group.keys) {
        if (from == to) continue;
        if (favorites.remove(from)) favorites.add(to);
        move(myRating, from);
        move(customTitle, from);
        move(customGenres, from);
        move(categoryOverride, from);
        move(meta, from);
        notFound.remove(from);
      }
    }
  }

  /// Automatisch: Filme ohne „Name (Jahr)“ kommen zu „Eigene Filme“, Serien zu „Serien“.
  /// Eine vom Nutzer gesetzte Zuordnung hat Vorrang.
  String category(KinoEntry e) {
    final o = categoryOverride[e.key];
    if (o != null) return o;
    if (e.isSeries) return KinoCat.serie;
    return e.files.first.name.kind == KinoKind.unknown ? KinoCat.eigene : KinoCat.film;
  }

  /// Genres: von Hand gesetzte, sonst die von TMDB; leer bei Einträgen ohne beides.
  List<String> genresOf(KinoEntry e) => customGenres[e.key] ?? meta[e.key]?.genres ?? const [];

  /// Alle vorkommenden Genres der Einträge [l] mit Anzahl, nach Name sortiert.
  Map<String, int> genreCounts(Iterable<KinoEntry> l) {
    final m = <String, int>{};
    for (final e in l) {
      for (final g in genresOf(e)) {
        m[g] = (m[g] ?? 0) + 1;
      }
    }
    return Map.fromEntries(m.entries.toList()..sort((a, b) => a.key.toLowerCase().compareTo(b.key.toLowerCase())));
  }

  /// Herkunftsländer (TMDB-Produktionsländer); bei Einträgen ohne TMDB-Daten leer.
  List<String> countriesOf(KinoEntry e) => meta[e.key]?.countries ?? const [];

  Map<String, int> countryCounts(Iterable<KinoEntry> l) {
    final m = <String, int>{};
    for (final e in l) {
      for (final c in countriesOf(e)) {
        m[c] = (m[c] ?? 0) + 1;
      }
    }
    return Map.fromEntries(m.entries.toList()..sort((a, b) => a.key.toLowerCase().compareTo(b.key.toLowerCase())));
  }

  static const noCountry = 'Ohne Land';
  String mainCountry(KinoEntry e) => countriesOf(e).firstOrNull ?? noCountry;

  /// Wie weit der Eintrag gesehen ist (0 bis 1), `null` wenn nicht angefangen oder ganz gesehen.
  /// Film: Stand der Wiedergabe. Serie: gesehene Folgen plus Stand der angefangenen Folge.
  double? progressFraction(KinoEntry e) {
    if (e.files.isEmpty || isSeen(e)) return null;
    if (!e.isSeries) {
      final pr = progress[e.files.first.rel];
      if (pr == null || pr.posMs <= 0 || pr.durMs <= 0) return null;
      return (pr.posMs / pr.durMs).clamp(0.0, 1.0);
    }
    var done = 0.0;
    var any = false;
    for (final f in e.files) {
      final pr = progress[f.rel];
      if (pr == null) continue;
      if (pr.watched) {
        done += 1;
        any = true;
      } else if (pr.posMs > 0 && pr.durMs > 0) {
        done += (pr.posMs / pr.durMs).clamp(0.0, 1.0);
        any = true;
      }
    }
    return any ? (done / e.files.length).clamp(0.0, 1.0) : null;
  }

  /// Text zum Balken: Film „30 von 90 Min. · 33 %“, Serie „5 von 12 Folgen · 42 %“; `null` ohne Fortschritt.
  String? progressLabel(KinoEntry e) {
    final f = progressFraction(e);
    if (f == null) return null;
    final pct = '${(f * 100).round()} %';
    if (e.isSeries) {
      final n = e.files.where((x) => progress[x.rel]?.watched ?? false).length;
      return '$n von ${e.files.length} Folgen · $pct';
    }
    final pr = progress[e.files.first.rel]!;
    return '${pr.posMs ~/ 60000} von ${(pr.durMs / 60000).round()} Min. · $pct';
  }

  /// Gruppe für „nach Genre“: das erste Genre, sonst [noGenre].
  static const noGenre = 'Ohne Genre';
  String mainGenre(KinoEntry e) => genresOf(e).firstOrNull ?? noGenre;

  /// Eigene Bewertung setzen (1 bis 10 halbe Sterne); 0 oder `null` löscht sie.
  Future<void> setMyRating(KinoEntry e, int? v) async {
    if (v == null || v <= 0) {
      myRating.remove(e.key);
    } else {
      myRating[e.key] = v.clamp(1, 10);
    }
    notifyListeners();
    await _save();
  }

  Future<void> setCustomGenres(KinoEntry e, List<String> genres) async {
    final g = [for (final x in genres) if (x.trim().isNotEmpty) x.trim()];
    if (g.isEmpty) {
      customGenres.remove(e.key);
    } else {
      customGenres[e.key] = g;
    }
    notifyListeners();
    await _save();
  }

  String titleOf(KinoEntry e) => customTitle[e.key] ?? meta[e.key]?.title ?? e.title;

  Future<void> setCategory(KinoEntry e, String cat) async {
    final auto = e.isSeries ? KinoCat.serie : (e.files.first.name.kind == KinoKind.unknown ? KinoCat.eigene : KinoCat.film);
    if (cat == auto) {
      categoryOverride.remove(e.key);
    } else {
      categoryOverride[e.key] = cat;
    }
    notifyListeners();
    await _save();
    if (cat != KinoCat.eigene) unawaited(fetchMeta());
  }

  Future<void> setCustomTitle(KinoEntry e, String title) async {
    final t = title.trim();
    if (t.isEmpty) {
      customTitle.remove(e.key);
    } else {
      customTitle[e.key] = t;
    }
    notifyListeners();
    await _save();
  }

  List<KinoEntry> inCategory(String cat) => [for (final e in entries) if (category(e) == cat) e];

  List<KinoEntry> sorted(List<KinoEntry> l, KinoSort s) {
    final out = [...l];
    String t(KinoEntry e) => titleOf(e).toLowerCase().replaceFirst(RegExp(r'^(der|die|das|the|ein|eine|a|an) '), '');
    switch (s) {
      case KinoSort.title:
        out.sort((a, b) => t(a).compareTo(t(b)));
      case KinoSort.year:
        out.sort((a, b) => ((meta[b.key]?.year ?? b.year ?? 0)).compareTo(meta[a.key]?.year ?? a.year ?? 0));
      case KinoSort.added:
        out.sort((a, b) => b.added.compareTo(a.added));
      case KinoSort.rating:
        out.sort((a, b) => (meta[b.key]?.rating ?? 0).compareTo(meta[a.key]?.rating ?? 0));
      case KinoSort.myRating:
        out.sort((a, b) {
          final c = (myRating[b.key] ?? 0).compareTo(myRating[a.key] ?? 0);
          return c != 0 ? c : t(a).compareTo(t(b));
        });
      case KinoSort.genre:
        out.sort((a, b) {
          final ga = genresOf(a).isEmpty ? '\uffff' : genresOf(a).first.toLowerCase();
          final gb = genresOf(b).isEmpty ? '\uffff' : genresOf(b).first.toLowerCase();
          final c = ga.compareTo(gb);
          return c != 0 ? c : t(a).compareTo(t(b));
        });
      case KinoSort.country:
        out.sort((a, b) {
          final ca = countriesOf(a).isEmpty ? '\uffff' : countriesOf(a).first.toLowerCase();
          final cb = countriesOf(b).isEmpty ? '\uffff' : countriesOf(b).first.toLowerCase();
          final c = ca.compareTo(cb);
          return c != 0 ? c : t(a).compareTo(t(b));
        });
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
    if (done && !(old?.watched ?? false)) _traktEnqueue(f);
    await _save();
    if (done && traktQueue.isNotEmpty) unawaited(flushTrakt());
  }

  /// Markiert Dateien als gesehen/ungesehen. Nur ein einzelner Film bzw. eine einzelne
  /// Folge wird zu Trakt gemeldet; ganze Serien oder Staffeln auf einmal nicht.
  Future<void> setWatched(Iterable<KinoFile> fs, {required bool watched}) async {
    final list = fs.toList();
    for (final f in list) {
      final old = progress[f.rel];
      progress[f.rel] = KinoProgress(posMs: 0, durMs: old?.durMs ?? 0, watched: watched, ts: DateTime.now().millisecondsSinceEpoch);
      if (watched && list.length == 1 && !(old?.watched ?? false)) _traktEnqueue(f);
    }
    notifyListeners();
    await _save();
    if (traktQueue.isNotEmpty) unawaited(flushTrakt());
  }

  /// Setzt angefangene Wiedergaben der Einträge zurück (gesehen-Markierungen bleiben).
  Future<void> resetPosition(KinoEntry e) async {
    for (final f in e.files) {
      final old = progress[f.rel];
      if (old != null && old.posMs > 0) progress[f.rel] = KinoProgress(posMs: 0, durMs: old.durMs, watched: old.watched, ts: old.ts);
    }
    notifyListeners();
    await _save();
  }

  /// Angefangene Filme und Serien, zuletzt benutzte zuerst. Serien: die angefangene
  /// Folge, sonst die nächste ungesehene nach der zuletzt gesehenen, sofern schon etwas gesehen ist.
  List<KinoStarted> get started {
    final out = <KinoStarted>[];
    for (final e in entries) {
      if (!e.isSeries) {
        final f = e.files.first;
        final pr = progress[f.rel];
        if (pr != null && pr.posMs > 0) out.add(KinoStarted(entry: e, file: f, posMs: pr.posMs, durMs: pr.durMs, ts: pr.ts));
        continue;
      }
      final ordered = [for (final l in e.seasons.values) ...l];
      KinoFile? part;
      var pts = 0;
      var lastWatched = -1;
      var watchedTs = 0;
      for (var i = 0; i < ordered.length; i++) {
        final pr = progress[ordered[i].rel];
        if (pr == null) continue;
        if (pr.posMs > 0 && pr.ts > pts) {
          pts = pr.ts;
          part = ordered[i];
        }
        if (pr.watched) {
          lastWatched = i;
          if (pr.ts > watchedTs) watchedTs = pr.ts;
        }
      }
      if (part != null) {
        final pr = progress[part.rel]!;
        out.add(KinoStarted(entry: e, file: part, posMs: pr.posMs, durMs: pr.durMs, ts: pts > watchedTs ? pts : watchedTs));
      } else if (lastWatched >= 0 && !isSeen(e)) {
        final next = ordered.skip(lastWatched + 1).where((f) => !(progress[f.rel]?.watched ?? false)).firstOrNull ?? ordered.firstWhere((f) => !(progress[f.rel]?.watched ?? false));
        out.add(KinoStarted(entry: e, file: next, posMs: 0, durMs: 0, ts: watchedTs));
      }
    }
    out.sort((a, b) => b.ts.compareTo(a.ts));
    return out;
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
    final todo = [for (final e in entries) if (category(e) != KinoCat.eigene && !meta.containsKey(e.key) && !notFound.contains(e.key)) e];
    // Ältere Metadaten kennen das Herkunftsland noch nicht: einmal pro App-Start nachladen.
    final upd = [for (final e in entries) if (meta[e.key] != null && meta[e.key]!.countries.isEmpty && !_countryTried.contains(e.key)) e];
    fetchTotal = todo.length + upd.length;
    fetchDone = 0;
    notifyListeners();
    final api = Tmdb(tmdbKey);
    try {
      for (final e in todo) {
        try {
          final q = customTitle[e.key] ?? e.title;
          var hits = await api.search(q, year: e.year, tv: e.isSeries);
          var hit = Tmdb.best(hits, q, e.year);
          if (hit == null && e.year != null) {
            hits = await api.search(q, tv: e.isSeries);
            hit = Tmdb.best(hits, q, e.year);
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
      for (final e in upd) {
        if (error != null) break;
        _countryTried.add(e.key);
        final old = meta[e.key];
        if (old == null) continue;
        try {
          final m = await api.details(old.tmdbId, tv: old.isTv);
          if (m.countries.isNotEmpty) {
            meta[e.key] = KinoMeta(
              tmdbId: old.tmdbId,
              isTv: old.isTv,
              title: old.title,
              originalTitle: old.originalTitle,
              year: old.year,
              overview: old.overview,
              genres: old.genres,
              runtime: old.runtime,
              rating: m.rating > 0 ? m.rating : old.rating,
              posterPath: old.posterPath,
              seasons: old.seasons,
              countries: m.countries,
            );
          }
        } on TmdbException catch (x) {
          error = x.message;
        } on Object catch (x) {
          _log.warning('TMDB-Land für ${e.title}: $x');
          error = 'Netzwerkfehler bei TMDB. Später „Metadaten laden“ erneut starten.';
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
  final _countryTried = <String>{};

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

  // ------------------------------------------------------------ Einzelbild-Plakate

  static String _hash(String s) {
    var h = 0x811c9dc5;
    for (final c in s.codeUnits) {
      h = ((h ^ c) * 0x01000193) & 0xffffffff;
    }
    return h.toRadixString(16);
  }

  File _frameFileFor(KinoEntry e) => File(p.join(_frameDir.path, '${_hash(e.files.first.rel)}.jpg'));

  /// Plakat von TMDB, sonst ein Einzelbild aus dem Video.
  File? posterOf(KinoEntry e) {
    final m = meta[e.key];
    final tm = m == null ? null : posterFile(m);
    if (tm != null) return tm;
    final fr = _frameFileFor(e);
    return fr.existsSync() ? fr : null;
  }

  /// Standbild (16:9, 640 px) für das Startseiten-Widget. Wird einmal aus dem Video gezogen
  /// und gemerkt; ohne laufendes Decoding. Null, wenn die Datei nicht erreichbar ist.
  Future<File?> stillFor(KinoFile f) async {
    final dir = Directory(p.join(_dir.path, 'stills'));
    final out = File(p.join(dir.path, '${_hash(f.rel)}.jpg'));
    if (out.existsSync()) return out;
    try {
      final b = await _stillCh.invokeMethod<Uint8List>('frame', {'uri': f.uri, 'width': 640});
      if (b == null || b.isEmpty) return null;
      await dir.create(recursive: true);
      await out.writeAsBytes(b);
      return out;
    } on Object catch (x) {
      _log.warning('Standbild für ${f.rel}: $x');
      return null;
    }
  }

  static const _stillCh = MethodChannel('de.luckykvd.feder/frame');

  static const _frameCh = MethodChannel('de.luckykvd.feder/frame');
  bool _framing = false;

  /// Zieht für Einträge ohne Plakat ein Bild aus dem Video (nacheinander, im Hintergrund).
  Future<void> makeFrames() async {
    if (_framing || !loaded || rootUri == null) return;
    _framing = true;
    try {
      await _frameDir.create(recursive: true);
      var n = 0;
      for (final e in entries) {
        final m = meta[e.key];
        if (m != null && posterFile(m) != null) continue;
        final out = _frameFileFor(e);
        if (out.existsSync() || !_frameTried.add(e.key)) continue;
        try {
          final b = await _frameCh.invokeMethod<Uint8List>('frame', {'uri': e.files.first.uri, 'width': 342});
          if (b != null && b.isNotEmpty) await out.writeAsBytes(b);
        } on Object catch (x) {
          _log.warning('Einzelbild für ${e.title}: $x');
        }
        if (++n % 3 == 0) notifyListeners();
      }
    } finally {
      _framing = false;
      notifyListeners();
    }
  }

  // ------------------------------------------------------------------ Trakt

  bool get traktLinked => traktAccess.isNotEmpty;
  bool get traktCancelled => _traktCancel;

  Future<void> setTraktApp(String id, String secret) async {
    traktId = id.trim();
    traktSecret = secret.trim();
    await _save();
    notifyListeners();
  }

  Future<void> traktDisconnect() async {
    traktAccess = '';
    traktRefresh = '';
    traktExpires = 0;
    traktQueue.clear();
    traktStatus = null;
    _traktCancel = true;
    await _save();
    notifyListeners();
  }

  void traktCancel() => _traktCancel = true;

  /// Geräte-Anmeldung. [onCode] zeigt dem Nutzer Code und Adresse an; danach wird abgefragt, bis er
  /// freigegeben hat, der Code abläuft oder [traktCancel] aufgerufen wird. Rückgabe: Fehlertext oder `null`.
  Future<String?> traktConnect(void Function(TraktDeviceCode code) onCode) async {
    if (traktId.isEmpty) return 'Client-ID fehlt.';
    final api = Trakt(traktId, traktSecret);
    final verifier = Trakt.newVerifier();
    _traktCancel = false;
    try {
      final dc = await api.deviceCode(verifier: verifier);
      onCode(dc);
      final wait = dc.interval;
      final end = DateTime.now().add(Duration(seconds: dc.expiresIn));
      while (DateTime.now().isBefore(end)) {
        await Future<void>.delayed(Duration(seconds: wait));
        if (_traktCancel) return 'Abgebrochen.';
        try {
          final t = await api.pollToken(dc.deviceCode, verifier: verifier);
          if (t != null) {
            traktAccess = t.access;
            traktRefresh = t.refresh;
            traktExpires = t.expiresAt;
            traktStatus = 'Verbunden.';
            await _save();
            notifyListeners();
            unawaited(flushTrakt());
            return null;
          }
        } on TraktException catch (x) {
          return x.message;
        }
      }
      return 'Code abgelaufen. Neu verbinden.';
    } on TraktException catch (x) {
      return x.message;
    } on Object catch (x) {
      _log.warning('Trakt-Anmeldung: $x');
      return 'Keine Verbindung zu Trakt.';
    }
  }

  void _traktEnqueue(KinoFile f) {
    if (!traktLinked) return;
    final n = f.name;
    KinoEntry? e;
    for (final x in entries) {
      if (x.files.any((y) => y.rel == f.rel)) e = x;
    }
    if (e == null || category(e) == KinoCat.eigene) return;
    final m = meta[e.key];
    if (m == null || m.isTv != (n.kind == KinoKind.episode)) return;
    final at = DateTime.now();
    final Map<String, Object?> body;
    if (n.kind == KinoKind.episode) {
      if (n.season == null || n.episode == null) return;
      body = Trakt.episodeBody(m.tmdbId, n.season!, n.episode!, at);
    } else {
      body = Trakt.movieBody(m.tmdbId, at);
    }
    traktQueue.add({'rel': f.rel, 'body': body});
  }

  List<TraktSeen> _seen = const [];
  DateTime? _seenAt;

  /// Trakt-Verlauf seit gestern (höchstens alle 10 Minuten neu gefragt). Ohne Verbindung der letzte Stand.
  Future<List<TraktSeen>> traktRecent(DateTime now) async {
    if (!traktLinked || (_seenAt != null && now.difference(_seenAt!) < const Duration(minutes: 10))) return _seen;
    final api = Trakt(traktId, traktSecret);
    try {
      if (now.millisecondsSinceEpoch ~/ 1000 > traktExpires - 300) {
        final t = await api.refresh(traktRefresh);
        traktAccess = t.access;
        traktRefresh = t.refresh;
        traktExpires = t.expiresAt;
        await _save();
      }
      _seen = await api.history(traktAccess, DateTime(now.year, now.month, now.day - 1), now.add(const Duration(days: 1)));
      _seenAt = now;
    } on Object catch (x) {
      _log.info('Trakt-Verlauf später: $x');
    }
    return _seen;
  }

  /// Sendet wartende Meldungen. Bleibt etwas liegen (offline, Limit), bleibt es in der Warteschlange.
  Future<void> flushTrakt() async {
    if (_traktFlushing || !traktLinked || traktQueue.isEmpty) return;
    _traktFlushing = true;
    final api = Trakt(traktId, traktSecret);
    try {
      if (DateTime.now().millisecondsSinceEpoch ~/ 1000 > traktExpires - 300) {
        final t = await api.refresh(traktRefresh);
        traktAccess = t.access;
        traktRefresh = t.refresh;
        traktExpires = t.expiresAt;
      }
      while (traktQueue.isNotEmpty) {
        final item = traktQueue.first;
        final ok = await api.addHistory(traktAccess, (item['body']! as Map).cast<String, Object?>());
        traktStatus = ok ? 'Zuletzt an Trakt gemeldet.' : 'Trakt kennt einen Eintrag nicht (übersprungen).';
        traktQueue.removeAt(0);
        await _save();
        notifyListeners();
      }
    } on TraktException catch (x) {
      traktStatus = x.message;
      if (x.status == 401 || x.status == 400 || x.status == 403) {
        traktAccess = '';
        traktStatus = 'Trakt-Anmeldung abgelaufen. In den Kino-Einstellungen neu verbinden.';
      }
    } on Object catch (x) {
      _log.info('Trakt später erneut: $x');
      traktStatus = 'Trakt nicht erreichbar, ${traktQueue.length} Meldung(en) warten.';
    } finally {
      _traktFlushing = false;
      await _save();
      notifyListeners();
    }
  }
}
