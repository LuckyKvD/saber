import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:saber/data/ablage/ablage_backend.dart';
import 'package:saber/data/ablage/ablage_browse.dart';
import 'package:saber/data/ablage/ablage_import.dart';
import 'package:saber/data/ablage/ablage_open.dart';
import 'package:saber/data/ablage/ablage_share.dart';
import 'package:saber/data/ablage/ablage_store.dart';

Uint8List _key() => Uint8List.fromList([for (var i = 0; i < 32; i++) i * 3 & 255]);
Uint8List _bytes(int n, [int seed = 1]) => Uint8List.fromList([for (var i = 0; i < n; i++) (i * 13 + seed) % 256]);

void main() {
  late Directory tmp;
  late DirBackend backend;
  late AblageStore store;

  setUp(() {
    tmp = Directory.systemTemp.createTempSync('ablage_open');
    backend = DirBackend(Directory('${tmp.path}/Feder-Ablage'));
    store = AblageStore(backend, _key(), useIsolate: false);
  });
  tearDown(() => tmp.deleteSync(recursive: true));

  File src(String name, Uint8List data) {
    final f = File('${tmp.path}/quelle/$name')..createSync(recursive: true);
    f.writeAsBytesSync(data);
    return f;
  }

  group('Öffnen', () {
    test('Entschlüsseln liefert die Originaldatei, Namen mit Sonderzeichen werden entschärft', () async {
      final data = _bytes(2 * 1024 * 1024 + 77);
      final doc = await store.add(name: 'a:b?c.pdf', folder: 'X', source: FileSource(src('o.bin', data)), modified: 1);
      final cache = Directory('${tmp.path}/cache');
      final f = await AblageOpen.materialize(store, doc, cache);
      expect(f.path, startsWith('${cache.path}/${doc.id}/'));
      expect(f.uri.pathSegments.last, 'a_b_c.pdf');
      expect(f.readAsBytesSync(), data);
      // zweites Öffnen nimmt die schon geprüfte Datei
      final again = await AblageOpen.materialize(store, doc, cache);
      expect(again.path, f.path);
    });

    test('Leere Datei geht auch', () async {
      final doc = await store.add(name: 'leer.txt', folder: '', source: FileSource(src('l.bin', Uint8List(0))), modified: 0);
      final f = await AblageOpen.materialize(store, doc, Directory('${tmp.path}/cache'));
      expect(f.lengthSync(), 0);
    });

    test('Falsche Prüfsumme im Meta: Datei wird nicht geöffnet und nichts bleibt liegen', () async {
      final doc = await store.add(name: 'a.bin', folder: '', source: FileSource(src('o.bin', _bytes(5000))), modified: 0);
      final bad = AblageDoc(id: doc.id, rev: doc.rev, name: doc.name, folder: '', size: doc.size, modified: 0, sha256: 'falsch', created: 0, blob: doc.blob);
      final cache = Directory('${tmp.path}/cache');
      await expectLater(AblageOpen.materialize(store, bad, cache), throwsA(isA<AblageException>()));
      final left = cache.existsSync() ? cache.listSync(recursive: true).whereType<File>().toList() : <File>[];
      expect(left, isEmpty);
    });

    test('Beschädigter Inhalt: Öffnen scheitert (Block-Prüfung)', () async {
      final doc = await store.add(name: 'a.bin', folder: '', source: FileSource(src('o.bin', _bytes(5000))), modified: 0);
      final fab = File('${tmp.path}/Feder-Ablage/${doc.blob}.fab');
      final b = fab.readAsBytesSync();
      b[b.length - 5] ^= 0xff;
      fab.writeAsBytesSync(b);
      final cache = Directory('${tmp.path}/cache');
      await expectLater(AblageOpen.materialize(store, doc, cache), throwsA(anything));
      expect(cache.existsSync() ? cache.listSync(recursive: true).whereType<File>() : <File>[], isEmpty);
    });

    test('Abbrechen räumt auf', () async {
      final doc = await store.add(name: 'a.bin', folder: '', source: FileSource(src('o.bin', _bytes(3 * 1024 * 1024))), modified: 0);
      final cache = Directory('${tmp.path}/cache');
      await expectLater(AblageOpen.materialize(store, doc, cache, cancelled: () => true), throwsA(isA<AblageException>()));
      expect(cache.listSync(recursive: true).whereType<File>(), isEmpty);
    });

    test('Zwischendateien: alte werden gelöscht, frische bleiben', () async {
      final cache = Directory('${tmp.path}/cache')..createSync();
      final old = File('${cache.path}/id1/alt.pdf')..createSync(recursive: true);
      old.setLastModifiedSync(DateTime.now().subtract(const Duration(days: 3)));
      File('${cache.path}/id2/neu.pdf').createSync(recursive: true);
      expect(AblageOpen.purge(cache), 1);
      expect(Directory('${cache.path}/id1').existsSync(), isFalse);
      expect(File('${cache.path}/id2/neu.pdf').existsSync(), isTrue);
      AblageOpen.purgeAll(cache);
      expect(cache.existsSync(), isFalse);
    });
  });

  group('Abgelegt am und Inhalt nur auf dem Server', () {
    test('„Abgelegt am“ bleibt bei Umbenennen und Verschieben gleich', () async {
      var now = DateTime.fromMillisecondsSinceEpoch(1000000);
      final s = AblageStore(backend, _key(), useIsolate: false, clock: () => now);
      final doc = await s.add(name: 'a.bin', folder: '', source: FileSource(src('o.bin', _bytes(10))), modified: 5);
      expect(doc.added, 1000000);
      now = DateTime.fromMillisecondsSinceEpoch(9000000);
      final r = await s.rename(doc, 'b.bin');
      final m = await s.move(r, 'Neu');
      expect(m.added, 1000000);
      expect(m.addedAt, 1000000);
      final scan = await s.scan();
      expect(scan.docs.single.added, 1000000);
      expect(scan.docs.single.created, 9000000);
    });

    test('Älteres Meta ohne „added“ bleibt lesbar und zeigt die Fassungszeit', () {
      final d = AblageDoc.fromJson({'id': 'a' * 32, 'rev': 1, 'name': 'x', 'folder': '', 'size': 1, 'sha256': 'x', 'created': 777});
      expect(d.added, 0);
      expect(d.addedAt, 777);
      expect(d.toJson().containsKey('added'), isFalse);
    });

    test('Scan meldet Inhalte, die nur auf dem Server liegen', () async {
      final d1 = await store.add(name: 'a.bin', folder: '', source: FileSource(src('a.bin', _bytes(10))), modified: 0);
      final d2 = await store.add(name: 'b.bin', folder: '', source: FileSource(src('b.bin', _bytes(10, 2))), modified: 0);
      File('${tmp.path}/Feder-Ablage/${d2.blob}.fab').deleteSync();
      final scan = await store.scan(cloudOnlyOk: true);
      expect(scan.docs.length, 2);
      expect(scan.cloudOnly, 1);
      expect(scan.isLocal(d1), isTrue);
      expect(scan.isLocal(d2), isFalse);
      final strict = await store.scan();
      expect(strict.docs.length, 1);
      expect(strict.broken, isNotEmpty);
    });
  });

  group('Dateien hinzufügen und Teilen (Eingang)', () {
    test('Datei landet im Eingang, geprüft, Namen sind frei, nichts wird überschrieben', () async {
      final a = src('bericht.pdf', _bytes(100));
      final b = src('anderer/bericht.pdf', _bytes(200, 9));
      final r = await AblageShare.addFiles(store, [a.path, b.path], folder: AblageBrowse.inbox, existing: const []);
      expect(r.entries.every((e) => e.status == ImportStatus.ok), isTrue);
      final scan = await store.scan();
      expect(scan.docs.map((d) => d.path).toList(), containsAll(['Eingang/bericht.pdf', 'Eingang/bericht (2).pdf']));
      // zweites Mal: wieder frische Namen gegen das, was schon da ist
      final r2 = await AblageShare.addFiles(store, [a.path], folder: AblageBrowse.inbox, existing: scan.docs);
      expect(r2.entries.single.status, ImportStatus.ok);
      final after = await store.scan();
      expect(after.docs.map((d) => d.path), contains('Eingang/bericht (3).pdf'));
      // Inhalt stimmt
      final doc = after.docs.firstWhere((d) => d.path == 'Eingang/bericht (2).pdf');
      expect(await store.readAll(doc), _bytes(200, 9));
    });

    test('Quelldatei bleibt unverändert; Zwischenkopie wird nur gelöscht, wenn erlaubt', () async {
      final keep = src('bleibt.bin', _bytes(10));
      final temp = src('temp.bin', _bytes(10, 4));
      await AblageShare.addFiles(store, [keep.path, temp.path], folder: 'X', existing: const [], deleteTemp: (p) => p == temp.path);
      expect(keep.existsSync(), isTrue);
      expect(temp.existsSync(), isFalse);
    });

    test('Fehlende Datei wird übersprungen, ohne die anderen zu stoppen', () async {
      final ok = src('ok.bin', _bytes(10));
      final r = await AblageShare.addFiles(store, ['${tmp.path}/gibtes/nicht.bin', ok.path], folder: '', existing: const []);
      expect(r.entries.length, 1);
      expect(r.entries.single.status, ImportStatus.ok);
    });

    test('Welche geteilten Dateien Feder selbst behandelt', () {
      expect(AblageShare.isHandledElsewhere('/x/a.sbn2'), isTrue);
      expect(AblageShare.isHandledElsewhere('/x/a.PDF'), isTrue);
      expect(AblageShare.isHandledElsewhere('/x/ohneendung'), isTrue);
      expect(AblageShare.isHandledElsewhere('/x/a.docx'), isFalse);
      expect(AblageShare.isHandledElsewhere('/x/a.jpg'), isFalse);
    });
  });
}
