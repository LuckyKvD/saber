import 'dart:convert';
import 'dart:io';

import 'package:logging/logging.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

/// Ein Lesezeichen in einem EPUB (Position als CFI, Fortschritt 0 bis 1 zur Anzeige).
class EpubBookmark {
  const EpubBookmark({required this.id, required this.cfi, required this.progress, required this.created, this.deleted});
  final String id;
  final String cfi;
  final double progress;
  final int created;

  /// Löschzeitpunkt (ms): Das Lesezeichen gilt als gelöscht, bleibt aber für den Abgleich zwischen Geräten erhalten.
  final int? deleted;

  bool get isDeleted => deleted != null;

  EpubBookmark withDeleted(int at) => EpubBookmark(id: id, cfi: cfi, progress: progress, created: created, deleted: at);

  Map<String, Object?> toJson() => {'id': id, 'cfi': cfi, 'p': progress, 't': created, if (deleted != null) 'd': deleted};

  static EpubBookmark? fromJson(Object? j) {
    if (j is! Map) return null;
    final id = j['id'];
    final cfi = j['cfi'];
    if (id is! String || id.isEmpty || cfi is! String || cfi.isEmpty) return null;
    final p = j['p'];
    final t = j['t'];
    final d = j['d'];
    return EpubBookmark(id: id, cfi: cfi, progress: p is num ? p.toDouble().clamp(0.0, 1.0) : 0, created: t is int ? t : 0, deleted: d is int ? d : null);
  }
}

/// EPUB-Lesestand und Lesezeichen je Buch (Schlüssel wie in der Bibliothek: Wurzel/relativer Pfad).
///
/// Lokal in `pdf_library/epub_state.json`. Die EPUB-Datei selbst wird nie verändert.
/// Version 2: `{"v":2,"cfi":{key: Position},"bm":{key: [Lesezeichen]}}`.
/// Version 1 (nur `cfi`) wird weiter gelesen. Unbekannte Versionen werden nicht gelesen und nicht überschrieben.
class EpubState {
  EpubState._();
  static final instance = EpubState._();
  static final _log = Logger('EpubState');

  static const version = 2;

  final cfi = <String, String>{};
  final bookmarks = <String, List<EpubBookmark>>{};
  File? _file;
  var _loaded = false;

  static Map<String, String> decode(String raw) {
    try {
      final j = jsonDecode(raw);
      if (j is! Map || (j['v'] != 1 && j['v'] != version)) return {};
      final c = j['cfi'];
      if (c is! Map) return {};
      return {
        for (final e in c.entries)
          if (e.key is String && e.value is String && (e.value as String).isNotEmpty) e.key as String: e.value as String,
      };
    } on Object {
      return {};
    }
  }

  static Map<String, List<EpubBookmark>> decodeBookmarks(String raw) {
    try {
      final j = jsonDecode(raw);
      if (j is! Map || j['v'] != version) return {};
      final b = j['bm'];
      if (b is! Map) return {};
      final out = <String, List<EpubBookmark>>{};
      for (final e in b.entries) {
        if (e.key is! String || e.value is! List) continue;
        final l = [for (final x in e.value as List) ?EpubBookmark.fromJson(x)];
        if (l.isNotEmpty) out[e.key as String] = l;
      }
      return out;
    } on Object {
      return {};
    }
  }

  static String encode(Map<String, String> cfi, [Map<String, List<EpubBookmark>> bookmarks = const {}]) => jsonEncode({
    'v': version,
    'cfi': cfi,
    'bm': {for (final e in bookmarks.entries) if (e.value.isNotEmpty) e.key: [for (final b in e.value) b.toJson()]},
  });

  Future<void> load() async {
    if (_loaded) return;
    final dir = Directory(p.join((await getApplicationSupportDirectory()).path, 'pdf_library'));
    await dir.create(recursive: true);
    _file = File(p.join(dir.path, 'epub_state.json'));
    try {
      if (_file!.existsSync()) {
        final raw = await _file!.readAsString();
        cfi.addAll(decode(raw));
        bookmarks.addAll(decodeBookmarks(raw));
      }
    } on Object catch (e) {
      _log.warning('EPUB-Lesestand nicht lesbar: $e');
    }
    _loaded = true;
  }

  String? positionOf(String key) => cfi[key];

  Future<void> setPosition(String key, String position) async {
    if (position.isEmpty || cfi[key] == position) return;
    cfi[key] = position;
    final f = _file;
    if (f == null) return;
    await _write(f);
  }

  Future<void> _write(File f) async {
    try {
      await f.writeAsString(encode(cfi, bookmarks), flush: true);
    } on Object catch (e) {
      _log.warning('EPUB-Lesestand nicht gespeichert: $e');
    }
  }

  /// Wird nach jeder Änderung an Lesezeichen aufgerufen (Anstoß für den Abgleich).
  void Function()? onChanged;

  /// Wird aufgerufen, wenn ein anderes Gerät Lesezeichen geändert hat (die offene Leseansicht aktualisiert sich).
  void Function()? notifyRemoteChange;

  /// Die gültigen (nicht gelöschten) Lesezeichen, nach Fortschritt sortiert.
  List<EpubBookmark> bookmarksOf(String key) =>
      List.unmodifiable([for (final b in bookmarks[key] ?? const <EpubBookmark>[]) if (!b.isDeleted) b]..sort((a, b) => a.progress.compareTo(b.progress)));

  /// Setzt ein Lesezeichen, außer es gibt an dieser Stelle schon eines (dann wird es entfernt). `true` = gesetzt.
  Future<bool> toggleBookmark(String key, String position, double progress) async {
    final l = bookmarks.putIfAbsent(key, () => []);
    final i = l.indexWhere((b) => b.cfi == position && !b.isDeleted);
    final now = DateTime.now().millisecondsSinceEpoch;
    final added = i < 0;
    if (added) {
      l.add(EpubBookmark(id: '$now-${deviceTag()}', cfi: position, progress: progress, created: now));
    } else {
      l[i] = l[i].withDeleted(now);
    }
    await _changed();
    return added;
  }

  Future<void> removeBookmark(String key, String id) async {
    final l = bookmarks[key];
    if (l == null) return;
    final i = l.indexWhere((b) => b.id == id && !b.isDeleted);
    if (i < 0) return;
    l[i] = l[i].withDeleted(DateTime.now().millisecondsSinceEpoch);
    await _changed();
  }

  Future<void> _changed() async {
    final f = _file;
    if (f != null) await _write(f);
    onChanged?.call();
  }

  /// Gerätekennung für eindeutige Lesezeichen-Ids (wird von außen gesetzt; ohne sie reicht die Zeit).
  String Function() deviceTag = () => '';

  /// Löschmarken älter als 90 Tage fallen weg.
  static const tombstoneMs = 90 * 24 * 3600 * 1000;

  /// Mischt zwei Stände: je Id gewinnt „gelöscht“, sonst der vorhandene Eintrag. Reihenfolge und Doppelte egal.
  static Map<String, List<EpubBookmark>> merge(Map<String, List<EpubBookmark>> a, Map<String, List<EpubBookmark>> b, {int? now}) {
    final t = now ?? DateTime.now().millisecondsSinceEpoch;
    final out = <String, List<EpubBookmark>>{};
    for (final key in {...a.keys, ...b.keys}) {
      final byId = <String, EpubBookmark>{};
      for (final x in [...?a[key], ...?b[key]]) {
        final old = byId[x.id];
        if (old == null) {
          byId[x.id] = x;
        } else if (old.deleted == null && x.deleted != null) {
          byId[x.id] = x;
        } else if (old.deleted != null && x.deleted != null && x.deleted! < old.deleted!) {
          byId[x.id] = x;
        }
      }
      final l = [for (final x in byId.values) if (x.deleted == null || t - x.deleted! < tombstoneMs) x]..sort((p, q) => p.id.compareTo(q.id));
      if (l.isNotEmpty) out[key] = l;
    }
    return out;
  }

  /// Inhalt der Abgleichsdatei dieses Geräts (Version 1): alle Lesezeichen inkl. Löschmarken.
  String syncJson() => jsonEncode({
    'v': 1,
    'bm': {
      for (final e in merge(bookmarks, const {}).entries) e.key: [for (final b in e.value) b.toJson()],
    },
  });

  /// Liest die Datei eines anderen Geräts und mischt sie ein. `true`, wenn sich hier etwas geändert hat.
  Future<bool> mergeRemote(String raw) async {
    final remote = decodeSync(raw);
    if (remote.isEmpty) return false;
    final before = encode(const {}, bookmarks);
    final merged = merge(bookmarks, remote);
    if (encode(const {}, merged) == before) return false;
    bookmarks
      ..clear()
      ..addAll(merged);
    final f = _file;
    if (f != null) await _write(f);
    return true;
  }

  /// Abgleichsdatei (Version 1) lesen; kaputte oder fremde Versionen ergeben nichts.
  static Map<String, List<EpubBookmark>> decodeSync(String raw) {
    try {
      final j = jsonDecode(raw);
      if (j is! Map || j['v'] != 1) return {};
      final b = j['bm'];
      if (b is! Map) return {};
      final out = <String, List<EpubBookmark>>{};
      for (final e in b.entries) {
        if (e.key is! String || e.value is! List) continue;
        final l = [for (final x in e.value as List) ?EpubBookmark.fromJson(x)];
        if (l.isNotEmpty) out[e.key as String] = l;
      }
      return out;
    } on Object {
      return {};
    }
  }
}
