import 'dart:convert';
import 'dart:io';

import 'package:logging/logging.dart';
import 'package:saber/data/file_manager/file_manager.dart';
import 'package:saber/data/sheet/sheet_model.dart';

/// Feder-Tabellen: `/Tabellen/…/Name.ftab`. Verschlüsselung, Nextcloud-Sync
/// und Sicherung laufen wie bei allen anderen Dateien.
abstract class Sheets {
  static final _log = Logger('Sheets');

  static const rootName = 'Tabellen';
  static const root = '/$rootName';
  static const extension = '.ftab';

  static String baseName(String path) => path.substring(path.lastIndexOf('/') + 1);

  /// Ordner und Tabellen (Pfad ohne Endung) direkt in [dir].
  static ({List<String> folders, List<String> files}) list(String dir) {
    final d = Directory('${FileManager.documentsDirectory}$dir');
    final folders = <String>[];
    final files = <String>[];
    if (d.existsSync()) {
      for (final e in d.listSync(followLinks: false)) {
        final name = e.path.substring(e.path.lastIndexOf(Platform.pathSeparator) + 1);
        if (e is Directory) {
          folders.add(name);
        } else if (e is File && name.endsWith(extension)) {
          files.add(name.substring(0, name.length - extension.length));
        }
      }
    }
    int cmp(String a, String b) => a.toLowerCase().compareTo(b.toLowerCase());
    folders.sort(cmp);
    files.sort(cmp);
    return (folders: folders, files: files);
  }

  static bool exists(String path) => FileManager.doesFileExist('$path$extension');

  static Future<Workbook> load(String path) async {
    if (!exists(path)) return Workbook();
    try {
      final bytes = await FileManager.readBytes(FileManager.getFile('$path$extension'));
      if (bytes.isEmpty) return Workbook();
      return Workbook.fromJsonString(utf8.decode(bytes));
    } catch (e, st) {
      _log.severe('Tabelle nicht lesbar: $path', e, st);
      rethrow;
    }
  }

  /// Feder: wird nach jedem Speichern aufgerufen (z. B. um eine geöffnete Originaldatei zu aktualisieren).
  static void Function(String path, Workbook wb)? onSaved;

  static Future<void> save(String path, Workbook wb) async {
    await FileManager.writeFile(
      '$path$extension',
      utf8.encode(wb.toJsonString()),
      awaitWrite: true,
    );
    onSaved?.call(path, wb);
  }

  /// Freier Name in [dir] (hängt bei Bedarf " 2", " 3" … an).
  static String uniquePath(String dir, String name) {
    var path = '$dir/$name';
    var n = 2;
    while (exists(path)) {
      path = '$dir/$name $n';
      n++;
    }
    return path;
  }

  static Future<void> delete(String path) => FileManager.deleteFile('$path$extension');

  static Future<String> move(String oldPath, String newPath) async {
    final moved = await FileManager.moveFile('$oldPath$extension', '$newPath$extension');
    return moved.substring(0, moved.length - extension.length);
  }
}
