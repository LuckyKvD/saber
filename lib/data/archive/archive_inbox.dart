import 'dart:io';

import 'package:flutter/foundation.dart';

/// Von außen geteilte PDFs, die noch ins Archiv sollen. Sie liegen als
/// Zwischenkopie im Cache, bis der Import sie übernommen hat.
abstract class ArchiveInbox {
  static final files = ValueNotifier<List<String>>(const []);

  /// Wie viele Archiv-Seiten gerade offen sind.
  static var openPages = 0;

  static void add(String path) {
    if (!files.value.contains(path)) files.value = [...files.value, path];
  }

  /// Nach dem Import: aus der Liste nehmen und die Zwischenkopie löschen.
  /// Dateien außerhalb des Cache bleiben unangetastet.
  static void done(Iterable<String> paths) {
    for (final p in paths) {
      if (!p.contains('/cache/')) continue;
      try {
        final f = File(p);
        if (f.existsSync()) f.deleteSync();
      } on FileSystemException {
        // Der Cache wird auch so irgendwann geleert.
      }
    }
    files.value = [for (final p in files.value) if (!paths.contains(p)) p];
  }
}
