import 'dart:convert';
import 'dart:isolate';
import 'dart:io';

import 'package:saber/data/file_manager/file_manager.dart';
import 'package:saber/data/pptx/pptx_model.dart';
import 'package:saber/data/pptx/pres_codec.dart';

/// Feder-Präsentationen: `/Präsentationen/…/Name.fpres`. Verschlüsselung,
/// Nextcloud-Sync und Sicherung laufen wie bei allen anderen Dateien.
abstract class Presentations {
  static const rootName = 'Präsentationen';
  static const root = '/$rootName';
  static const extension = '.fpres';

  /// Vorlagen liegen im Präsentationsbereich: verschlüsselt und im Abgleich.
  static const templatesDir = '$root/Vorlagen';

  static List<String> templates() {
    final d = Directory('${FileManager.documentsDirectory}$templatesDir');
    if (!d.existsSync()) return const [];
    return [
      for (final e in d.listSync(followLinks: false))
        if (e is File && e.path.endsWith(extension)) e.path.substring(e.path.lastIndexOf(Platform.pathSeparator) + 1, e.path.length - extension.length),
    ]..sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
  }

  /// Nie eine vorhandene Vorlage überschreiben.
  static String freeTemplatePath(String name) {
    var path = '$templatesDir/$name';
    for (var n = 2; FileManager.doesFileExist('$path$extension'); n++) {
      path = '$templatesDir/$name $n';
    }
    return path;
  }

  static Future<void> deleteTemplate(String name) => FileManager.deleteFile('$templatesDir/$name$extension');

  static const _heavy = 256 * 1024;

  static int _pictureBytes(PptxDeck deck) => [...deck.slides, ?deck.master].fold(
    0,
    (n, s) => n + (s.backgroundImage?.length ?? 0) + s.shapes.fold(0, (m, o) => m + (o.image?.length ?? 0)),
  );

  static Future<PptxDeck> load(String path) async {
    if (!FileManager.doesFileExist('$path$extension')) return PresCodec.blank();
    final bytes = await FileManager.readBytes(FileManager.getFile('$path$extension'));
    if (bytes.isEmpty) return PresCodec.blank();
    // Große Dateien (Bilder) nebenher umwandeln, damit die Oberfläche nicht stockt.
    if (bytes.length > _heavy) return Isolate.run(() => PresCodec.decode(utf8.decode(bytes)));
    return PresCodec.decode(utf8.decode(bytes));
  }

  static Future<void> save(String path, PptxDeck deck) async {
    final bytes = _pictureBytes(deck) > _heavy ? await Isolate.run(() => utf8.encode(PresCodec.encode(deck))) : utf8.encode(PresCodec.encode(deck));
    await FileManager.writeFile('$path$extension', bytes, awaitWrite: true);
  }
}
