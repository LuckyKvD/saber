import 'dart:typed_data';

import 'package:saber/data/ablage/ablage_feder.dart';
import 'package:saber/data/file_manager/file_manager.dart';

/// [FederFiles] auf dem Dateimanager von Feder (lokal verschlüsselt, Nextcloud-Abgleich wie bei allen Feder-Dateien).
class FileManagerFederFiles implements FederFiles {
  const FileManagerFederFiles();

  @override
  Future<Uint8List?> read(String path) => FileManager.readFile(path);

  @override
  Future<void> write(String path, Uint8List bytes) => FileManager.writeFile(path, bytes, awaitWrite: true);

  @override
  Future<void> delete(String path) async {
    await FileManager.deleteFile(path);
  }

  @override
  bool exists(String path) => FileManager.doesFileExist(path);
}
