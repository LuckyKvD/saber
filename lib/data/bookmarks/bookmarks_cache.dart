import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:saber/data/bookmarks/bookmarks_api.dart';

/// Zwischenspeicher aller Lesezeichen und Ordner für Leiste, Browser und Seite.
/// Lädt nur bei Bedarf (Antippen), nie im Hintergrund.
class BookmarksCache extends ChangeNotifier {
  BookmarksCache._();
  static final instance = BookmarksCache._();

  List<Bookmark> bookmarks = const [];
  List<BookmarkFolder> tree = const [];
  List<String> tags = const [];

  /// Reihenfolge je Ordner (Hauptordner = -1); leer, wenn der Server sie nicht lieferte.
  Map<int, List<OrderItem>> order = const {};
  DateTime? loadedAt;
  bool loading = false;
  String? error;

  static const maxAge = Duration(minutes: 5);

  bool get stale => loadedAt == null || DateTime.now().difference(loadedAt!) > maxAge;

  /// Lädt neu, wenn veraltet (oder [force]).
  Future<void> ensure({bool force = false, BookmarksApi? api}) async {
    if (loading || !BookmarksApi.configured) return;
    if (!force && !stale) return;
    loading = true;
    error = null;
    notifyListeners();
    final a = api ?? BookmarksApi();
    try {
      final b = await a.all();
      final f = await a.folders();
      final t = await a.tags();
      Map<int, List<OrderItem>> o = const {};
      try {
        o = await a.childOrder();
      } on Object {
        // ohne Reihenfolge: Standardreihenfolge des Servers
      }
      order = o;
      bookmarks = b;
      tree = f;
      tags = t;
      loadedAt = DateTime.now();
    } on BookmarkException catch (e) {
      error = e.message;
    } finally {
      if (api == null) a.close();
      loading = false;
      notifyListeners();
    }
  }

  /// Nach Änderungen: neu laden.
  Future<void> refresh({BookmarksApi? api}) => ensure(force: true, api: api);

  /// Setzt Daten direkt (Tests).
  @visibleForTesting
  void setData(List<Bookmark> b, List<BookmarkFolder> t) {
    bookmarks = b;
    tree = t;
    loadedAt = DateTime.now();
    notifyListeners();
  }

  Map<int, BookmarkFolder> get folderMap {
    final m = <int, BookmarkFolder>{};
    void walk(List<BookmarkFolder> l) {
      for (final f in l) {
        m[f.id] = f;
        walk(f.children);
      }
    }

    walk(tree);
    return m;
  }

  /// Unterordner von [id] (-1 = Hauptordner).
  List<BookmarkFolder> subfolders(int id) {
    final l = id == -1 ? tree : (folderMap[id]?.children ?? const <BookmarkFolder>[]);
    return sortByOrder(l, id, 'folder', (f) => f.id);
  }

  /// Sortiert [l] nach der Server-Reihenfolge von [parent]; Unbekannte folgen in alter Reihenfolge.
  List<T> sortByOrder<T>(List<T> l, int parent, String type, int Function(T) idOf) {
    final o = order[parent];
    if (o == null || o.isEmpty) return l;
    final pos = <int, int>{for (var i = 0; i < o.length; i++) if (o[i].type == type) o[i].id: i};
    final idx = <T, int>{for (var i = 0; i < l.length; i++) l[i]: i};
    final out = List<T>.of(l);
    out.sort((a, b) {
      final pa = pos[idOf(a)] ?? (1 << 30) + idx[a]!;
      final pb = pos[idOf(b)] ?? (1 << 30) + idx[b]!;
      return pa.compareTo(pb);
    });
    return out;
  }

  /// Lesezeichen, die direkt in [id] liegen (-1 = Hauptordner).
  List<Bookmark> inFolder(int id) => sortByOrder(
    bookmarks.where((b) => id == -1 ? (b.folders.isEmpty || b.folders.contains(-1)) : b.folders.contains(id)).toList(),
    id,
    'bookmark',
    (b) => b.id,
  );

  /// Weg vom Hauptordner bis [id] (ohne Hauptordner).
  List<BookmarkFolder> pathTo(int id) {
    final m = folderMap;
    final out = <BookmarkFolder>[];
    var cur = m[id];
    var guard = 0;
    while (cur != null && guard++ < 50) {
      out.insert(0, cur);
      cur = m[cur.parent];
    }
    return out;
  }

  /// [id] und alle Ordner darunter (zum Ausschließen beim Verschieben).
  Set<int> descendants(int id) {
    final out = <int>{id};
    void walk(List<BookmarkFolder> l) {
      for (final f in l) {
        out.add(f.id);
        walk(f.children);
      }
    }

    walk(folderMap[id]?.children ?? const []);
    return out;
  }
}
