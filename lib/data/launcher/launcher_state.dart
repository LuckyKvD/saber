import 'dart:convert';

import 'package:saber/data/launcher/app_folders.dart';
import 'package:saber/data/launcher/message_alert.dart';

/// Stand der Launcher-Einstellungen, der zwischen Geräten abgeglichen wird: nur Paketnamen und Ordnernamen,
/// keine Nachrichteninhalte, keine Widget-IDs. Ganzer Stand, der neuere gewinnt.
class LauncherState {
  const LauncherState({required this.updated, required this.favorites, required this.folders, required this.messageApps});

  /// Zeitpunkt der letzten Änderung durch den Nutzer (Millisekunden seit 1970); 0 = nie geändert.
  final int updated;

  /// null = nie gewählt (Standard-Favoriten gelten).
  final List<String>? favorites;
  final List<AppFolder> folders;
  final List<String> messageApps;

  static const version = 1;

  Map<String, Object?> toJson() => {
    'version': version,
    'updated': updated,
    'favorites': favorites,
    'folders': [for (final f in folders) f.toJson()],
    'messageApps': messageApps,
  };

  String encode() => jsonEncode(toJson());

  /// null bei unlesbaren Daten oder neuerer, unbekannter Version.
  static LauncherState? tryParse(String raw) {
    try {
      final j = jsonDecode(raw);
      if (j is! Map) return null;
      final v = j['version'];
      if (v is! int || v < 1 || v > version) return null;
      final updated = j['updated'];
      if (updated is! num) return null;
      final fav = j['favorites'];
      final folders = j['folders'];
      final msg = j['messageApps'];
      return LauncherState(
        updated: updated.toInt(),
        favorites: fav is List ? [for (final e in fav) if (e is String && e.isNotEmpty) e] : null,
        folders: folders is List ? AppFolders.parse(jsonEncode(folders)) : const [],
        messageApps: msg is List ? MessageApps.parse(jsonEncode(msg)) : const [],
      );
    } on FormatException {
      return null;
    }
  }

  /// Der neueste Stand aus [others], wenn er neuer ist als [own]; sonst null (nichts zu übernehmen).
  static LauncherState? newerThan(int ownUpdated, Iterable<LauncherState> others) {
    LauncherState? best;
    for (final o in others) {
      if (o.updated > ownUpdated && (best == null || o.updated > best.updated)) best = o;
    }
    return best;
  }
}
