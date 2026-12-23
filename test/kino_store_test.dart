import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:saber/data/kino/kino_library.dart';

void main() {
  late Directory dir;
  late File file;

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('kino');
    file = File('${dir.path}/library.json');
  });
  tearDown(() => dir.delete(recursive: true));

  test('Schreiben hält den alten Stand als Sicherung', () async {
    await KinoLibrary.writeLibraryFile(file, '{"rootUri":"a"}');
    await KinoLibrary.writeLibraryFile(file, '{"rootUri":"b"}');
    expect((await KinoLibrary.readLibraryFile(file))!['rootUri'], 'b');
    expect(await File('${file.path}.bak').readAsString(), '{"rootUri":"a"}');
  });

  test('Reste hinter dem Stand werden abgeschnitten, die Datei bleibt aufgehoben', () async {
    await file.writeAsString(r'{"rootUri":"a","x":{"t":"}\" {"}}"favs":[]}');
    expect((await KinoLibrary.readLibraryFile(file))!['rootUri'], 'a');
    expect(File('${file.path}.defekt').existsSync(), isTrue);
  });

  test('Abgeschnittene oder leere Datei: die Sicherung gilt', () async {
    await File('${file.path}.bak').writeAsString('{"rootUri":"alt"}');
    await file.writeAsString('{"rootUri":"ne');
    expect((await KinoLibrary.readLibraryFile(file))!['rootUri'], 'alt');
    await file.writeAsString('');
    expect((await KinoLibrary.readLibraryFile(file))!['rootUri'], 'alt');
  });
}
