import 'dart:convert';

import 'package:saber/data/launcher/launcher_api.dart';

/// Reine Logik für Favoriten und Hinweise (ohne Android, gut testbar).
abstract class LauncherFavorites {
  /// Voreinstellung, solange noch nichts gespeichert ist: Messenger. Nicht installierte fallen beim Anzeigen weg.
  static const defaults = ['com.whatsapp', 'org.thoughtcrime.securesms', 'ch.threema.app', 'org.telegram.messenger'];

  static const maxFavorites = 12;

  /// Gespeicherte Paketnamen. Leer/kaputt = noch nichts gespeichert (null).
  static List<String>? parse(String raw) {
    if (raw.trim().isEmpty) return null;
    try {
      final v = jsonDecode(raw);
      if (v is List) return [for (final e in v) if (e is String && e.isNotEmpty) e];
    } on FormatException {
      // kaputt: wie nicht gespeichert behandeln
    }
    return null;
  }

  static String encode(List<String> packages) => jsonEncode(packages);

  /// Favoriten in gespeicherter Reihenfolge, nur installierte Apps (je Paket die erste, private vor Arbeitsprofil).
  static List<LauncherApp> favoriteApps(List<LauncherApp> apps, List<String> packages) {
    final out = <LauncherApp>[];
    for (final p in packages) {
      final matches = apps.where((a) => a.package == p).toList()..sort((a, b) => (a.work ? 1 : 0).compareTo(b.work ? 1 : 0));
      if (matches.isNotEmpty) out.add(matches.first);
      if (out.length >= maxFavorites) break;
    }
    return out;
  }

  /// Apps mit offenen Hinweisen: viele zuerst, bei Gleichstand nach Name. Je Paket eine App.
  static List<LauncherApp> hintApps(List<LauncherApp> apps, Map<String, int> badges) {
    final seen = <String>{};
    final out = <LauncherApp>[];
    for (final a in apps) {
      if ((badges[a.package] ?? 0) > 0 && seen.add(a.package)) out.add(a);
    }
    out.sort((x, y) {
      final c = (badges[y.package] ?? 0).compareTo(badges[x.package] ?? 0);
      return c != 0 ? c : x.label.toLowerCase().compareTo(y.label.toLowerCase());
    });
    return out;
  }

  static int total(Map<String, int> badges) => badges.values.fold(0, (a, b) => a + b);

  static List<String> toggled(List<String> packages, String package) {
    if (packages.contains(package)) return [for (final p in packages) if (p != package) p];
    return [...packages, package];
  }

  /// Verschiebt [package] direkt vor [before]; ohne [before] ans Ende. Unbekannte Pakete ändern nichts.
  static List<String> movedBefore(List<String> packages, String package, String? before) {
    if (!packages.contains(package) || package == before) return packages;
    final rest = [for (final p in packages) if (p != package) p];
    final at = before == null ? rest.length : rest.indexOf(before);
    if (at < 0) return packages;
    return [...rest.take(at), package, ...rest.skip(at)];
  }
}
