import 'dart:io';

import 'package:path_provider/path_provider.dart';

/// Wo die lokalen Suchindizes (Ablage, Mailtext) liegen: im internen App-Speicher oder, nach Wunsch, auf der SD-Karte.
/// Die Indizes sind verschlüsselt; die SD-Karte bekommt also nie lesbaren Text.
/// Android erlaubt einer App Dateien auf der SD-Karte nur im eigenen App-Ordner (kein frei gewählter Ordner).
class IndexLocation {
  IndexLocation._();

  static const pointerName = 'index-location.txt';
  static const fileNames = ['ablage_search.fai', 'mailtext.fai'];

  /// Für Tests: feste Ordner statt der Android-Verzeichnisse.
  static Directory? testInternal;
  static Directory? testSd;

  static Future<Directory> internal() async => testInternal ?? await getApplicationSupportDirectory();

  /// Ordner der SD-Karte für Indizes oder `null`, wenn keine eingelegt ist.
  static Future<Directory?> sd() async {
    if (testSd != null) return testSd;
    if (!Platform.isAndroid) return null;
    try {
      final dirs = await getExternalStorageDirectories();
      if (dirs != null && dirs.length > 1) return Directory('${dirs[1].path}/search-index');
    } on Object {
      // keine SD-Karte
    }
    return null;
  }

  /// Aktueller Ordner der Indizes. Ist die SD-Karte vorgemerkt, aber nicht da, bleibt es beim internen Speicher.
  static Future<Directory> dir() async {
    final base = await internal();
    final p = File('${base.path}/$pointerName');
    try {
      if (await p.exists()) {
        final path = (await p.readAsString()).trim();
        if (path.isNotEmpty) {
          final d = Directory(path);
          final sdDir = await sd();
          if (sdDir != null && sdDir.path == d.path) {
            await d.create(recursive: true);
            return d;
          }
        }
      }
    } on Object {
      // Zeiger unlesbar: intern weiterarbeiten
    }
    return base;
  }

  static Future<bool> onSd() async => (await dir()).path != (await internal()).path;

  static Future<int> bytes() async {
    final d = await dir();
    var n = 0;
    for (final name in fileNames) {
      final f = File('${d.path}/$name');
      if (await f.exists()) n += await f.length();
    }
    return n;
  }

  /// Verschiebt die Indizes. Erst kopieren und die Größe prüfen, dann den Zeiger umstellen, dann die alten Dateien löschen.
  /// Bei jedem Fehler bleibt alles am alten Ort. Gibt `null` bei Erfolg zurück, sonst den Grund.
  static Future<String?> moveTo({required bool sdCard}) async {
    final from = await dir();
    final Directory to;
    if (sdCard) {
      final s = await sd();
      if (s == null) return 'Keine SD-Karte gefunden.';
      to = s;
    } else {
      to = await internal();
    }
    if (from.path == to.path) return null;
    final copied = <File>[];
    try {
      await to.create(recursive: true);
      for (final name in fileNames) {
        final src = File('${from.path}/$name');
        if (!await src.exists()) continue;
        final dst = File('${to.path}/$name');
        await src.copy(dst.path);
        if (await dst.length() != await src.length()) throw const FileSystemException('Kopie ist unvollständig');
        copied.add(dst);
      }
      final base = await internal();
      final p = File('${base.path}/$pointerName');
      final tmp = File('${p.path}.tmp');
      await tmp.writeAsString(sdCard ? to.path : '', flush: true);
      await tmp.rename(p.path);
    } on Object catch (e) {
      for (final f in copied) {
        try {
          await f.delete();
        } on Object {
          // egal
        }
      }
      return '$e';
    }
    for (final name in fileNames) {
      try {
        final src = File('${from.path}/$name');
        if (await src.exists()) await src.delete();
      } on Object {
        // Die Kopie gilt; ein Rest am alten Ort stört nicht.
      }
    }
    return null;
  }
}
