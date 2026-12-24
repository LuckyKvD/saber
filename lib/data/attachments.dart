import 'dart:io';
import 'dart:typed_data';

import 'package:saber/data/kino/kino_player_service.dart';
import 'package:saber/pages/import/open_special.dart';
import 'package:open_file/open_file.dart';
import 'package:path_provider/path_provider.dart';
import 'package:saber/data/file_manager/file_manager.dart';

/// Feder: Dateien (PDF, Bilder, Word, Excel …), die an Aufgaben oder Termine gehängt werden.
/// Sie liegen als `/Anhänge/<Zeit> - <Name>.fatt` im Feder-Speicher: lokal verschlüsselt,
/// mit dem Nextcloud-Sync verschlüsselt hochgeladen (siehe `LocalCrypto`).
abstract class Attachments {
  static const rootName = 'Anhänge';
  static const root = '/$rootName';
  static const extension = '.fatt';

  /// Obergrenze je Datei: Der Inhalt wird zum Ver- und Entschlüsseln im Speicher gehalten.
  static const maxBytes = 50 * 1024 * 1024;

  static bool isAttachmentPath(String path) => path.startsWith('$root/') && path.endsWith(extension);

  static String _two(int n) => n.toString().padLeft(2, '0');

  static String clean(String s) {
    final c = s.replaceAll(RegExp(r'[\\/:*?"<>|\n\r]'), '_').trim();
    return c.isEmpty ? 'Datei' : c;
  }

  /// `/Anhänge/2026-12-06 14.05.22 - Bericht.pdf.fatt`
  static String pathFor(DateTime t, String name) =>
      '$root/${t.year}-${_two(t.month)}-${_two(t.day)} ${_two(t.hour)}.${_two(t.minute)}.${_two(t.second)} - ${clean(name)}$extension';

  static final _nameRe = RegExp(r'^\d{4}-\d{2}-\d{2} \d{2}\.\d{2}\.\d{2} - (.*)\.fatt$');

  /// Ursprünglicher Dateiname (mit Endung) aus dem Speicherpfad.
  static String originalName(String path) {
    final file = path.substring(path.lastIndexOf('/') + 1);
    return _nameRe.firstMatch(file)?.group(1) ?? file;
  }

  /// Legt die Datei verschlüsselt ab und liefert den Speicherpfad.
  static Future<String> add(String name, Uint8List bytes, {DateTime? now}) async {
    if (bytes.length > maxBytes) {
      throw StateError('Die Datei ist größer als ${maxBytes ~/ (1024 * 1024)} MB.');
    }
    final path = pathFor(now ?? DateTime.now(), name);
    await FileManager.writeFile(path, bytes, awaitWrite: true);
    return path;
  }

  static bool exists(String path) => FileManager.getFile(path).existsSync();

  /// Löscht alle entschlüsselten Kopien im Zwischenspeicher (beim App-Start und vor jedem neuen Öffnen),
  /// damit sie nicht liegen bleiben, bis Android den Zwischenspeicher irgendwann leert.
  static Future<void> purgeTemp({Directory? base}) async {
    try {
      final dir = base ?? await getTemporaryDirectory();
      final out = Directory('${dir.path}/anhaenge');
      if (out.existsSync()) await out.delete(recursive: true);
    } on Object {
      // Eine noch geöffnete Datei lässt sich ggf. nicht löschen; der nächste Start versucht es erneut.
    }
  }

  /// Entschlüsselt in den Zwischenspeicher und öffnet mit der passenden App.
  /// Die entschlüsselte Kopie wird beim nächsten Öffnen und beim App-Start gelöscht.
  static Future<String?> open(String path) async {
    final bytes = await FileManager.readFile(path);
    if (bytes == null) return 'Der Anhang liegt nicht auf diesem Gerät (noch nicht synchronisiert?).';
    final ctx = kinoNavigatorKey.currentContext;
    if (ctx != null && ctx.mounted && SpecialFiles.handles(originalName(path))) {
      await SpecialFiles.open(ctx, originalName(path), bytes);
      return null;
    }
    await purgeTemp();
    final dir = await getTemporaryDirectory();
    final out = Directory('${dir.path}/anhaenge');
    await out.create(recursive: true);
    final f = File('${out.path}/${clean(originalName(path))}');
    await f.writeAsBytes(bytes, flush: true);
    final r = await OpenFile.open(f.path);
    return r.type == ResultType.done ? null : (r.message.isEmpty ? 'Keine App zum Öffnen gefunden.' : r.message);
  }
}
