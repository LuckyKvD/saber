import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/components/canvas/paper_image_layer.dart';
import 'package:saber/data/editor/editor_core_info.dart';
import 'package:saber/data/flavor_config.dart';
import 'package:saber/data/image_library.dart';
import 'package:saber/data/prefs.dart';

class _EmptyStore implements ImageStore {
  @override
  Future<List<String>> list() async => [];

  @override
  Future<Uint8List?> read(String file) async => null;

  @override
  Future<void> write(String file, Uint8List bytes) async {}

  @override
  Future<void> delete(String file) async {}
}

void main() {
  setUpAll(FlavorConfig.setupFromEnvironment);

  test('Ohne Papierbild bleiben die Schlüssel pi/po aus der Datei (alte Fassung identisch)', () {
    final info = EditorCoreInfo(filePath: '/x.sbn2');
    final (json, _) = info.toJson();
    expect(json.containsKey('pi'), isFalse);
    expect(json.containsKey('po'), isFalse);
    expect(info.paperImage, 0);
  });

  test('Papierbild und Stärke überstehen Speichern, Laden und copyWith', () {
    final info = EditorCoreInfo(filePath: '/x.sbn2')
      ..paperImage = 4711
      ..paperOpacity = 0.3;
    final (json, _) = info.toJson();
    expect(json['pi'], 4711);
    expect(json['po'], 0.3);
    final back = EditorCoreInfo.fromJson(json, filePath: '/x.sbn2', onlyFirstPage: false);
    expect(back.paperImage, 4711);
    expect(back.paperOpacity, 0.3);
    final copy = back.copyWith(lineHeight: 40);
    expect(copy.paperImage, 4711);
    expect(copy.paperOpacity, 0.3);
  });

  test('Alte Dateien ohne Papierbild laden mit Standardwerten; Stärke wird begrenzt', () {
    final (json, _) = EditorCoreInfo(filePath: '/x.sbn2').toJson();
    final old = EditorCoreInfo.fromJson(json, filePath: '/x.sbn2', onlyFirstPage: false);
    expect(old.paperImage, 0);
    expect(old.paperOpacity, EditorCoreInfo.defaultPaperOpacity);
    json['pi'] = 7;
    json['po'] = 5.0;
    final big = EditorCoreInfo.fromJson(json, filePath: '/x.sbn2', onlyFirstPage: false);
    expect(big.paperOpacity, 1.0);
    json['po'] = 0.0;
    final small = EditorCoreInfo.fromJson(json, filePath: '/x.sbn2', onlyFirstPage: false);
    expect(small.paperOpacity, 0.03);
  });

  testWidgets('Papierbild-Ebene zeichnet ohne Fehler, auch wenn das Bild fehlt', (t) async {
    ImageLibrary.instance.useStore(_EmptyStore());
    await t.pumpWidget(const MaterialApp(home: Scaffold(body: SizedBox(width: 200, height: 300, child: PaperImageLayer(imageId: 5, opacity: 0.2)))));
    await t.pump();
    expect(find.byType(PaperImageLayer), findsOneWidget);
    expect(t.takeException(), isNull);
  });

  test('Tagebuch nutzt das gemeinsame Papierbild aus den Einstellungen', () {
    final diary = EditorCoreInfo(filePath: '/Tagebuch/2026/12/2026-12-15');
    final note = EditorCoreInfo(filePath: '/x.sbn2')..paperImage = 7;
    stows.diaryPaperImage.value = 42;
    stows.diaryPaperOpacity.value = 0.3;
    expect(diary.effectivePaperImage, 42);
    expect(diary.effectivePaperOpacity, 0.3);
    expect(diary.paperImage, 0); // wird nicht in die Datei geschrieben
    expect(note.effectivePaperImage, 7);
    stows.diaryPaperImage.value = 0;
    expect(diary.effectivePaperImage, 0);
  });
}
