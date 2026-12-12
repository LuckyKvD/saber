import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:saber/data/launcher/launcher_api.dart';

/// Ein Ordner in „Alle Apps“: Name und Paketnamen. Mehr wird nicht gespeichert; Apps selbst bleiben unberührt.
@immutable
class AppFolder {
  const AppFolder({required this.id, required this.name, required this.packages});

  final String id;
  final String name;
  final List<String> packages;

  AppFolder copyWith({String? name, List<String>? packages}) => AppFolder(id: id, name: name ?? this.name, packages: packages ?? this.packages);

  Map<String, Object> toJson() => {'id': id, 'name': name, 'apps': packages};
}

/// Reine Logik für App-Ordner (ohne Android, gut testbar). Eine App liegt in höchstens einem Ordner.
abstract final class AppFolders {
  static const maxNameLength = 24;

  static List<AppFolder> parse(String raw) {
    if (raw.trim().isEmpty) return const [];
    try {
      final v = jsonDecode(raw);
      if (v is! List) return const [];
      final out = <AppFolder>[];
      final used = <String>{};
      for (final e in v) {
        if (e is! Map) continue;
        final id = e['id'];
        final name = e['name'];
        final apps = e['apps'];
        if (id is! String || id.isEmpty || name is! String || apps is! List) continue;
        if (out.any((f) => f.id == id)) continue;
        final pk = <String>[for (final a in apps) if (a is String && a.isNotEmpty && used.add(a)) a];
        out.add(AppFolder(id: id, name: cleanName(name), packages: pk));
      }
      return out;
    } on FormatException {
      return const [];
    }
  }

  static String encode(List<AppFolder> folders) => jsonEncode([for (final f in folders) f.toJson()]);

  static String cleanName(String name) {
    final n = name.trim();
    if (n.isEmpty) return 'Ordner';
    return n.length > maxNameLength ? n.substring(0, maxNameLength) : n;
  }

  static AppFolder? folderOf(List<AppFolder> folders, String package) {
    for (final f in folders) {
      if (f.packages.contains(package)) return f;
    }
    return null;
  }

  /// Alle Pakete, die in einem Ordner liegen (im Hauptraster ausgeblendet).
  static Set<String> hidden(List<AppFolder> folders) => {for (final f in folders) ...f.packages};

  /// Neuer Ordner mit einer App. Die App wird zuerst aus ihrem bisherigen Ordner genommen.
  static List<AppFolder> create(List<AppFolder> folders, String name, String package, {required String id}) =>
      [...removeApp(folders, package), AppFolder(id: id, name: cleanName(name), packages: [package])];

  /// App in einen vorhandenen Ordner legen (aus einem anderen Ordner wird sie verschoben).
  static List<AppFolder> addApp(List<AppFolder> folders, String folderId, String package) {
    final base = removeApp(folders, package, dropEmpty: false);
    return dropEmpty([for (final f in base) f.id == folderId ? f.copyWith(packages: [...f.packages, package]) : f]);
  }

  /// App aus ihrem Ordner nehmen; leere Ordner verschwinden.
  static List<AppFolder> removeApp(List<AppFolder> folders, String package, {bool dropEmpty = true}) {
    final out = [for (final f in folders) f.packages.contains(package) ? f.copyWith(packages: [for (final p in f.packages) if (p != package) p]) : f];
    return dropEmpty ? AppFolders.dropEmpty(out) : out;
  }

  static List<AppFolder> rename(List<AppFolder> folders, String folderId, String name) =>
      [for (final f in folders) f.id == folderId ? f.copyWith(name: cleanName(name)) : f];

  /// Ordner auflösen: die Apps erscheinen wieder im Hauptraster, nichts geht verloren.
  static List<AppFolder> delete(List<AppFolder> folders, String folderId) => [for (final f in folders) if (f.id != folderId) f];

  static List<AppFolder> dropEmpty(List<AppFolder> folders) => [for (final f in folders) if (f.packages.isNotEmpty) f];

  /// Apps eines Ordners in gespeicherter Reihenfolge, nur installierte (je Paket die private vor der Arbeits-App).
  static List<LauncherApp> appsOf(AppFolder f, List<LauncherApp> apps) {
    final out = <LauncherApp>[];
    for (final p in f.packages) {
      final m = apps.where((a) => a.package == p).toList()..sort((a, b) => (a.work ? 1 : 0).compareTo(b.work ? 1 : 0));
      if (m.isNotEmpty) out.add(m.first);
    }
    return out;
  }

  static String newId(List<AppFolder> folders) {
    var n = folders.length + 1;
    while (folders.any((f) => f.id == 'f$n')) {
      n++;
    }
    return 'f$n';
  }
}
