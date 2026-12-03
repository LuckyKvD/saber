import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:saber/data/backup.dart';
import 'package:archive/archive_io.dart';

void main() {
  test('Notizfamilie: Hauptdatei, Vorschau und Anhänge gehören zusammen', () {
    expect(Backup.familyOf('/a/b.sbn2'), '/a/b.sbn2');
    expect(Backup.familyOf('/a/b.sbn2.p'), '/a/b.sbn2');
    expect(Backup.familyOf('/a/b.sbn2.12'), '/a/b.sbn2');
    expect(Backup.familyOf('/a/b.ort'), '/a/b.ort');
  });

  test('Sicherung der letzten Tage nimmt Notizen samt älteren Anhängen mit', () async {
    final root = Directory.systemTemp.createTempSync('feder_week');
    addTearDown(() => root.deleteSync(recursive: true));
    final now = DateTime.now();
    final old = now.subtract(const Duration(days: 30));
    void put(String name, DateTime when) {
      final f = File('${root.path}/$name')..createSync(recursive: true);
      f.writeAsStringSync(name);
      f.setLastModifiedSync(when);
    }

    put('neu.sbn2', now);
    put('neu.sbn2.p', old); // Vorschau alt, Notiz neu -> trotzdem dabei
    put('neu.sbn2.0', old); // Anhang alt -> dabei
    put('alt.sbn2', old);
    put('alt.sbn2.p', old);
    put('Tagebuch/2026/12/2026-12-02.ort', now);
    put('Tagebuch/2026/11/2026-11-01.ort', old);

    final zip = '${root.path}/x.zip.out';
    final n = await Backup.zipFiles(root.path, zip, now.subtract(const Duration(days: 7)).millisecondsSinceEpoch);
    final names = ZipDecoder().decodeBytes(File(zip).readAsBytesSync()).files.map((f) => f.name).toSet();
    expect(n, 4);
    expect(names, {'neu.sbn2', 'neu.sbn2.p', 'neu.sbn2.0', 'Tagebuch/2026/12/2026-12-02.ort'});
  });
}
