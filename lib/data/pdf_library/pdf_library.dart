import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:logging/logging.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:saber/data/pdf_lab/pdf_lab_native.dart';

/// Ein gewählter Bibliotheksordner (Wurzel), z. B. auf der SD-Karte.
class PdfRoot {
  PdfRoot({required this.uri, required this.name});

  /// SAF-Baum-URI (dauerhaft freigegeben).
  final String uri;

  /// Kurzname (Standard: Ordnername). Geräteübergreifend gilt Kurzname + relativer Pfad.
  String name;

  Map<String, Object?> toJson() => {'uri': uri, 'name': name};

  factory PdfRoot.fromJson(Map<String, Object?> j) =>
      PdfRoot(uri: j['uri']! as String, name: (j['name'] as String?) ?? 'Bibliothek');
}

/// Ein PDF in einer Bibliothekswurzel.
class PdfBook {
  PdfBook({
    required this.rootName,
    required this.rel,
    required this.uri,
    required this.size,
    required this.modified,
  });

  final String rootName;

  /// Relativer Pfad inkl. Dateiname, immer mit `/`.
  final String rel;
  final String uri;
  final int size;
  final int modified;

  /// Geräteübergreifender Schlüssel: Wurzel-Kurzname + relativer Pfad.
  String get key => '$rootName/$rel';

  String get fileName => rel.contains('/') ? rel.substring(rel.lastIndexOf('/') + 1) : rel;

  String get title => fileName.replaceAll(RegExp(r'\.(pdf|epub)$', caseSensitive: false), '');

  /// EPUB statt PDF (eigene Leseansicht, kein PDF-Werkzeug).
  bool get isEpub => rel.toLowerCase().endsWith('.epub');

  /// Ordner relativ zur Wurzel ('' = direkt in der Wurzel).
  String get folder => rel.contains('/') ? rel.substring(0, rel.lastIndexOf('/')) : '';
}

enum PdfSort { name, lastOpened, modified }

/// Bibliothek der PDFs aus den gewählten Ordnern (Feder, Phase 1).
///
/// Alles bleibt lokal in `pdf_library/state.json` (App-Ordner, nicht im Sync).
/// Die PDFs selbst werden weder kopiert noch importiert.
class PdfLibrary extends ChangeNotifier {
  PdfLibrary._();
  static final instance = PdfLibrary._();

  static final _log = Logger('PdfLibrary');

  /// Name des Regals für PDFs direkt in einer Wurzel = Wurzelname (Annahme N2).
  static const favoritesShelf = '★ Favoriten';

  final roots = <PdfRoot>[];
  var books = <PdfBook>[];
  final favorites = <String>{};

  /// Blättergeräusch im Leser.
  var flipSound = true;

  /// Favorisierte Ordner als `Wurzel/Pfad`.
  final favoriteFolders = <String>{};

  /// Zeitpunkt (ms) der letzten Änderung je Favorit/Ordner, auch für entfernte
  /// (Grabstein). Grundlage für den Abgleich zwischen Geräten.
  final favTimes = <String, int>{};
  final folderTimes = <String, int>{};
  final lastOpened = <String, int>{};
  final lastPage = <String, int>{};

  /// Seitenzahl je Buch, gemerkt beim Lesen (nötig für „Seite 30 von 90“).
  final pageCount = <String, int>{};
  PdfSort sort = PdfSort.name;
  bool loaded = false;
  bool scanning = false;

  /// Wurzeln, die beim letzten Scan nicht lesbar waren (SD-Karte fehlt, Rechte weg).
  final unavailableRoots = <String>{};

  File? _file;

  Future<void> load() async {
    if (loaded) return;
    final dir = Directory(p.join((await getApplicationSupportDirectory()).path, 'pdf_library'));
    await dir.create(recursive: true);
    _file = File(p.join(dir.path, 'state.json'));
    try {
      if (_file!.existsSync()) {
        final j = jsonDecode(await _file!.readAsString()) as Map<String, Object?>;
        roots
          ..clear()
          ..addAll([for (final r in (j['roots'] as List? ?? const [])) PdfRoot.fromJson((r as Map).cast())]);
        favorites
          ..clear()
          ..addAll([for (final k in (j['favorites'] as List? ?? const [])) k as String]);
        favoriteFolders
          ..clear()
          ..addAll([for (final k in (j['favoriteFolders'] as List? ?? const [])) k as String]);
        favTimes
          ..clear()
          ..addAll(((j['favTimes'] as Map?) ?? const {}).cast<String, int>());
        folderTimes
          ..clear()
          ..addAll(((j['folderTimes'] as Map?) ?? const {}).cast<String, int>());
        flipSound = (j['flipSound'] as bool?) ?? true;
        lastOpened
          ..clear()
          ..addAll(((j['lastOpened'] as Map?) ?? const {}).cast<String, int>());
        lastPage
          ..clear()
          ..addAll(((j['lastPage'] as Map?) ?? const {}).cast<String, int>());
        pageCount
          ..clear()
          ..addAll(((j['pageCount'] as Map?) ?? const {}).cast<String, int>());
        shelfOrder
          ..clear()
          ..addAll(((j['shelfOrder'] as List?) ?? const []).cast<String>());
        sort = PdfSort.values.firstWhere((s) => s.name == j['sort'], orElse: () => PdfSort.name);
        final cached = (j['books'] as List?) ?? const [];
        books = [
          for (final b in cached)
            PdfBook(
              rootName: (b as Map)['root'] as String,
              rel: b['rel'] as String,
              uri: b['uri'] as String,
              size: (b['size'] as num).toInt(),
              modified: (b['modified'] as num).toInt(),
            ),
        ];
      }
    } on Object catch (e) {
      _log.warning('Zustand nicht lesbar, starte leer: $e');
    }
    loaded = true;
    notifyListeners();
  }

  /// Nach dem Anhängen von Anmerkungen: neue Größe und Zeit des Buchs merken.
  Future<PdfBook> updateBookMeta(PdfBook b, int size, int modified) async {
    final nb = PdfBook(rootName: b.rootName, rel: b.rel, uri: b.uri, size: size, modified: modified);
    books = [for (final x in books) x.key == b.key ? nb : x];
    if (_external.containsKey(b.key)) _external[b.key] = nb;
    await _save();
    notifyListeners();
    return nb;
  }

  Future<void> _save() async {
    final f = _file;
    if (f == null) return;
    final j = {
      'roots': [for (final r in roots) r.toJson()],
      'favorites': favorites.toList()..sort(),
      'flipSound': flipSound,
      'favoriteFolders': favoriteFolders.toList()..sort(),
      'favTimes': favTimes,
      'folderTimes': folderTimes,
      'lastOpened': lastOpened,
      'lastPage': lastPage,
      'pageCount': pageCount,
      'sort': sort.name,
      'shelfOrder': shelfOrder,
      // Zwischenspeicher der letzten Liste: Regale erscheinen sofort, auch ohne SD-Karte.
      'books': [
        for (final b in books)
          {'root': b.rootName, 'rel': b.rel, 'uri': b.uri, 'size': b.size, 'modified': b.modified},
      ],
    };
    try {
      await f.writeAsString(jsonEncode(j), flush: true);
    } on Object catch (e) {
      _log.warning('Speichern fehlgeschlagen: $e');
    }
  }

  /// Ordner hinzufügen. Gibt eine Fehlermeldung zurück oder null.
  Future<String?> addRoot() async {
    final r = await PdfLabNative.pickTree();
    if (r == null) return null;
    if (roots.any((x) => x.uri == r.uri)) return 'Dieser Ordner ist schon eingetragen.';
    var name = r.name;
    var i = 2;
    while (roots.any((x) => x.name == name)) {
      name = '${r.name} ($i)';
      i++;
    }
    roots.add(PdfRoot(uri: r.uri, name: name));
    notifyListeners();
    await _save();
    await rescan();
    return null;
  }

  Future<void> removeRoot(PdfRoot r) async {
    roots.remove(r);
    books = books.where((b) => b.rootName != r.name).toList();
    notifyListeners();
    await _save();
  }

  Future<void> renameRoot(PdfRoot r, String name) async {
    final n = name.trim();
    if (n.isEmpty || n.contains('/') || roots.any((x) => x != r && x.name == n)) return;
    final old = r.name;
    r.name = n;
    books = [
      for (final b in books)
        b.rootName == old
            ? PdfBook(rootName: n, rel: b.rel, uri: b.uri, size: b.size, modified: b.modified)
            : b,
    ];
    String re(String k) => k.startsWith('$old/') ? '$n/${k.substring(old.length + 1)}' : k;
    final now = _now();
    for (final k in favorites.toList()) {
      if (re(k) != k) {
        favTimes[k] = now;
        favTimes[re(k)] = now;
      }
    }
    for (final k in favoriteFolders.toList()) {
      if (re(k) != k) {
        folderTimes[k] = now;
        folderTimes[re(k)] = now;
      }
    }
    final fav = favorites.map(re).toList();
    favorites
      ..clear()
      ..addAll(fav);
    final ff = favoriteFolders.map(re).toList();
    favoriteFolders
      ..clear()
      ..addAll(ff);
    for (final m in [lastOpened, lastPage, pageCount]) {
      final e = {for (final k in m.keys) re(k): m[k]!};
      m
        ..clear()
        ..addAll(e);
    }
    notifyListeners();
    await _save();
  }

  /// Ordner neu einlesen. Bei Fehlern bleibt die letzte bekannte Liste erhalten.
  Future<void> rescan() async {
    if (scanning) return;
    scanning = true;
    notifyListeners();
    try {
      final result = <PdfBook>[];
      final failed = <String>{};
      for (final r in roots) {
        try {
          final l = await PdfLabNative.listTree(r.uri, kind: 'books');
          for (final m in l) {
            result.add(
              PdfBook(
                rootName: r.name,
                rel: m['rel']! as String,
                uri: m['uri']! as String,
                size: (m['size'] as num?)?.toInt() ?? -1,
                modified: (m['modified'] as num?)?.toInt() ?? -1,
              ),
            );
          }
        } on Object catch (e) {
          _log.warning('Wurzel ${r.name} nicht lesbar: $e');
          failed.add(r.name);
          // Letzte bekannte Liste dieser Wurzel behalten.
          result.addAll(books.where((b) => b.rootName == r.name));
        }
      }
      books = result;
      unavailableRoots
        ..clear()
        ..addAll(failed);
      await _save();
    } finally {
      scanning = false;
      notifyListeners();
    }
  }

  bool isFavorite(PdfBook b) => favorites.contains(b.key);

  static int _now() => DateTime.now().millisecondsSinceEpoch;

  /// Wird nach jeder Favoriten-Änderung aufgerufen (setzt der Abgleich).
  void Function()? onFavoritesChanged;

  Future<void> toggleFavorite(PdfBook b) async {
    if (!favorites.remove(b.key)) favorites.add(b.key);
    favTimes[b.key] = _now();
    notifyListeners();
    await _save();
    onFavoritesChanged?.call();
  }

  Future<void> setFlipSound(bool v) async {
    flipSound = v;
    notifyListeners();
    await _save();
  }

  bool isFavoriteFolder(String key) => favoriteFolders.contains(key);

  Future<void> toggleFavoriteFolder(String key) async {
    if (!favoriteFolders.remove(key)) favoriteFolders.add(key);
    folderTimes[key] = _now();
    notifyListeners();
    await _save();
    onFavoritesChanged?.call();
  }

  Future<void> removeFavoriteKey(String key) async {
    favorites.remove(key);
    favTimes[key] = _now();
    notifyListeners();
    await _save();
    onFavoritesChanged?.call();
  }

  // ------------------------------------------------- Abgleich zwischen Geräten

  /// Stand der Favoriten für die Datei dieses Geräts: Schlüssel → [1/0, Zeit].
  /// Entfernte Einträge bleiben als Grabstein (0) erhalten, damit das Entfernen
  /// auf anderen Geräten ankommt.
  Map<String, Object?> favoritesJson() {
    Map<String, List<int>> part(Set<String> on, Map<String, int> times) => {
      for (final k in {...on, ...times.keys}) k: [on.contains(k) ? 1 : 0, times[k] ?? 0],
    };
    return {
      'v': 1,
      'b': part(favorites, favTimes),
      'f': part(favoriteFolders, folderTimes),
    };
  }

  /// Übernimmt den Stand eines anderen Geräts: je Eintrag gewinnt die neuere
  /// Änderung. Gibt zurück, ob sich lokal etwas geändert hat.
  Future<bool> mergeFavorites(Map<String, Object?> remote) async {
    var changed = false;
    bool part(Object? raw, Set<String> on, Map<String, int> times) {
      var any = false;
      if (raw is! Map) return false;
      for (final e in raw.entries) {
        final v = e.value;
        if (e.key is! String || v is! List || v.length < 2) continue;
        final key = e.key as String;
        final fav = (v[0] as num).toInt() == 1;
        final t = (v[1] as num).toInt();
        final mine = times[key] ?? (on.contains(key) ? 0 : -1);
        if (t <= mine) continue;
        times[key] = t;
        if (fav) {
          on.add(key);
        } else {
          on.remove(key);
        }
        any = true;
      }
      return any;
    }

    changed = part(remote['b'], favorites, favTimes) | part(remote['f'], favoriteFolders, folderTimes);
    if (changed) {
      notifyListeners();
      await _save();
    }
    return changed;
  }

  /// Lesestand 0 bis 1 (aktuelle Seite von allen); `null`, wenn das Buch nie über die erste Seite hinaus gelesen wurde.
  double? readFraction(PdfBook b) {
    final n = pageCount[b.key];
    final p = lastPage[b.key];
    if (n == null || n < 2 || p == null || p <= 0) return null;
    return ((p + 1) / n).clamp(0.0, 1.0);
  }

  /// „Seite 30 von 90 · 33 %“ (Lesezeichen-Seite 1-basiert).
  String? readLabel(PdfBook b) {
    final f = readFraction(b);
    if (f == null) return null;
    if (b.isEpub) return '${(f * 100).round()} %';
    return 'Seite ${lastPage[b.key]! + 1} von ${pageCount[b.key]} · ${(f * 100).round()} %';
  }

  Future<void> setSort(PdfSort s) async {
    sort = s;
    notifyListeners();
    await _save();
  }

  Future<void> markOpened(PdfBook b, int page, {int? total}) async {
    lastOpened[b.key] = DateTime.now().millisecondsSinceEpoch;
    lastPage[b.key] = page;
    if (total != null && total > 0) pageCount[b.key] = total;
    // Ganz gelesen (letzte Seite erreicht): automatisch aus den Favoriten nehmen.
    final done = (readFraction(b) ?? 0) >= 1.0 && favorites.remove(b.key);
    if (done) favTimes[b.key] = _now();
    // Nicht sofort: markOpened läuft oft beim Schließen des Lesers.
    Future.microtask(notifyListeners);
    await _save();
    if (done) onFavoritesChanged?.call();
  }

  /// Nur die PDFs (für PDF-Werkzeuge: Anhänge, Teilen, Vorschaubilder, Zwei-Dateien-Ansicht).
  List<PdfBook> get pdfBooks => [for (final b in books) if (!b.isEpub) b];

  /// EPUB: Lesestand 0 bis 1 wird als Tausendstel in [lastPage] gespeichert (Seitenzahl 1000), damit
  /// Fortschrittsbalken, „Weiterlesen“-Erinnerung und Sortierung ohne Umbau für beide Formate gelten.
  static const epubScale = 1000;

  Future<void> markEpubProgress(PdfBook b, double progress) =>
      markOpened(b, (progress.clamp(0.0, 1.0) * (epubScale - 1)).round(), total: epubScale);

  PdfBook? byKey(String key) {
    for (final b in books) {
      if (b.key == key) return b;
    }
    return _external[key];
  }

  /// Von außen geöffnete PDFs (Dateimanager): nur für diese Sitzung, nicht in der Bibliothek gespeichert.
  final _external = <String, PdfBook>{};

  /// Meldet eine einzelne Datei als lesbares Buch an. Die Datei bleibt, wo sie ist.
  PdfBook addExternal({required String name, required String uri, required int size, required int modified}) {
    final b = PdfBook(rootName: 'extern', rel: name, uri: uri, size: size, modified: modified);
    _external[b.key] = b;
    return b;
  }

  /// Sortiert eine Liste nach der gewählten Reihenfolge.
  List<PdfBook> sorted(Iterable<PdfBook> l) {
    final r = l.toList();
    int byName(PdfBook a, PdfBook b) => a.title.toLowerCase().compareTo(b.title.toLowerCase());
    switch (sort) {
      case PdfSort.name:
        r.sort(byName);
      case PdfSort.lastOpened:
        r.sort((a, b) {
          final c = (lastOpened[b.key] ?? 0).compareTo(lastOpened[a.key] ?? 0);
          return c != 0 ? c : byName(a, b);
        });
      case PdfSort.modified:
        r.sort((a, b) {
          final c = b.modified.compareTo(a.modified);
          return c != 0 ? c : byName(a, b);
        });
    }
    return r;
  }

  /// Regale: Favoriten zuerst, dann je Wurzel die direkten Unterordner und
  /// die Wurzel selbst (für PDFs direkt darin), alphabetisch (Annahme N2).
  List<PdfShelf> shelves() {
    final result = <PdfShelf>[const PdfShelf(rootName: '', folder: '', favorites: true)];
    final seen = <String>{};
    final list = <PdfShelf>[];
    for (final b in books) {
      final top = b.folder.isEmpty ? '' : b.folder.split('/').first;
      final id = '${b.rootName}|$top';
      if (seen.add(id)) list.add(PdfShelf(rootName: b.rootName, folder: top));
    }
    // Die Wurzel selbst erscheint nur, wenn PDFs direkt darin liegen (siehe oben).
    int place(PdfShelf s) {
      final i = shelfOrder.indexOf(s.id);
      return i < 0 ? shelfOrder.length : i;
    }

    list.sort((a, b) {
      final d = place(a) - place(b);
      return d != 0 ? d : a.title.toLowerCase().compareTo(b.title.toLowerCase());
    });
    return result..addAll(list);
  }

  /// Reihenfolge der Regale, wie du sie geschoben hast (Kennungen).
  final shelfOrder = <String>[];

  /// Verschiebt ein Regal (Zählung mit den Favoriten an Platz 0, die vorn bleiben;
  /// [to] ist die Zielposition vor dem Entfernen).
  Future<void> moveShelf(int from, int to) async {
    final ids = [for (final s in shelves()) if (!s.favorites) s.id];
    final f = from - 1;
    var t = to - 1;
    if (f < 0 || f >= ids.length) return;
    final id = ids.removeAt(f);
    if (t > f) t--;
    ids.insert(t.clamp(0, ids.length).toInt(), id);
    shelfOrder
      ..clear()
      ..addAll(ids);
    notifyListeners();
    await _save();
  }
}

/// Ein Regal: Favoriten, oder ein Ordner einer Wurzel (`folder` leer = Wurzel selbst).
class PdfShelf {
  const PdfShelf({required this.rootName, required this.folder, this.favorites = false});

  final String rootName;
  final String folder;
  final bool favorites;

  String get id => favorites ? 'fav' : '$rootName|$folder';

  String get title => favorites ? PdfLibrary.favoritesShelf : (folder.isEmpty ? rootName : folder);

  @override
  bool operator ==(Object other) => other is PdfShelf && other.id == id;

  @override
  int get hashCode => id.hashCode;
}
