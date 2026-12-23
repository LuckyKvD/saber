import 'dart:io';

import 'package:saber/data/ablage/ablage_feder.dart';

/// Reste der früheren Bereiche „Dokumente“ und „Tabellen“.
abstract class OldAreas {
  /// Teilt Dateipfade (wie `/Dokumente/Ordner/Name.fdoc`) auf: `old` kann weg,
  /// `orphans` sind liegen gebliebene Arbeitskopien, zu denen keine Bearbeitung
  /// mehr läuft. Vorlagen und laufende Arbeitskopien gehören zu keinem von beiden.
  static ({List<String> old, List<String> orphans}) split(Iterable<String> paths, Set<String> running) {
    final old = <String>[], orphans = <String>[];
    for (final p in paths) {
      final kind = FederKind.ofName(p);
      if (kind == null || !p.startsWith('/${kind.root}/')) continue;
      final rest = p.substring(kind.root.length + 2);
      if (rest.startsWith('Vorlagen/')) continue;
      if (rest.startsWith('${AblageFeder.workFolder}/')) {
        if (!running.contains(p)) orphans.add(p);
      } else if (kind != FederKind.pres) {
        old.add(p);
      }
    }
    return (old: old..sort(), orphans: orphans..sort());
  }

  /// Alle Dateien der drei Bereiche unterhalb von [documentsDirectory].
  static List<String> files(String documentsDirectory) => [
    for (final kind in FederKind.values)
      if (Directory('$documentsDirectory/${kind.root}').existsSync())
        for (final f in Directory('$documentsDirectory/${kind.root}').listSync(recursive: true, followLinks: false))
          if (f is File && f.path.toLowerCase().endsWith(kind.extension)) f.path.substring(documentsDirectory.length),
  ];
}
