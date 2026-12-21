import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:saber/data/ablage/ablage_backend.dart';
import 'package:saber/data/ablage/ablage_store.dart';
import 'package:saber/data/ablage/ablage_target.dart';

Uint8List _key([int seed = 0]) => Uint8List.fromList([for (var i = 0; i < 32; i++) (i + seed) & 255]);
Uint8List _bytes(int n, [int seed = 3]) => Uint8List.fromList([for (var i = 0; i < n; i++) (i * 7 + seed) % 256]);

class _Mem implements AblageSource {
  _Mem(this.data);
  final Uint8List data;
  @override
  int get size => data.length;
  @override
  Future<Uint8List> read(int offset, int length) async => Uint8List.sublistView(data, offset, offset + length);
}

AblageStore _store(Directory root, {int seed = 0, String device = 'A'}) =>
    AblageStore(DirBackend(Directory('${root.path}/Feder-Ablage')), _key(seed), useIsolate: false, device: device);

Future<AblageDoc> _add(AblageStore s, String name, Uint8List data, {String folder = 'Ordner'}) => s.add(name: name, folder: folder, source: _Mem(data), modified: 1);

void main() {
  late Directory tmp;
  late Directory targetDir;
  setUp(() {
    tmp = Directory.systemTemp.createTempSync('abltarget');
    targetDir = Directory('${tmp.path}/stick')..createSync();
  });
  tearDown(() => tmp.deleteSync(recursive: true));

  Directory dirOf(String n) => Directory('${tmp.path}/$n')..createSync();

  group('verschlüsselte Sicherung', () {
    test('kopiert die verschlüsselten Dateien, auf dem Ziel steht kein Klartext', () async {
      final s = _store(dirOf('a'));
      await _add(s, 'geheim-vertrag.pdf', Uint8List.fromList(List.filled(300, 66)), folder: 'Privat');
      final be = DirBackend(targetDir);
      final r = await AblageTargets.backupEncrypted(s, be);
      expect(r.errors, isEmpty);
      expect(r.done, 2);
      final files = await be.list();
      expect(files.length, 2);
      for (final f in files) {
        expect(AblageStore.isAblageName(f.name), isTrue, reason: f.name);
        final text = String.fromCharCodes(File('${targetDir.path}/${f.name}').readAsBytesSync());
        expect(text.contains('geheim'), isFalse);
        expect(text.contains('Privat'), isFalse);
      }
      // zweiter Lauf: nichts mehr zu tun
      final r2 = await AblageTargets.backupEncrypted(s, be);
      expect(r2.done, 0);
      expect(r2.errors, isEmpty);
    });

    test('löscht nie etwas: fehlt eine Datei auf dem Ziel, wird sie neu geschrieben, lokal bleibt alles', () async {
      final s = _store(dirOf('a'));
      final d = await _add(s, 'x.bin', _bytes(5000));
      final be = DirBackend(targetDir);
      await AblageTargets.backupEncrypted(s, be);
      for (final f in targetDir.listSync().whereType<File>()) {
        f.deleteSync();
      }
      final r = await AblageTargets.backupEncrypted(s, be);
      expect(r.errors, isEmpty);
      expect(r.done, 2);
      expect((await s.scan()).docs.single.id, d.id);
    });

    test('Wiederherstellung auf ein leeres Gerät: Inhalt gleich, Prüfung bestanden', () async {
      final a = _store(dirOf('a'));
      final data = _bytes(2 * 1024 * 1024 + 5);
      await _add(a, 'plan.pdf', data);
      final be = DirBackend(targetDir);
      await AblageTargets.backupEncrypted(a, be);

      final b = _store(dirOf('b'), device: 'B');
      final r = await AblageTargets.restoreEncrypted(b, be);
      expect(r.errors, isEmpty);
      expect(r.done, 2);
      final scan = await b.scan();
      expect(scan.docs.single.path, 'Ordner/plan.pdf');
      expect(await b.readAll(scan.docs.single), data);
    });

    test('Wiederherstellung lädt nichts hoch und löscht nichts', () async {
      final a = _store(dirOf('a'));
      await _add(a, 'alt.txt', _bytes(100));
      final be = DirBackend(targetDir);
      await AblageTargets.backupEncrypted(a, be);
      final before = targetDir.listSync().length;
      final b = _store(dirOf('b'), device: 'B');
      await _add(b, 'nur-hier.txt', _bytes(80, 9));
      final r = await AblageTargets.restoreEncrypted(b, be);
      expect(r.errors, isEmpty);
      expect(targetDir.listSync().length, before);
      final names = (await b.scan()).docs.map((d) => d.name).toSet();
      expect(names, {'alt.txt', 'nur-hier.txt'});
    });

    test('falscher Schlüssel: Dateien werden abgewiesen, nichts bleibt halb liegen', () async {
      final a = _store(dirOf('a'));
      await _add(a, 'x.bin', _bytes(4000));
      final be = DirBackend(targetDir);
      await AblageTargets.backupEncrypted(a, be);
      final other = _store(dirOf('b'), seed: 77, device: 'B');
      final r = await AblageTargets.restoreEncrypted(other, be);
      expect(r.errors, isNotEmpty);
      expect((await other.scan()).docs, isEmpty);
      final local = await other.backend.list();
      expect(local.where((f) => f.name.endsWith('.part')), isEmpty);
    });

    test('angefangene .part-Dateien auf dem Ziel zählen nicht als fertig', () async {
      final be = DirBackend(targetDir);
      await be.create('${'a' * 32}.fab.part', Uint8List(10));
      final remote = BackendRemote(be);
      expect(await remote.list(), isEmpty);
    });

    test('BackendRemote lädt in Teilen, prüft die Größe und setzt erst am Ende den Namen', () async {
      final be = DirBackend(targetDir);
      final remote = BackendRemote(be, chunk: 100);
      final data = _bytes(450);
      await remote.upload('f.bin', data.length, (o, l) async => Uint8List.sublistView(data, o, o + l));
      expect(File('${targetDir.path}/f.bin').readAsBytesSync(), data);
      expect(targetDir.listSync().whereType<File>().any((f) => f.path.endsWith('.part')), isFalse);
      await remote.upload('leer.bin', 0, (o, l) async => Uint8List(0));
      expect(File('${targetDir.path}/leer.bin').lengthSync(), 0);
    });
  });

  group('Klartext-Sicherung', () {
    AblageBackend Function(String) factory() => (folder) => DirBackend(Directory(folder.isEmpty ? '${targetDir.path}/Klartext' : '${targetDir.path}/Klartext/$folder'));

    test('echte Namen und Ordner, Inhalt gleich; zweiter Lauf überspringt', () async {
      final s = _store(dirOf('a'));
      final d1 = _bytes(3000);
      final d2 = _bytes(10, 5);
      await _add(s, 'brief.txt', d1, folder: 'Privat/Bank');
      await _add(s, 'wurzel.txt', d2, folder: '');
      var scan = await s.scan();
      final r = await AblageTargets.backupPlain(s, scan, factory());
      expect(r.errors, isEmpty);
      expect(r.done, 2);
      expect(File('${targetDir.path}/Klartext/Privat/Bank/brief.txt').readAsBytesSync(), d1);
      expect(File('${targetDir.path}/Klartext/wurzel.txt').readAsBytesSync(), d2);
      scan = await s.scan();
      final r2 = await AblageTargets.backupPlain(s, scan, factory());
      expect(r2.done, 0);
      expect(r2.skipped, 2);
    });

    test('geänderte Datei (andere Größe) wird ersetzt, nichts bleibt halb liegen', () async {
      final s = _store(dirOf('a'));
      final d = await _add(s, 'x.txt', _bytes(100));
      await AblageTargets.backupPlain(s, await s.scan(), factory());
      await s.replaceContent(d, _Mem(_bytes(250, 8)), modified: 2);
      final r = await AblageTargets.backupPlain(s, await s.scan(), factory());
      expect(r.errors, isEmpty);
      expect(r.done, 1);
      expect(File('${targetDir.path}/Klartext/Ordner/x.txt').readAsBytesSync(), _bytes(250, 8));
      expect(Directory('${targetDir.path}/Klartext/Ordner').listSync().whereType<File>().any((f) => f.path.endsWith('.part')), isFalse);
    });

    test('Papierkorb-Dokumente kommen nicht mit, Gelöschtes auf dem Ziel bleibt liegen', () async {
      final s = _store(dirOf('a'));
      final d = await _add(s, 'weg.txt', _bytes(50));
      await _add(s, 'bleibt.txt', _bytes(60, 4));
      await AblageTargets.backupPlain(s, await s.scan(), factory());
      await s.trash(d);
      final r = await AblageTargets.backupPlain(s, await s.scan(), factory());
      expect(r.errors, isEmpty);
      expect(File('${targetDir.path}/Klartext/Ordner/weg.txt').existsSync(), isTrue);
      expect(File('${targetDir.path}/Klartext/Ordner/bleibt.txt').existsSync(), isTrue);
    });

    test('gleiche Namen im selben Ordner und verbotene Zeichen', () async {
      final s = _store(dirOf('a'));
      await _add(s, 'a:b?.txt', _bytes(10), folder: 'X');
      await _add(s, 'a:b?.txt', _bytes(11), folder: 'X');
      final r = await AblageTargets.backupPlain(s, await s.scan(), factory());
      expect(r.errors, isEmpty);
      final names = Directory('${targetDir.path}/Klartext/X').listSync().map((e) => e.uri.pathSegments.last).toSet();
      expect(names.length, 2);
      expect(names.every((n) => !n.contains(':') && !n.contains('?')), isTrue);
    });

    test('leere Datei wird geschrieben', () async {
      final s = _store(dirOf('a'));
      await _add(s, 'leer.txt', Uint8List(0));
      final r = await AblageTargets.backupPlain(s, await s.scan(), factory());
      expect(r.errors, isEmpty);
      expect(File('${targetDir.path}/Klartext/Ordner/leer.txt').lengthSync(), 0);
    });
  });

  group('Ziele speichern', () {
    test('Liste hin und zurück, Müll wird ignoriert', () {
      final l = [const AblageTarget(id: '1', tree: 'content://x', name: 'SD', encrypted: true), const AblageTarget(id: '2', tree: 'content://y', name: 'USB', encrypted: false, lastRun: 5, lastText: 'ok')];
      final back = AblageTarget.parseList(AblageTarget.encodeList(l));
      expect(back.map((e) => (e.id, e.encrypted, e.lastRun, e.lastText)), [('1', true, 0, ''), ('2', false, 5, 'ok')]);
      expect(AblageTarget.parseList('kaputt{'), isEmpty);
      expect(AblageTarget.parseList('[1,{"id":"","tree":"t","name":"n"},{"id":"a","tree":"t","name":"n"}]').single.id, 'a');
    });

    test('Unterordner je Art', () {
      expect(const AblageTarget(id: '1', tree: 't', name: 'n', encrypted: true).sub, AblageTarget.encryptedSub);
      expect(const AblageTarget(id: '1', tree: 't', name: 'n', encrypted: false).sub, AblageTarget.plainSub);
    });
  });

  group('Papierkorb und Zurückholen', () {
    test('endgültig gelöschtes Dokument kommt per Zurückholen wieder, Papierkorb-Dokument fehlt nicht', () async {
      final s = _store(dirOf('a'));
      final weg = await _add(s, 'weg.txt', _bytes(500));
      final papier = await _add(s, 'papier.txt', _bytes(300, 4));
      final be = DirBackend(targetDir);
      await AblageTargets.backupEncrypted(s, be);
      final t = await s.trash(papier);
      await s.purgeNow(weg);
      expect((await s.scan()).docs, isEmpty);
      final r = await AblageTargets.restoreEncrypted(s, be);
      expect(r.errors, isEmpty);
      expect(r.done, greaterThan(0));
      final scan = await s.scan();
      expect(scan.docs.map((d) => d.name), ['weg.txt']);
      expect(await s.readAll(scan.docs.single), _bytes(500));
      expect(scan.trashed.map((d) => d.id), [papier.id]);
      expect(t.deleted, greaterThan(0));
    });

    test('nur Papierkorb: Zurückholen findet nichts zu tun', () async {
      final s = _store(dirOf('a'));
      final d = await _add(s, 'x.txt', _bytes(40));
      final be = DirBackend(targetDir);
      await AblageTargets.backupEncrypted(s, be);
      await s.trash(d);
      await AblageTargets.backupEncrypted(s, be);
      final r = await AblageTargets.restoreEncrypted(s, be);
      expect(r.done, 0);
      expect(r.errors, isEmpty);
    });
  });
}
