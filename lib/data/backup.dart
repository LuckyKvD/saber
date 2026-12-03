import 'dart:io';

import 'package:archive/archive_io.dart';
import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';
import 'package:saber/data/file_manager/file_manager.dart';

/// Feder-Sicherung: packt alle Notizen, Tagebuch, Bilder und Vorschauen in
/// eine ZIP-Datei. Lokal verschlüsselte Notizen bleiben darin verschlüsselt,
/// weil die Dateien unverändert so abgelegt werden, wie sie auf dem Gerät
/// liegen.
abstract class Backup {
  static const keepLocal = 3;

  static Future<Directory> _backupDir() async {
    final base = await getApplicationSupportDirectory();
    final dir = Directory('${base.path}/Sicherungen');
    if (!dir.existsSync()) dir.createSync(recursive: true);
    return dir;
  }

  static String _two(int n) => n.toString().padLeft(2, '0');

  /// Erstellt die Sicherung lokal (außerhalb des Sync-Ordners) und gibt die
  /// Datei zurück. Es bleiben die letzten [keepLocal] Sicherungen erhalten.
  ///
  /// Mit [lastDays] enthält die Sicherung nur Notizen, die in den letzten
  /// [lastDays] Tagen geändert wurden (samt Vorschau und Anhängen), dazu kürzlich
  /// geänderte Einzeldateien wie Tagebuch-Orte. Solche Sicherungen heißen
  /// `feder-woche-…` und werden getrennt von den vollen Sicherungen aufbewahrt.
  static Future<File> create({int? lastDays}) async {
    final dir = await _backupDir();
    final now = DateTime.now();
    final prefix = lastDays == null ? 'feder-sicherung' : 'feder-woche';
    final cutoff = lastDays == null
        ? 0
        : now.subtract(Duration(days: lastDays)).millisecondsSinceEpoch;
    final name =
        '$prefix-${now.year}-${_two(now.month)}-${_two(now.day)}_'
        '${_two(now.hour)}${_two(now.minute)}.zip';
    final target = '${dir.path}/$name';
    final source = FileManager.documentsDirectory;

    final count = await compute(_zip, [source, target, '$cutoff']);
    if (count == 0) {
      File(target).deleteSync();
      throw StateError(
        lastDays == null
            ? 'Keine Dateien zum Sichern gefunden.'
            : 'Keine Dateien aus den letzten $lastDays Tagen gefunden.',
      );
    }

    final old =
        dir
            .listSync()
            .whereType<File>()
            .where((f) => f.path.endsWith('.zip') && f.uri.pathSegments.last.startsWith(prefix))
            .toList()
          ..sort((a, b) => b.path.compareTo(a.path));
    for (final f in old.skip(keepLocal)) {
      try {
        f.deleteSync();
      } catch (_) {}
    }
    return File(target);
  }

  static Future<int> _zip(List<String> args) async => zipFiles(args[0], args[1], int.parse(args[2]));

  /// Gehört eine Datei zu einer Notiz (`x.sbn2`, `x.sbn2.p`, `x.sbn2.3`)? Dann ist der
  /// Rückgabewert der Pfad der Notiz, sonst der Pfad der Datei selbst.
  static String familyOf(String path) {
    var p = path;
    // Anhänge (.N) und Vorschau (.p) hängen an der Notiz.
    final m = RegExp(r'^(.*\.sb[a-z0-9]*)\.(?:p|\d+)$').firstMatch(p);
    if (m != null) p = m.group(1)!;
    return p;
  }

  /// Packt Dateien aus [sourceDir] in [target]. [cutoffMs] > 0: nur Notizfamilien, von
  /// denen mindestens eine Datei seit diesem Zeitpunkt geändert wurde. Gibt die Anzahl zurück.
  @visibleForTesting
  static Future<int> zipFiles(String sourceDir, String target, int cutoffMs) async {
    final source = Directory(sourceDir);
    final files = [
      for (final e in source.listSync(recursive: true, followLinks: false))
        if (e is File && !e.path.endsWith('.feder-tmp')) e,
    ];
    final fresh = <String>{};
    if (cutoffMs > 0) {
      for (final f in files) {
        if (f.lastModifiedSync().millisecondsSinceEpoch >= cutoffMs) {
          fresh.add(familyOf(f.path));
        }
      }
    }
    final encoder = ZipFileEncoder()..create(target);
    var count = 0;
    for (final entity in files) {
      if (cutoffMs > 0 && !fresh.contains(familyOf(entity.path))) continue;
      final relative = entity.path
          .substring(source.path.length)
          .replaceAll('\\', '/')
          .replaceFirst(RegExp('^/'), '');
      await encoder.addFile(entity, relative);
      count++;
    }
    await encoder.close();
    return count;
  }

  /// Spielt eine Sicherung ein.
  ///
  /// [replaceExisting] = false: nur Dateien, die lokal fehlen.
  /// [replaceExisting] = true: alle Dateien aus der Sicherung; vorhandene
  /// werden überschrieben (vorher wird automatisch eine Sicherung erstellt).
  static Future<({int restored, int skipped})> restore(
    File zipFile, {
    required bool replaceExisting,
  }) async {
    if (replaceExisting) await create();

    final input = InputFileStream(zipFile.path);
    var restored = 0;
    var skipped = 0;
    try {
      final archive = ZipDecoder().decodeStream(input);
      for (final entry in archive) {
        if (!entry.isFile) continue;
        final name = entry.name.replaceAll('\\', '/');
        // Pfad-Tricks ausschließen.
        if (name.startsWith('/') ||
            name.split('/').any((part) => part == '..' || part.isEmpty)) {
          skipped++;
          continue;
        }
        final relative = '/$name';
        if (!replaceExisting && FileManager.getFile(relative).existsSync()) {
          skipped++;
          continue;
        }
        final bytes = entry.content as List<int>;
        await FileManager.restoreRawFile(relative, bytes);
        restored++;
      }
    } finally {
      await input.close();
    }
    return (restored: restored, skipped: skipped);
  }
}
