import 'package:saber/data/launcher/favorites.dart';

/// Reine Logik fürs Spiele-Regal (Reihenfolge der gewählten Apps/Emulatoren).
abstract final class GameApps {
  static const maxApps = LauncherFavorites.maxFavorites;

  static List<String> parse(String raw) => LauncherFavorites.parse(raw) ?? const [];

  static String encode(List<String> packages) => LauncherFavorites.encode(packages);

  /// Hängt neue Pakete hinten an (ohne Doppelte, höchstens [maxApps]).
  static List<String> add(List<String> list, Iterable<String> more) {
    final out = List<String>.of(list);
    for (final p in more) {
      if (out.length >= maxApps) break;
      if (!out.contains(p)) out.add(p);
    }
    return out;
  }

  static List<String> remove(List<String> list, String package) => [for (final p in list) if (p != package) p];

  /// Wie `ReorderableListView.onReorder`: [to] ist die Zielposition vor dem Entfernen.
  static List<String> move(List<String> list, int from, int to) {
    if (from < 0 || from >= list.length) return list;
    final out = List<String>.of(list);
    final item = out.removeAt(from);
    var t = to;
    if (t > from) t--;
    out.insert(t.clamp(0, out.length).toInt(), item);
    return out;
  }
}
