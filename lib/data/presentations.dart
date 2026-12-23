import 'dart:convert';

import 'package:saber/data/file_manager/file_manager.dart';
import 'package:saber/data/pptx/pptx_model.dart';
import 'package:saber/data/pptx/pres_codec.dart';

/// Feder-Präsentationen: `/Präsentationen/…/Name.fpres`. Verschlüsselung,
/// Nextcloud-Sync und Sicherung laufen wie bei allen anderen Dateien.
abstract class Presentations {
  static const rootName = 'Präsentationen';
  static const root = '/$rootName';
  static const extension = '.fpres';

  static Future<PptxDeck> load(String path) async {
    if (!FileManager.doesFileExist('$path$extension')) return PresCodec.blank();
    final bytes = await FileManager.readBytes(FileManager.getFile('$path$extension'));
    if (bytes.isEmpty) return PresCodec.blank();
    return PresCodec.decode(utf8.decode(bytes));
  }

  static Future<void> save(String path, PptxDeck deck) async {
    await FileManager.writeFile('$path$extension', utf8.encode(PresCodec.encode(deck)), awaitWrite: true);
  }
}
