import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:saber/data/ablage/ablage_backend.dart';
import 'package:saber/data/ablage/ablage_import.dart';
import 'package:saber/data/ablage/ablage_store.dart';
import 'package:saber/data/archive/archive_catalog.dart';
import 'package:saber/data/archive/archive_files.dart';
import 'package:saber/data/archive/archive_import.dart';
import 'package:saber/data/archive/archive_keys.dart';
import 'package:saber/data/archive/archive_mirror.dart';
import 'package:saber/data/archive/archive_session.dart';
import 'package:saber/data/archive/archive_text.dart';
import 'package:saber/data/archive/archive_vault.dart';
import 'package:saber/data/crypto/feder_crypto.dart';

const _kdf = KdfParams(memoryKiB: 64, iterations: 1);

/// Ersetzt den Android-Schlüsselspeicher.
class FakeKeystore implements ArchiveKeystore {
  var generation = 1;
  @override
  Future<Uint8List> seal(Uint8List plain) async => Uint8List.fromList([generation, for (final b in plain) b ^ 0x5a]);
  @override
  Future<Uint8List> open(Uint8List sealed) async {
    if (sealed.first != generation) throw const KeystoreInvalidated();
    return Uint8List.fromList([for (final b in sealed.skip(1)) b ^ 0x5a]);
  }
}

ArchiveFiles _files(Directory d) => ArchiveFiles((sub) => DirBackend(Directory('${d.path}/$sub')), useIsolate: false);

Uint8List _data(int n, int seed) => Uint8List.fromList([for (var i = 0; i < n; i++) (i * 31 + seed * 7 + (i >> 9)) & 255]);

ArchiveCandidate _file(String rel, Uint8List bytes, {int mod = 1, String source = 'quelle'}) =>
    ArchiveCandidate(source: source, rel: rel, size: bytes.length, modified: mod, open: () => BytesSource(bytes));

List<File> _all(Directory d) => d.listSync(recursive: true).whereType<File>().toList();

void main() {
  late Directory tmp;
  setUp(() => tmp = Directory.systemTemp.createTempSync('archiv'));
  tearDown(() => tmp.deleteSync(recursive: true));

  test('PIN: leicht erratbare werden abgelehnt', () {
    for (final bad in ['123456', '654321', '111111', '121212', '123123', '010190', '241224', '900101', '12345', '1234567', 'abcdef']) {
      expect(ArchiveKeys.pinProblem(bad), isNotNull, reason: bad);
    }
    for (final good in ['739146', '504839', '862047']) {
      expect(ArchiveKeys.pinProblem(good), isNull, reason: good);
    }
  });

  test('Wartezeit ab dem 5. Fehlversuch, nach dem 10. Schluss', () {
    var t = const PinThrottle();
    for (var i = 1; i <= 4; i++) {
      t = t.failed(1000);
      expect(t.waitSeconds(1000), 0);
    }
    t = t.failed(1000);
    expect(t.waitSeconds(1000), 30);
    expect(t.waitSeconds(31000), 0);
    for (var i = 6; i <= 10; i++) {
      t = t.failed(1000);
    }
    expect(t.exhausted, isTrue);
  });

  test('Einrichten, falsche PIN, Zähler übersteht Neustart, Rettung nach neuem Fingerabdruck', () async {
    var now = DateTime(2030);
    final keystore = FakeKeystore();
    final dir = Directory('${tmp.path}/intern');
    final storage = Directory('${tmp.path}/speicher');
    final vault = ArchiveVault(dir, keystore, clock: () => now);
    final recovery = ArchiveKeys.randomBytes(32);
    final key = await vault.create(tree: 't', treeName: 'T', pin: '739146', recoveryBytes: recovery, files: _files(storage), kdf: _kdf);
    expect(_all(storage).single.path, contains(ArchiveFiles.keyFileName));

    final wrapped = await vault.openWithFingerprint();
    expect(await vault.openWithPin(wrapped, '739146'), key);
    for (var i = 0; i < 5; i++) {
      await expectLater(vault.openWithPin(wrapped, '000001'), throwsA(isA<ArchiveLocked>()));
    }
    // Neuer Prozess: Zähler und Wartezeit bleiben.
    final again = ArchiveVault(dir, keystore, clock: () => now);
    expect(again.config!.throttle.failures, 5);
    await expectLater(again.openWithPin(wrapped, '739146'), throwsA(isA<ArchiveLocked>()));
    now = now.add(const Duration(minutes: 1));
    expect(await again.openWithPin(wrapped, '739146'), key);
    expect(again.config!.throttle.failures, 0);

    // Ein neuer Wiederherstellungsschlüssel ersetzt die alte Hülle auch auf dem Speicher.
    await again.renewRecovery(key, recovery, _files(storage));
    expect(_all(storage).length, 1);

    keystore.generation = 2;
    await expectLater(again.openWithFingerprint(), throwsA(isA<KeystoreInvalidated>()));
    final text = FederCrypto.encodeRecoveryKey(recovery);
    await expectLater(again.recover(FederCrypto.encodeRecoveryKey(ArchiveKeys.randomBytes(32)), '504839'), throwsA(isA<ArchiveLocked>()));
    expect(await again.recover(text, '504839'), key);
    expect(await again.openWithPin(await again.openWithFingerprint(), '504839'), key);
  });

  test('Nach 10 falschen PINs nur noch mit Wiederherstellungsschlüssel', () async {
    var now = DateTime(2030);
    final vault = ArchiveVault(Directory('${tmp.path}/intern'), FakeKeystore(), clock: () => now);
    final recovery = ArchiveKeys.randomBytes(32);
    final key = await vault.create(tree: 't', treeName: 'T', pin: '739146', recoveryBytes: recovery, files: _files(Directory('${tmp.path}/s')), kdf: _kdf);
    final wrapped = await vault.openWithFingerprint();
    for (var i = 0; i < 10; i++) {
      now = now.add(const Duration(hours: 1));
      await expectLater(vault.openWithPin(wrapped, '000001'), throwsA(isA<ArchiveLocked>()));
    }
    now = now.add(const Duration(days: 1));
    await expectLater(vault.openWithPin(wrapped, '739146'), throwsA(isA<ArchiveLocked>()));
    await expectLater(vault.openWithFingerprint(), throwsA(isA<ArchiveLocked>()));
    expect(await vault.recover(FederCrypto.encodeRecoveryKey(recovery), '862047'), key);
    expect(vault.config!.throttle.failures, 0);
  });

  test('Einordnung nach Text', () {
    const text = PageText('Ein ganz gewöhnlicher Satz mit Umlauten: Öl, Äpfel.');
    const scan = PageText('');
    const empty = PageText('', blank: true);
    const garbage = PageText('§§ ## %% && // !! ?? ** ++ == ~~ ab');
    expect(ArchiveText.classify([text, text, empty]).cls, TextClass.full);
    expect(ArchiveText.classify([text, scan]).cls, TextClass.partial);
    expect(ArchiveText.classify([scan, scan, empty]).cls, TextClass.none);
    expect(ArchiveText.classify([empty]).cls, TextClass.none);
    expect(ArchiveText.classify([garbage, garbage, text]).cls, TextClass.doubtful);
    expect(ArchiveText.classify([PageText('\uFFFD' * 20)]).cls, TextClass.doubtful);
  });

  test('Ordnerabgleich: Fassungen, Umbenennen ohne Doppel, Gelöschtes nur als Liste', () async {
    final key = ArchiveKeys.randomBytes(32);
    final catalog = ArchiveCatalog.open('${tmp.path}/m.db', await ArchiveKeys.catalogKey(key));
    addTearDown(catalog.close);
    final importer = ArchiveImporter(catalog, _files(Directory('${tmp.path}/m')), key, (_) async => const [PageText('Text')]);
    final a = _data(3000, 1), b = _data(4000, 2), c = _data(5000, 3);
    Future<ArchiveMirrorPlan> plan(List<ArchiveCandidate> f) => ArchiveMirrorPlan.build(catalog, 'quelle', f);
    var p = await plan([_file('a.pdf', a), _file('b.pdf', b), _file('c.pdf', c)]);
    expect((p.fresh, p.gone.length), (3, 0));
    await importer.run(p.todo);
    // a geändert, b umbenannt, c gelöscht.
    final changed = [_file('a.pdf', _data(3100, 4), mod: 2), _file('neu/b2.pdf', b)];
    p = await plan(changed);
    expect((p.changed, p.fresh, p.moves.length, p.gone.single.doc.name), (1, 0, 1, 'c.pdf'));
    p.applyMoves(catalog, 'quelle');
    final r = await importer.run(p.todo);
    expect((r.versions, r.added, catalog.count), (1, 0, 3));
    p = await plan(changed);
    expect((p.unchanged, p.moves.length, p.gone.length), (2, 0, 1));
    expect((await plan(const [])).empty, isTrue);
    expect((await plan(const [])).gone, isEmpty);
  });

  test('Import: neu, doppelt, neue Fassung, gleicher Name, Fehler; nichts liegt im Klartext', () async {
    final key = ArchiveKeys.randomBytes(32);
    final storage = Directory('${tmp.path}/s');
    final files = _files(storage);
    final catalog = ArchiveCatalog.open('${tmp.path}/catalog.db', await ArchiveKeys.catalogKey(key));
    addTearDown(catalog.close);
    final big = _data((1 << 20) * 2 + 4321, 1);
    final other = _data(5000, 2);
    final broken = _data(100, 9);
    Future<List<PageText>> extract(AblageSource s) async {
      if (s.size == 100) throw StateError('kaputt');
      return const [PageText('Geheimwort Zitronenfalter auf dieser Seite'), PageText('')];
    }

    final importer = ArchiveImporter(catalog, files, key, extract);
    final first = [_file('A/Brief.pdf', big), _file('A/Kopie.pdf', big), _file('Defekt.pdf', broken), _file('Bild.jpg', other)];
    final plan = ArchivePlan.build(catalog, first);
    expect((plan.count(PlanState.fresh), plan.others), (3, 1));
    final r = await importer.run(plan.todo);
    expect((r.added, r.duplicates, r.failed.length), (2, 0, 1));
    expect(catalog.count, 2);
    final doc = catalog.list('A').docs.firstWhere((d) => d.name == 'Brief.pdf');
    // Gleicher Inhalt in anderem Ordner bleibt erhalten, im selben Ordner nicht.
    final copy = await importer.run([_file('B/Brief.pdf', big), _file('A/Brief.pdf', big, source: 'dritte')]);
    expect((copy.added, copy.duplicates), (1, 1));
    catalog.trash([catalog.list('B').docs.single.id], 1);
    expect(catalog.count, 2);
    catalog.restore([catalog.trashed.single.id]);
    expect(catalog.count, 3);
    catalog.trash([catalog.list('B').docs.single.id], 2);
    catalog.forget(catalog.trashed.single.id);
    expect((catalog.count, catalog.trashed.length), (2, 0));
    expect((doc.name, doc.pages, doc.cls), ('Brief.pdf', 2, TextClass.partial));

    // Zweiter Lauf: schon vorhanden.
    final second = ArchivePlan.build(catalog, first);
    expect(second.count(PlanState.present), 2);

    // Gleicher Weg, anderer Inhalt: neue Fassung. Andere Quelle, gleicher Name: „(2)“.
    final changed = _data(7000, 3);
    final r2 = await importer.run([_file('A/Brief.pdf', changed, mod: 2), _file('A/Brief.pdf', other, source: 'zweite')]);
    expect((r2.versions, r2.added), (1, 1));
    final docs = {for (final d in catalog.list('A').docs) d.name: d};
    expect(docs.keys.toSet(), {'Brief.pdf', 'Kopie.pdf', 'Brief (2).pdf'});
    expect(docs['Brief.pdf']!.version, 2);
    // Die alte Fassung bleibt lesbar und zählt weiter als vorhanden.
    expect(catalog.withSha(doc.sha256, 'A').map((d) => d.id), contains(doc.id));
    final oldReader = await files.open(key, doc.blob, big.length);
    expect(await oldReader.read((1 << 20) - 10, 30), big.sublist((1 << 20) - 10, (1 << 20) + 20));
    expect(await oldReader.read(big.length - 5, 100), big.sublist(big.length - 5));

    expect(catalog.reports.length, 3);
    expect(catalog.textSummary()[TextClass.partial]!.docs, 3);
    final meta = await files.readMeta(key, docs['Brief.pdf']!.blob);
    expect((meta['name'], meta['version']), ('Brief.pdf', 2));

    // Weder Inhalte noch Namen noch Text liegen lesbar auf dem Speicher oder im Katalog.
    for (final f in [..._all(storage), File('${tmp.path}/catalog.db'), File('${tmp.path}/catalog.db-wal')]) {
      if (!f.existsSync()) continue;
      final raw = String.fromCharCodes(f.readAsBytesSync());
      expect(raw.contains('Zitronenfalter'), isFalse, reason: f.path);
      expect(raw.contains('Brief.pdf'), isFalse, reason: f.path);
      expect(raw.contains(String.fromCharCodes(big.sublist(0, 64))), isFalse, reason: f.path);
    }
    // Falscher Schlüssel öffnet den Katalog nicht.
    expect(() => ArchiveCatalog.open('${tmp.path}/catalog.db', ArchiveKeys.randomBytes(32)), throwsA(anything));
  });

  test('Sperren schließt Katalog und Leser, ein laufender Import läuft zu Ende', () async {
    final vault = ArchiveVault(Directory('${tmp.path}/intern'), FakeKeystore());
    final storage = Directory('${tmp.path}/s');
    final key = await vault.create(tree: 't', treeName: 'T', pin: '739146', recoveryBytes: ArchiveKeys.randomBytes(32), files: _files(storage), kdf: _kdf);
    final session = ArchiveSession(vault, filesFor: (_) => _files(storage));
    await session.unlock(Uint8List.fromList(key));
    final report = await session.runJob((catalog, files, k) async {
      final importer = ArchiveImporter(catalog, files, k, (_) async => const [PageText('Text auf der ersten Seite')]);
      session.lock();
      expect(session.unlocked, isFalse);
      expect(() => session.key, throwsA(isA<ArchiveLocked>()));
      return importer.run([_file('x.pdf', _data(2000, 4))]);
    });
    expect(report.added, 1);
    await session.unlock(Uint8List.fromList(key));
    final doc = session.catalog.list('').docs.single;

    // Rückweg aus einer Dateiauswahl sperrt nicht, Weggehen sperrt.
    for (final s in [AppLifecycleState.paused, AppLifecycleState.hidden, AppLifecycleState.inactive, AppLifecycleState.resumed]) {
      session.didChangeAppLifecycleState(s);
    }
    expect(session.unlocked, isTrue);
    session.didChangeAppLifecycleState(AppLifecycleState.inactive);
    expect(session.unlocked, isTrue);
    session.didChangeAppLifecycleState(AppLifecycleState.hidden);
    expect(session.unlocked, isFalse);
    await session.unlock(Uint8List.fromList(key));
    final reader = await session.openReader(doc);
    expect((await reader.read(0, 10)).length, 10);
    session.lock();
    await expectLater(reader.read(0, 10), throwsA(isA<AblageException>()));
  });

  test('Abgleich, Sicherungen und Ablage kennen das Archiv nicht', () async {
    for (final path in [
      'lib/data/nextcloud',
      'lib/data/ablage',
      'lib/data/gesamtsicherung.dart',
      'lib/data/gesamtsicherung_service.dart',
      'lib/data/backup.dart',
    ]) {
      final sources = Directory(path).existsSync()
          ? _all(Directory(path))
          : [if (File(path).existsSync()) File(path)];
      for (final f in sources) {
        expect(f.readAsStringSync().contains('data/archive/'), isFalse, reason: f.path);
      }
    }
    // Das Archiv liegt neben der Ablage, nie darin: die Ablage sieht keine seiner Dateien.
    final ablage = Directory('${tmp.path}/Feder-Ablage')..createSync();
    final files = _files(Directory('${tmp.path}/${ArchiveFiles.rootName}'));
    final key = ArchiveKeys.randomBytes(32);
    await files.writeContent(key, 'ab' * 16, BytesSource(_data(10, 1)), await sourceSha256(BytesSource(_data(10, 1))));
    final scan = await AblageStore(DirBackend(ablage), key, useIsolate: false).scan();
    expect((scan.docs.length, scan.orphans.length, scan.unknown.length), (0, 0, 0));
  });
}
