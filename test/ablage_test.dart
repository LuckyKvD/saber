import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:saber/data/ablage/ablage_backend.dart';
import 'package:saber/data/ablage/ablage_crypto.dart';
import 'package:saber/data/ablage/ablage_import.dart';
import 'package:saber/data/ablage/ablage_store.dart';

Uint8List _key([int seed = 0]) => Uint8List.fromList([for (var i = 0; i < 32; i++) (i + seed) & 255]);

Uint8List _bytes(int n, [int seed = 3]) => Uint8List.fromList([for (var i = 0; i < n; i++) (i * 7 + seed) % 256]);

void main() {
  group('Verschlüsselung', () {
    test('Vergleichswert aus unabhängiger Implementierung (libsodium) stimmt', () async {
      // Schlüssel 0..31, ID 16..31, Präfix 100..115, 2500 Byte Klartext, Blockgröße 1024.
      final blob = await AblageCrypto.sealAll(
        _key(),
        kind: AblageCrypto.kindContent,
        blobId: Uint8List.fromList([for (var i = 16; i < 32; i++) i]),
        noncePrefix: Uint8List.fromList([for (var i = 100; i < 116; i++) i]),
        plain: _bytes(2500),
        block: 1024,
      );
      expect(blob.length, 2592);
      expect(sha256.convert(blob).toString(), 'b92d101308f64deb65fa7f976f1fafaeef7f6aa685a6e4b4def580c4279e7138');
    });

    Future<Uint8List> seal(Uint8List plain, {int block = 1024, int kind = AblageCrypto.kindContent, int idSeed = 1}) => AblageCrypto.sealAll(
      _key(),
      kind: kind,
      blobId: Uint8List.fromList(List.filled(16, idSeed)),
      noncePrefix: Uint8List.fromList(List.filled(16, 9)),
      plain: plain,
      block: block,
    );

    test('Rundlauf: leer, 1 Byte, genau ein Block, Blockgrenze, mehrere Blöcke', () async {
      for (final n in [0, 1, 1023, 1024, 1025, 2048, 5000]) {
        final blob = await seal(_bytes(n));
        expect(blob.length, AblageCrypto.sealedLength(n, block: 1024), reason: '$n');
        expect(await AblageCrypto.openAll(_key(), blob, expectKind: AblageCrypto.kindContent), _bytes(n), reason: '$n');
      }
    });

    test('falscher Schlüssel, geändertes Byte, vertauschte Blöcke, abgeschnitten, andere ID: alles fällt auf', () async {
      final blob = await seal(_bytes(5000));
      await expectLater(AblageCrypto.openAll(_key(1), blob), throwsFormatException);
      for (final pos in [0, 5, 20, 30, 44, 500, blob.length - 1]) {
        final bad = Uint8List.fromList(blob)..[pos] ^= 1;
        await expectLater(AblageCrypto.openAll(_key(), bad), throwsFormatException, reason: 'Byte $pos');
      }
      const per = 1024 + 16;
      final swapped = Uint8List.fromList(blob);
      swapped.setRange(44, 44 + per, blob.sublist(44 + per, 44 + 2 * per));
      swapped.setRange(44 + per, 44 + 2 * per, blob.sublist(44, 44 + per));
      await expectLater(AblageCrypto.openAll(_key(), swapped), throwsFormatException);
      // Abschneiden an der Blockgrenze (letzter Block fehlt) wird erkannt, weil der neue letzte Block nicht „letzter“ war.
      await expectLater(AblageCrypto.openAll(_key(), Uint8List.sublistView(blob, 0, blob.length - (5000 - 4 * 1024 + 16))), throwsFormatException);
      await expectLater(AblageCrypto.openAll(_key(), Uint8List.sublistView(blob, 0, 50)), throwsFormatException);
      await expectLater(AblageCrypto.openAll(_key(), blob, expectId: Uint8List.fromList(List.filled(16, 2))), throwsFormatException);
      await expectLater(AblageCrypto.openAll(_key(), blob, expectKind: AblageCrypto.kindMeta), throwsFormatException);
      // Block eines anderen Blobs einsetzen
      final other = await seal(_bytes(5000, 8), idSeed: 2);
      final mixed = Uint8List.fromList(blob)..setRange(44, 44 + per, other.sublist(44, 44 + per));
      await expectLater(AblageCrypto.openAll(_key(), mixed), throwsFormatException);
    });

    test('Zwei Verschlüsselungen derselben Daten mit verschiedenem Präfix sind verschieden', () async {
      final a = await AblageCrypto.sealAll(_key(), kind: 0x63, blobId: Uint8List(16), noncePrefix: Uint8List(16), plain: _bytes(100), block: 1024);
      final b = await AblageCrypto.sealAll(_key(), kind: 0x63, blobId: Uint8List(16), noncePrefix: Uint8List.fromList(List.filled(16, 1)), plain: _bytes(100), block: 1024);
      expect(a, isNot(b));
    });
  });

  group('Ablage', () {
    late Directory tmp;
    late DirBackend backend;
    late AblageStore store;

    setUp(() {
      tmp = Directory.systemTemp.createTempSync('ablage_test');
      backend = DirBackend(Directory('${tmp.path}/Feder-Ablage'));
      store = AblageStore(backend, _key(), useIsolate: false);
    });
    tearDown(() => tmp.deleteSync(recursive: true));

    File src(String rel, Uint8List data) {
      final f = File('${tmp.path}/quelle/$rel')..createSync(recursive: true);
      f.writeAsBytesSync(data);
      return f;
    }

    test('Dokument anlegen, auflisten, lesen; Dateinamen verraten nichts', () async {
      final data = _bytes(2 * 1024 * 1024 + 1234);
      final f = src('Vertraege/2024/miete.pdf', data);
      final doc = await store.add(name: 'miete.pdf', folder: 'Vertraege/2024', source: FileSource(f), modified: 42);
      expect(doc.size, data.length);
      expect(doc.sha256, sha256.convert(data).toString());
      final names = (await backend.list()).map((e) => e.name).toList();
      expect(names.length, 2);
      expect(names.any((n) => n.contains('miete') || n.contains('Vertraege')), isFalse);
      // Klartext kommt in keiner Datei vor
      for (final n in names) {
        final raw = File('${backend.dir.path}/$n').readAsBytesSync();
        expect(utf8.decode(raw, allowMalformed: true).contains('miete'), isFalse);
      }
      final scan = await store.scan();
      expect(scan.docs.length, 1);
      expect(scan.docs.single.path, 'Vertraege/2024/miete.pdf');
      expect(scan.orphans, isEmpty);
      expect(await store.readAll(scan.docs.single), data);
    });

    test('leere Datei', () async {
      final f = src('leer.txt', Uint8List(0));
      final doc = await store.add(name: 'leer.txt', folder: '', source: FileSource(f), modified: 1);
      expect(doc.size, 0);
      expect((await store.readAll(doc)).length, 0);
    });

    test('Fremder Schlüssel: Meta nicht lesbar, wird als auffällig gemeldet', () async {
      final f = src('a.txt', _bytes(100));
      await store.add(name: 'a.txt', folder: '', source: FileSource(f), modified: 1);
      final other = AblageStore(backend, _key(5), useIsolate: false);
      final scan = await other.scan();
      expect(scan.docs, isEmpty);
      expect(scan.broken.length, 1);
    });

    test('Beschädigter Inhalt wird bei der Prüfung erkannt', () async {
      final data = _bytes(3000);
      final doc = await store.add(name: 'a.bin', folder: '', source: FileSource(src('a.bin', data)), modified: 1);
      final file = File('${backend.dir.path}/${doc.id}.fab');
      final raw = file.readAsBytesSync();
      raw[raw.length ~/ 2] ^= 0xff;
      file.writeAsBytesSync(raw);
      await expectLater(store.measure(doc), throwsFormatException);
    });

    test('Abgeschnittener Inhalt wird erkannt', () async {
      final data = _bytes(2 * 1024 * 1024 + 10);
      final doc = await store.add(name: 'a.bin', folder: '', source: FileSource(src('a.bin', data)), modified: 1);
      final file = File('${backend.dir.path}/${doc.id}.fab');
      final raw = file.readAsBytesSync();
      file.writeAsBytesSync(raw.sublist(0, 44 + 1024 * 1024 + 16));
      await expectLater(store.measure(doc), throwsFormatException);
    });

    test('Fehler beim Lesen der Quelle: nichts bleibt zurück', () async {
      final bad = _ShortSource(5000, 3000);
      await expectLater(store.add(name: 'x', folder: '', source: bad, modified: 1), throwsA(isA<AblageException>()));
      expect(await backend.list(), isEmpty);
    });

    test('Orphan (Inhalt ohne Meta) und Meta ohne Inhalt werden gemeldet; Reste lassen sich löschen', () async {
      final doc = await store.add(name: 'a.txt', folder: '', source: FileSource(src('a.txt', _bytes(50))), modified: 1);
      File('${backend.dir.path}/${doc.metaFile}').deleteSync();
      var scan = await store.scan();
      expect(scan.orphans, ['${doc.id}.fab']);
      expect(await store.removeOrphans(scan), 1);
      expect((await store.scan()).orphans, isEmpty);
      final d2 = await store.add(name: 'b.txt', folder: '', source: FileSource(src('b.txt', _bytes(50))), modified: 1);
      File('${backend.dir.path}/${d2.id}.fab').deleteSync();
      scan = await store.scan();
      expect(scan.broken.length, 1);
      expect(scan.docs, isEmpty);
    });

    test('Niemals überschreiben: gleicher Name wirft', () async {
      await backend.create('x.fab', Uint8List(1));
      await expectLater(backend.create('x.fab', Uint8List(1)), throwsStateError);
    });

    test('Import: Bericht, Prüfsumme, Überspringen beim zweiten Lauf, Fehler stoppt nicht', () async {
      final items = <ImportCandidate>[];
      final deleted = <String>[];
      for (final e in {'a.pdf': 100, 'ordner/b.docx': 2000, 'ordner/tief/c.xlsx': 0}.entries) {
        final f = src(e.key, _bytes(e.value));
        items.add(ImportCandidate(rel: e.key, size: e.value, modified: 7, open: () => FileSource(f), deleteSource: () async => deleted.add(e.key)));
      }
      items.add(ImportCandidate(rel: 'kaputt.bin', size: 5000, modified: 7, open: () => _ShortSource(5000, 10), deleteSource: () async => deleted.add('kaputt.bin')));
      final imp = AblageImporter(store);
      final r1 = await imp.run(items, existing: const []);
      expect(r1.ok, 3);
      expect(r1.failed, 1);
      expect(r1.skipped, 0);
      expect(r1.deletable.length, 3);
      expect(r1.toText(), contains('FEHLER'));
      final scan = await store.scan();
      expect(scan.docs.length, 3);
      expect(scan.orphans, isEmpty);
      expect(scan.docs.map((d) => d.path).toSet(), {'a.pdf', 'ordner/b.docx', 'ordner/tief/c.xlsx'});
      final r2 = await imp.run(items, existing: scan.docs);
      expect(r2.skipped, 3);
      expect(r2.failed, 1);
      expect((await store.scan()).docs.length, 3);
      expect(deleted, isEmpty); // Der Importer löscht nie selbst
    });

    test('Abbruch mitten im Import', () async {
      final f = src('a.bin', _bytes(10));
      final items = [for (var i = 0; i < 3; i++) ImportCandidate(rel: 'a$i.bin', size: 10, modified: i, open: () => FileSource(f), deleteSource: () async {})];
      var n = 0;
      final r = await AblageImporter(store).run(items, existing: const [], cancelled: () => n++ >= 2);
      expect(r.cancelled, isTrue);
      expect((await store.scan()).orphans, isEmpty);
    });
    test('Merkzettel: zweites Einlesen liest keine Meta-Datei mehr; neuer Start mit Merkzettel auch nicht; falscher Schlüssel baut neu auf', () async {
      final idx = File('${tmp.path}/index.fai');
      final f = src('a.bin', _bytes(10));
      final b1 = _CountingBackend(backend);
      final s1 = AblageStore(b1, _key(), useIsolate: false, indexFile: idx);
      for (var i = 0; i < 4; i++) {
        await s1.add(name: 'd$i.bin', folder: '', source: FileSource(f), modified: i);
      }
      b1.reads = 0;
      final first = await s1.scan();
      expect(first.docs.length, 4);
      expect(b1.reads, greaterThan(0));
      b1.reads = 0;
      expect((await s1.scan()).docs.length, 4);
      expect(b1.reads, 0);
      // neuer Start (leerer Speicher), Merkzettel auf der Platte
      final b2 = _CountingBackend(backend);
      final s2 = AblageStore(b2, _key(), useIsolate: false, indexFile: idx);
      expect((await s2.scan()).docs.length, 4);
      expect(b2.reads, 0);
      // Klartext-Namen stehen nicht im Merkzettel
      expect(utf8.decode(idx.readAsBytesSync(), allowMalformed: true).contains('d0.bin'), isFalse);
      // anderer Schlüssel: Merkzettel unbrauchbar, Meta-Dateien nicht lesbar -> kein Absturz, nichts erfunden
      final s3 = AblageStore(_CountingBackend(backend), _key(5), useIsolate: false, indexFile: idx);
      final r3 = await s3.scan();
      expect(r3.docs, isEmpty);
      expect(r3.broken, isNotEmpty);
      // Umbenennen: neue Fassung wird gelesen, alte Datei fliegt aus dem Merkzettel
      final d = (await s1.scan()).docs.first;
      await s1.rename(d, 'neu.bin');
      expect((await s1.scan()).docs.map((x) => x.name), contains('neu.bin'));
    });
  });
}

class _ShortSource implements AblageSource {
  _ShortSource(this.size, this.have);
  @override
  final int size;
  final int have;
  @override
  Future<Uint8List> read(int offset, int length) async => Uint8List(offset >= have ? 0 : (have - offset).clamp(0, length));
}

class _CountingBackend implements AblageBackend {
  _CountingBackend(this.inner);
  final AblageBackend inner;
  int reads = 0;
  @override
  Future<List<AblageFile>> list() => inner.list();
  @override
  Future<Uint8List> read(String name, int offset, int length) {
    reads++;
    return inner.read(name, offset, length);
  }
  @override
  Future<void> create(String name, Uint8List first) => inner.create(name, first);
  @override
  Future<void> append(String name, Uint8List more) => inner.append(name, more);
  @override
  Future<int> size(String name) => inner.size(name);
  @override
  Future<void> delete(String name) => inner.delete(name);
  @override
  Future<void> rename(String from, String to) => inner.rename(from, to);
}
