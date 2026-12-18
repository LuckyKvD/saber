import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:saber/data/animation_packs.dart' show PackStore;
import 'package:saber/data/phone_figure.dart';

class _MemStore implements PackStore {
  final files = <String, Uint8List>{};
  @override
  Future<List<String>> list() async => files.keys.toList();
  @override
  Future<Uint8List?> read(String file) async => files[file];
  @override
  Future<void> write(String file, Uint8List bytes) async => files[file] = bytes;
  @override
  Future<void> delete(String file) async => files.remove(file);
}

Uint8List _zip(Map<String, List<int>> entries) {
  final a = Archive();
  for (final e in entries.entries) {
    a.addFile(ArchiveFile(e.key, e.value.length, e.value));
  }
  return Uint8List.fromList(ZipEncoder().encode(a));
}

void main() {
  late _MemStore store;
  late PhoneFigure figure;

  setUp(() {
    store = _MemStore();
    figure = PhoneFigure()..useStore(store);
  });

  test('Dateinamen: anruf/telefon/call und szene/scene, Unterordner, anderes wird ignoriert', () {
    expect(PhoneFigure.sheetFromEntry('anruf.png'), 'anruf');
    expect(PhoneFigure.sheetFromEntry('Ordner/Telefon.JPG'), 'anruf');
    expect(PhoneFigure.sheetFromEntry('call.webp'), 'anruf');
    expect(PhoneFigure.sheetFromEntry('szene.png'), 'szene');
    expect(PhoneFigure.sheetFromEntry('a\\b\\scene.jpeg'), 'szene');
    expect(PhoneFigure.sheetFromEntry('gehen.png'), isNull);
    expect(PhoneFigure.sheetFromEntry('readme.txt'), isNull);
  });

  test('Import: ohne Bogen „anruf“ wird abgelehnt, kein ZIP ebenso', () async {
    await expectLater(figure.importZip(_zip({'szene.png': [1, 2]})), throwsFormatException);
    await expectLater(figure.importZip(Uint8List.fromList([1, 2, 3])), throwsFormatException);
    expect(figure.ready, isFalse);
  });

  test('Import: beide Bögen, Ersetzen räumt auf, Löschen entfernt alles; unabhängig von Animationsfiguren', () async {
    await figure.importZip(_zip({'anruf.png': [1, 1], 'szene.png': [2, 2]}));
    expect(figure.ready, isTrue);
    expect(figure.sheets, {'anruf', 'szene'});
    expect(store.files.keys, containsAll(['anruf.img', 'szene.img']));
    await figure.importZip(_zip({'anruf.png': [3]}));
    expect(figure.sheets, {'anruf'});
    expect(store.files.keys.toSet(), {'anruf.img'});
    await figure.remove();
    expect(figure.ready, isFalse);
    expect(store.files, isEmpty);
  });

  test('Größe: Grenzen und Standard', () {
    expect(PhoneFigure.sizeDefault, inInclusiveRange(PhoneFigure.sizeMin, PhoneFigure.sizeMax));
    expect(PhoneFigure.sizeMin, lessThan(PhoneFigure.sizeMax));
  });
}
