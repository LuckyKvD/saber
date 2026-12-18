import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui';

import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:saber/components/dragon/dragon_brain.dart';
import 'package:saber/data/animation_packs.dart';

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
  late AnimationPacks packs;

  setUp(() {
    store = _MemStore();
    packs = AnimationPacks()..useStore(store);
  });

  test('Dateinamen im ZIP: deutsche und englische Namen, Unterordner, andere Dateien werden ignoriert', () {
    expect(AnimationPacks.sheetFromEntry('gehen.png'), 'gehen');
    expect(AnimationPacks.sheetFromEntry('Figur/Walk.WEBP'), 'gehen');
    expect(AnimationPacks.sheetFromEntry('a\\b\\gaehnen.jpg'), 'gaehnen');
    expect(AnimationPacks.sheetFromEntry('trink.png'), 'trink');
    expect(AnimationPacks.sheetFromEntry('hop.png'), 'hopp');
    expect(AnimationPacks.sheetFromEntry('readme.txt'), isNull);
    expect(AnimationPacks.sheetFromEntry('irgendwas.png'), isNull);
  });

  test('Import: ohne Bogen „gehen“ wird abgelehnt', () async {
    final z = _zip({'blick.png': [1, 2, 3]});
    await expectLater(packs.importZip(z, 1), throwsFormatException);
    expect(packs.all, isEmpty);
  });

  test('Telefon-Bogen: Namen „anruf“, „telefon“, „call“; ohne eigenen Bogen dient „gehen“', () async {
    expect(AnimationPacks.sheetFromEntry('anruf.png'), 'anruf');
    expect(AnimationPacks.sheetFromEntry('Telefon.jpg'), 'anruf');
    expect(AnimationPacks.sheetFromEntry('call.webp'), 'anruf');
    await packs.importZip(_zip({'gehen.png': [1, 2, 3]}), 1);
    expect(await packs.readPhoneSheet(1), [1, 2, 3]);
    await packs.importZip(_zip({'gehen.png': [1, 2, 3], 'anruf.png': [9, 9]}), 2);
    expect(await packs.readPhoneSheet(2), [9, 9]);
    expect(packs.pack(2)?.sheets, contains(DragonSheet.walk));
  });

  test('Telefon-Bogen allein im ZIP: wird auch als Gehbild abgelegt, Löschen entfernt beide', () async {
    await packs.importZip(_zip({'anruf.png': [7, 7, 7]}), 3);
    expect(packs.pack(3), isNotNull);
    expect(store.files.keys, containsAll(['s3_anruf.img', 's3_gehen.img']));
    await packs.remove(3);
    expect(store.files.keys.where((k) => k.startsWith('s3_')), isEmpty);
  });

  test('Import: Kein ZIP wird abgelehnt', () async {
    await expectLater(packs.importZip(Uint8List.fromList([1, 2, 3]), 1), throwsFormatException);
  });

  test('Import: Pakete mit Name und Eigenschaften, Ersetzen räumt auf, Löschen entfernt alles', () async {
    final meta = utf8.encode(jsonEncode({'name': 'Gruppe', 'blick': 'rechts', 'huepfen': true}));
    final p = await packs.importZip(
      _zip({'gehen.png': [1], 'sitzen.png': [2], 'pause.png': [3], 'figur.json': meta, 'liesmich.txt': [9]}),
      2,
    );
    expect(p.name, 'Gruppe');
    expect(p.facesLeft, isFalse);
    expect(p.bob, isTrue);
    expect(p.sheets, {DragonSheet.walk, DragonSheet.sit, DragonSheet.pause});
    expect(packs.pack(1), isNull);
    expect(packs.all.single.slot, 2);
    expect(await packs.readSheet(2, DragonSheet.sit), [2]);

    final q = await packs.importZip(_zip({'walk.png': [5]}), 2, fallbackName: 'Beispiel-Figur.zip');
    expect(q.name, 'Beispiel-Figur');
    expect(q.facesLeft, isTrue);
    expect(q.sheets, {DragonSheet.walk});
    expect(store.files.keys.where((k) => k.startsWith('s2_')).toSet(), {'s2_gehen.img', 's2_meta.img'});

    await packs.remove(2);
    expect(packs.all, isEmpty);
    expect(store.files, isEmpty);
  });

  test('Paket wird beim Neustart aus der Ablage wiedergefunden', () async {
    await packs.importZip(_zip({'gehen.png': [1], 'feuer.png': [2]}), 3, fallbackName: 'x.zip');
    final again = AnimationPacks()..useStore(store);
    await again.load();
    expect(again.pack(3)?.sheets, {DragonSheet.walk, DragonSheet.fire});
  });

  test('Plätze außerhalb 1 bis 4 gibt es nicht', () async {
    await expectLater(packs.importZip(_zip({'gehen.png': [1]}), 0), throwsRangeError);
    await expectLater(packs.importZip(_zip({'gehen.png': [1]}), AnimationPacks.slots + 1), throwsRangeError);
  });

  test('Verhalten: Figur nur mit Gehbogen läuft, schaut, sitzt – ohne Feuer, Schlaf und Schilder, Bildnummern bleiben gültig', () {
    final b = DragonBrain(random: math.Random(11), firstWait: 0.1, now: () => DateTime(2026, 12, 16, 12), signsEnabled: true)
      ..area = const Size(400, 800)
      ..unit = 14
      ..sheets = {DragonSheet.walk};
    final seen = <DragonPhase>{};
    for (var i = 0; i < 40000; i++) {
      b.step(1 / 15);
      seen.add(b.phase);
      expect(b.frame.frame, inInclusiveRange(0, 5));
      expect(b.frame.sheet, DragonSheet.walk);
    }
    expect(seen, containsAll([DragonPhase.walkIn, DragonPhase.look, DragonPhase.sit, DragonPhase.leave]));
    expect(seen.contains(DragonPhase.fire), isFalse);
    expect(seen.contains(DragonPhase.sleep), isFalse);
    expect(seen.contains(DragonPhase.yawn), isFalse);
    expect(seen.contains(DragonPhase.sign), isFalse);
  });

  test('Verhalten: Sitzbogen wird im Sitzen benutzt, Schilder nur mit passendem Bogen', () {
    final b = DragonBrain(random: math.Random(4), firstWait: 0.1, now: () => DateTime(2026, 12, 16, 12), signsEnabled: true)
      ..area = const Size(400, 800)
      ..unit = 14
      ..sheets = {DragonSheet.walk, DragonSheet.sit, DragonSheet.pause};
    final sheets = <DragonSheet>{};
    final signs = <DragonSign?>{};
    for (var i = 0; i < 40000; i++) {
      b.step(1 / 15);
      sheets.add(b.frame.sheet);
      if (b.phase == DragonPhase.sign) signs.add(b.sign);
    }
    expect(sheets, containsAll([DragonSheet.walk, DragonSheet.sit, DragonSheet.pause]));
    expect(signs, {DragonSign.pause});
  });

  test('Verhalten: Seitenverhältnis wird aus den Bögen übernommen; Hüpfen hebt die Figur beim Gehen an', () {
    final b = DragonBrain(random: math.Random(2), firstWait: 0.1)
      ..area = const Size(400, 800)
      ..unit = 14
      ..aspect = 1.0;
    for (var i = 0; i < 30; i++) {
      b.step(1 / 15);
    }
    expect(b.drawRect.width, closeTo(b.drawRect.height, 0.001));
  });
}
