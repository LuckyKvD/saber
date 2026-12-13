import 'dart:typed_data';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:saber/data/file_manager/file_manager.dart';
import 'package:saber/data/flavor_config.dart';
import 'package:saber/data/image_library.dart';

import 'utils/test_mock_channel_handlers.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  BackgroundIsolateBinaryMessenger.ensureInitialized(ServicesBinding.rootIsolateToken!);
  setupMockPathProvider();
  FlavorConfig.setup();
  setUpAll(FileManager.init);

  test('Bilder überleben im echten Dateispeicher: schreiben, auflisten, lesen, umbenennen, löschen', () async {
    final lib = ImageLibrary(store: const FileManagerImageStore());
    final id = await lib.add('Mein Bild', Uint8List.fromList([1, 2, 3, 4]));
    expect(lib.has(id), isTrue);
    // Neu einlesen wie nach einem Neustart oder Abgleich: das Bild muss gelistet werden.
    final fresh = ImageLibrary(store: const FileManagerImageStore());
    await fresh.load();
    expect(fresh.items.map((e) => e.id), contains(id));
    expect(fresh.nameOf(id), 'Mein Bild');
    expect(await const FileManagerImageStore().read('$id Mein Bild.img'), [1, 2, 3, 4]);
    await lib.rename(id, 'Neu');
    await fresh.load(force: true);
    expect(fresh.nameOf(id), 'Neu');
    await lib.remove(id);
    await fresh.load(force: true);
    expect(fresh.has(id), isFalse);
  });
}
