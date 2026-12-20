import 'dart:io';

import 'package:saber/data/ablage/ablage_browse.dart';
import 'package:saber/data/ablage/ablage_import.dart';
import 'package:saber/data/ablage/ablage_store.dart';

/// Einzelne Dateien in die Ablage legen: „Dateien hinzufügen“ und „Teilen mit Feder“ (Ordner „Eingang“).
abstract class AblageShare {
  /// Legt [paths] (gewöhnliche Dateien auf diesem Gerät) in [folder] der Ablage ab. Jede Datei wird verschlüsselt,
  /// zurückgelesen und geprüft. Heißt im Ordner schon eine Datei so, bekommt die neue „name (2).ext“ – nichts wird überschrieben.
  /// Quelldateien werden nie verändert; mit [deleteTemp] werden Kopien im Zwischenspeicher nach dem Ablegen entfernt.
  static Future<ImportReport> addFiles(
    AblageStore store,
    List<String> paths, {
    required String folder,
    required List<AblageDoc> existing,
    bool Function(String path)? deleteTemp,
    void Function(int index, int total, String path, int done, int size)? onProgress,
    bool Function()? cancelled,
  }) async {
    final taken = <String>[for (final d in existing) if (d.folder == folder) d.name];
    final items = <ImportCandidate>[];
    for (final path in paths) {
      final f = File(path);
      if (!f.existsSync()) continue;
      final raw = path.split(RegExp(r'[\\/]')).last;
      final clean = AblageBrowse.cleanFileName(raw) ?? 'Datei';
      final name = AblageBrowse.uniqueName(taken, clean);
      taken.add(name);
      items.add(
        ImportCandidate(
          rel: AblageBrowse.join(folder, name),
          size: f.lengthSync(),
          modified: f.lastModifiedSync().millisecondsSinceEpoch,
          open: () => FileSource(f),
          deleteSource: () async {
            if (deleteTemp?.call(path) ?? false) {
              try {
                f.deleteSync();
              } on Object {
                // Zwischenkopie bleibt höchstens liegen
              }
            }
          },
        ),
      );
    }
    // Schon vorhandene Dateien wurden oben umbenannt; die Überspringen-Regel des Imports soll hier nie greifen.
    final report = await AblageImporter(store).run(items, existing: const [], onProgress: onProgress, cancelled: cancelled);
    for (final e in report.entries) {
      if (e.status == ImportStatus.ok) await e.candidate?.deleteSource();
    }
    return report;
  }

  /// Dateien, die Feder schon selbst öffnet (Notizen, PDF-Fluss): alles andere gehört in den Eingang.
  static bool isHandledElsewhere(String path) {
    final e = AblageBrowse.extOf(path.split(RegExp(r'[\\/]')).last);
    // Ohne Endung behandelt Feder die Datei wie bisher als Notiz.
    return e.isEmpty || e == 'sbn' || e == 'sbn2' || e == 'sba' || e == 'fba' || e == 'pdf';
  }
}
