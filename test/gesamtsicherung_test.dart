import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive_io.dart';
import 'package:cryptography/cryptography.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:saber/data/crypto/feder_crypto.dart';
import 'package:saber/data/gesamtsicherung.dart';

import '../tool/feder_entschluesseln.dart' as cli;

const _fast = KdfParams(memoryKiB: 64, iterations: 1, parallelism: 1);

void main() {
  late Directory tmp;
  late Directory src;
  late VaultCreation vc;
  late File zip;

  setUp(() async {
    tmp = Directory.systemTemp.createTempSync('feder-sicherung-');
    src = Directory('${tmp.path}/daten')..createSync();
    File('${src.path}/Notiz Geheim.sbn2').writeAsBytesSync(utf8.encode('GEHEIMER-INHALT-1'));
    Directory('${src.path}/Tagebuch').createSync();
    File('${src.path}/Tagebuch/2026-12-11.fdoc').writeAsBytesSync(List.generate(5000, (i) => i % 251));
    File('${src.path}/leer.txt').writeAsBytesSync(const []);
    File('${src.path}/halb.feder-tmp').writeAsBytesSync([1, 2, 3]);
    File('${src.path}/feder-vault.json').writeAsStringSync('{}');
    vc = await FederCrypto.createVault('richtiges Passwort', kdf: _fast);
    zip = File('${tmp.path}/s.zip');
  });

  tearDown(() => tmp.deleteSync(recursive: true));

  Future<SicherungManifest> make({Map<String, String> settings = const {}}) => Gesamtsicherung.create(
    sourceDir: src.path,
    target: zip.path,
    masterKey: vc.masterKey,
    vault: vc.vault,
    settings: settings,
    appVersion: '1.0.3',
    now: DateTime.utc(2026, 12, 11, 12),
  );

  test('Erstellen, Öffnen und Prüfen: alle Dateien, ohne Zwischen- und Tresordatei', () async {
    final m = await make();
    expect(m.files.map((f) => f.path).toSet(), {'/Notiz Geheim.sbn2', '/Tagebuch/2026-12-11.fdoc', '/leer.txt'});
    expect(File('${zip.path}.tmp').existsSync(), isFalse);

    final opened = await Gesamtsicherung.open(zip, vc.masterKey);
    expect(opened.files.length, 3);
    expect(opened.created, DateTime.utc(2026, 12, 11, 12));
    expect(opened.appVersion, '1.0.3');
    final v = await Gesamtsicherung.verify(zip, vc.masterKey);
    expect(v.totalBytes, 17 + 5000);
  });

  test('Klartext, Dateinamen und Inhalte stehen nirgends im ZIP', () async {
    await make(settings: {'a': 'GEHEIMER-WERT'});
    final bytes = zip.readAsBytesSync();
    final text = latin1.decode(bytes);
    for (final s in ['GEHEIMER', 'Notiz', 'Tagebuch', 'fdoc', 'sbn2', 'leer.txt']) {
      expect(text.contains(s), isFalse, reason: s);
    }
  });

  test('Tresor-Kopie: Passwort und Wiederherstellungsschlüssel öffnen die Sicherung', () async {
    await make();
    final vault = await Gesamtsicherung.readVault(zip);
    final byPw = await FederCrypto.unlockWithPassword(vault, 'richtiges Passwort');
    final byRec = await FederCrypto.unlockWithRecoveryKey(vault, vc.recoveryKey);
    expect(await byPw.extractBytes(), await vc.masterKey.extractBytes());
    expect(await byRec.extractBytes(), await vc.masterKey.extractBytes());
    await Gesamtsicherung.verify(zip, byRec);
  });

  test('Falscher Schlüssel wird abgelehnt', () async {
    await make();
    final other = (await FederCrypto.createVault('x', kdf: _fast)).masterKey;
    await expectLater(Gesamtsicherung.open(zip, other), throwsA(isA<FederCryptoException>()));
  });

  test('Einstellungen kommen verschlüsselt zurück', () async {
    await make(settings: {'theme': 'dunkel', 'x': '1'});
    expect(await Gesamtsicherung.readSettings(zip, vc.masterKey), {'theme': 'dunkel', 'x': '1'});
    expect((await Gesamtsicherung.open(zip, vc.masterKey)).hasSettings, isTrue);
  });

  test('Ohne Einstellungen: leere Karte', () async {
    await make();
    expect(await Gesamtsicherung.readSettings(zip, vc.masterKey), isEmpty);
  });

  Future<void> rewrite(Archive Function(Archive) change) async {
    final a = ZipDecoder().decodeBytes(zip.readAsBytesSync());
    final out = change(a);
    zip.writeAsBytesSync(ZipEncoder().encode(out));
  }

  Archive copy(Archive a, {bool Function(ArchiveFile)? skip, void Function(Archive)? extra, Uint8List Function(ArchiveFile)? edit}) {
    final b = Archive();
    for (final f in a.files) {
      if (skip != null && skip(f)) continue;
      final c = f.content as List<int>;
      b.addFile(ArchiveFile.bytes(f.name, edit != null ? edit(f) : Uint8List.fromList(c)));
    }
    extra?.call(b);
    return b;
  }

  test('Manipulierter Dateieintrag wird erkannt', () async {
    await make();
    await rewrite((a) => copy(a, edit: (f) {
      final c = Uint8List.fromList(f.content as List<int>);
      if (f.name.startsWith('d/') && c.length > 40) c[c.length - 1] ^= 1;
      return c;
    }));
    await expectLater(Gesamtsicherung.verify(zip, vc.masterKey), throwsA(isA<FederCryptoException>()));
  });

  test('Fehlender Eintrag wird erkannt', () async {
    await make();
    var dropped = false;
    await rewrite((a) => copy(a, skip: (f) {
      if (!dropped && f.name.startsWith('d/')) return dropped = true;
      return false;
    }));
    await expectLater(Gesamtsicherung.verify(zip, vc.masterKey), throwsA(isA<FederCryptoException>()));
  });

  test('Überzähliger Eintrag wird erkannt', () async {
    await make();
    await rewrite((a) => copy(a, extra: (b) => b.addFile(ArchiveFile.bytes('d/fremd.fde', Uint8List.fromList([1, 2, 3])))));
    await expectLater(Gesamtsicherung.verify(zip, vc.masterKey), throwsA(isA<FederCryptoException>()));
  });

  test('Vertauschte Einträge (andere Pfadbindung) werden erkannt', () async {
    await make();
    final m = await Gesamtsicherung.open(zip, vc.masterKey);
    final e1 = m.files[0].entry, e2 = m.files[1].entry;
    final a = ZipDecoder().decodeBytes(zip.readAsBytesSync());
    final c1 = Uint8List.fromList(a.findFile(e1)!.content as List<int>);
    final c2 = Uint8List.fromList(a.findFile(e2)!.content as List<int>);
    await rewrite((x) => copy(x, edit: (f) => f.name == e1 ? c2 : (f.name == e2 ? c1 : Uint8List.fromList(f.content as List<int>))));
    await expectLater(Gesamtsicherung.verify(zip, vc.masterKey), throwsA(isA<FederCryptoException>()));
  });

  test('Keine Feder-Sicherung / neueres Format', () async {
    zip.writeAsBytesSync(ZipEncoder().encode(Archive()..addFile(ArchiveFile.bytes('x.txt', Uint8List.fromList([1])))));
    await expectLater(Gesamtsicherung.readVault(zip), throwsA(isA<FederCryptoException>()));
    zip.writeAsBytesSync(ZipEncoder().encode(Archive()..addFile(ArchiveFile.bytes('kopf.json', utf8.encode(jsonEncode({'format': 'feder-gesamtsicherung', 'version': 99, 'vault': {}}))))));
    await expectLater(Gesamtsicherung.readVault(zip), throwsA(isA<FederCryptoException>()));
    zip.writeAsBytesSync([1, 2, 3, 4]);
    await expectLater(Gesamtsicherung.readVault(zip), throwsA(isA<FederCryptoException>()));
  });

  test('Fehler beim Lesen: Abbruch, keine halbe Datei', () async {
    await expectLater(
      Gesamtsicherung.create(sourceDir: src.path, target: zip.path, masterKey: vc.masterKey, vault: vc.vault, readBytes: (f) async => throw StateError('gesperrt')),
      throwsA(isA<StateError>()),
    );
    expect(zip.existsSync(), isFalse);
    expect(File('${zip.path}.tmp').existsSync(), isFalse);
  });

  test('process liefert Klartext an onFile und filtert mit where', () async {
    await make();
    final got = <String, int>{};
    await Gesamtsicherung.process(zip, vc.masterKey, where: (f) => f.path.endsWith('.sbn2'), onFile: (f, b) async => got[f.path] = b.length);
    expect(got, {'/Notiz Geheim.sbn2': 17});
  });

  test('Modi: fehlend / neuer / alles', () {
    bool d(RestoreMode m, bool e, int l, int b) => Gesamtsicherung.shouldRestore(m, exists: e, localMs: l, backupMs: b);
    expect(d(RestoreMode.missing, false, 0, 5), isTrue);
    expect(d(RestoreMode.missing, true, 1, 5), isFalse);
    expect(d(RestoreMode.newer, true, 1, 5), isTrue);
    expect(d(RestoreMode.newer, true, 9, 5), isFalse, reason: 'lokal neuer: nicht zurückdrehen');
    expect(d(RestoreMode.newer, false, 0, 5), isTrue);
    expect(d(RestoreMode.all, true, 9, 5), isTrue);
  });

  test('Pfadprüfung gegen Tricks', () {
    for (final ok in ['/a', '/a/b.sbn2', '/Notiz Geheim.sbn2']) {
      expect(Gesamtsicherung.isSafePath(ok), isTrue, reason: ok);
    }
    for (final bad in ['a', '', '/', '/../x', '/a/../b', '//a', '/a//b', '/a/.', r'/a\b']) {
      expect(Gesamtsicherung.isSafePath(bad), isFalse, reason: bad);
    }
  });

  test('Vorschau zählt neue, überschriebene und lokal neuere Dateien', () async {
    final m = await make();
    final byPath = {for (final f in m.files) f.path: f};
    ({bool exists, int ms}) local(String p) => switch (p) {
      '/leer.txt' => (exists: true, ms: byPath[p]!.modifiedMs + 100000), // lokal neuer
      '/Notiz Geheim.sbn2' => (exists: true, ms: 1), // lokal älter
      _ => (exists: false, ms: 0),
    };
    final all = Gesamtsicherung.plan(m, RestoreMode.all, local);
    expect((all.restore, all.skip, all.overwrite, all.localNewer), (3, 0, 2, 1));
    final newer = Gesamtsicherung.plan(m, RestoreMode.newer, local);
    expect((newer.restore, newer.skip, newer.overwrite, newer.localNewer), (2, 1, 1, 0));
    final missing = Gesamtsicherung.plan(m, RestoreMode.missing, local);
    expect((missing.restore, missing.skip, missing.overwrite), (1, 2, 0));
  });

  test('Kommandozeilen-Werkzeug entschlüsselt dieselbe Sicherung (Wiederherstellungsschlüssel und Passwort)', () async {
    await make();
    for (final byKey in [true, false]) {
      final out = Directory('${tmp.path}/aus-$byKey');
      final n = await cli.entschluesseleSicherung(
        zip,
        out,
        schluessel: byKey ? vc.recoveryKey : null,
        passwort: byKey ? null : 'richtiges Passwort',
      );
      expect(n, 3);
      expect(File('${out.path}/Notiz Geheim.sbn2').readAsStringSync(), 'GEHEIMER-INHALT-1');
      expect(File('${out.path}/Tagebuch/2026-12-11.fdoc').lengthSync(), 5000);
    }
    await expectLater(cli.entschluesseleSicherung(zip, Directory('${tmp.path}/x'), passwort: 'falsch'), throwsA(isA<cli.EntschluesselnFehler>()));
  });
}
