import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:saber/data/ablage/ablage_backend.dart';
import 'package:saber/data/ablage/ablage_remote.dart';
import 'package:saber/data/ablage/ablage_store.dart';
import 'package:saber/data/ablage/ablage_sync.dart';
import 'package:saber/data/net/net_blocked.dart';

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

/// Server im Speicher.
class MemoryRemote implements AblageRemote {
  final files = <String, Uint8List>{};
  NetBlockedException? block;
  int reads = 0;
  int uploads = 0;

  @override
  Future<void> ensure() async {
    if (block != null) throw block!;
  }

  @override
  Future<List<RemoteFile>> list() async => [for (final e in files.entries) RemoteFile(e.key, e.value.length)];

  @override
  Future<Uint8List> read(String name, int offset, int length) async {
    if (block != null) throw block!;
    reads++;
    final b = files[name]!;
    if (offset >= b.length) return Uint8List(0);
    return Uint8List.fromList(b.sublist(offset, (offset + length) > b.length ? b.length : offset + length));
  }

  @override
  Future<void> upload(String name, int size, Future<Uint8List> Function(int, int) reader, {void Function(int, int)? onProgress, bool Function()? cancelled}) async {
    if (block != null) throw block!;
    if (files.containsKey(name)) throw StateError('Datei gibt es schon: $name');
    files[name] = size == 0 ? Uint8List(0) : await reader(0, size);
    uploads++;
  }

  @override
  Future<void> delete(String name) async => files.remove(name);
}

class _Device {
  _Device(this.name, this.remote, {int keySeed = 0, this.keepAll = true, DateTime Function()? clock}) {
    dir = Directory.systemTemp.createTempSync('ablsync');
    backend = DirBackend(Directory('${dir.path}/Feder-Ablage'));
    store = AblageStore(backend, _key(keySeed), useIsolate: false, device: name, clock: clock);
    this.clock = clock ?? DateTime.now;
  }
  final String name;
  final MemoryRemote remote;
  final bool keepAll;
  late final Directory dir;
  late final DirBackend backend;
  late final AblageStore store;
  late final DateTime Function() clock;
  final state = MemorySyncState();

  AblageSync sync({bool? keep}) => AblageSync(store: store, remote: remote, state: state, keepAllLocal: keep ?? keepAll, clock: clock);

  Future<AblageSyncResult> run({bool confirm = false, bool? keep}) => sync(keep: keep).run(confirmDeletes: confirm);

  Future<AblageDoc> add(String n, Uint8List data, {String folder = 'Ordner'}) => store.add(name: n, folder: folder, source: _Mem(data), modified: 1);

  void dispose() => dir.deleteSync(recursive: true);
}

void main() {
  late MemoryRemote server;
  late _Device a;
  late _Device b;
  var now = DateTime(2026, 3, 10, 12);
  DateTime clock() => now;

  setUp(() {
    server = MemoryRemote();
    now = DateTime(2026, 3, 10, 12);
    a = _Device('Tablet', server, clock: clock);
    b = _Device('Handy', server, clock: clock);
  });
  tearDown(() {
    a.dispose();
    b.dispose();
  });

  test('neu angelegtes Dokument kommt auf das zweite Gerät, Inhalt gleich', () async {
    final data = _bytes(3 * 1024 * 1024 + 17);
    final d = await a.add('plan.pdf', data);
    final r = await a.run();
    expect(r.ok, isTrue, reason: r.summary());
    expect(r.uploaded, 2);
    final r2 = await b.run();
    expect(r2.ok, isTrue, reason: r2.summary());
    expect(r2.downloaded, 2);
    final scan = await b.store.scan();
    expect(scan.docs.single.path, 'Ordner/plan.pdf');
    expect(await b.store.readAll(scan.docs.single), data);
    expect(scan.docs.single.id, d.id);
  });

  test('der Server sieht nur Zufallsnamen und keinen Klartext', () async {
    await a.add('geheim-vertrag.pdf', Uint8List.fromList(List.filled(200, 65)), folder: 'Privat');
    await a.run();
    for (final e in server.files.entries) {
      expect(RegExp(r'^[0-9a-f]{32}\.(fab|\d+\.[0-9a-f]{8}\.fam)$').hasMatch(e.key), isTrue, reason: e.key);
      final text = String.fromCharCodes(e.value);
      expect(text.contains('geheim'), isFalse);
      expect(text.contains('Privat'), isFalse);
      expect(text.contains('AAAAAAAA'), isFalse);
    }
  });

  test('zweiter Lauf ohne Änderung tut nichts', () async {
    await a.add('x.txt', _bytes(100));
    await a.run();
    final up = server.uploads;
    final r = await a.run();
    expect(r.uploaded + r.downloaded + r.removedLocal, 0);
    expect(server.uploads, up);
  });

  test('Umbenennen und Verschieben kommen an', () async {
    final d = await a.add('alt.txt', _bytes(50));
    await a.run();
    await b.run();
    now = now.add(const Duration(minutes: 5));
    final renamed = await a.store.rename(d, 'neu.txt');
    await a.store.move(renamed, 'Anderer');
    await a.run();
    await b.run();
    final docs = (await b.store.scan()).docs;
    expect(docs.single.path, 'Anderer/neu.txt');
    expect(docs.single.rev, 3);
  });

  test('Löschen: Papierkorb auf beiden Geräten, Wiederherstellen kommt an', () async {
    final d = await a.add('weg.txt', _bytes(50));
    await a.run();
    await b.run();
    now = now.add(const Duration(minutes: 1));
    await a.store.trash(d);
    await a.run();
    await b.run();
    var scan = await b.store.scan();
    expect(scan.docs, isEmpty);
    expect(scan.trashed.single.name, 'weg.txt');
    now = now.add(const Duration(minutes: 1));
    await b.store.restore(scan.trashed.single);
    await b.run();
    await a.run();
    scan = await a.store.scan();
    expect(scan.docs.single.name, 'weg.txt');
    expect(scan.trashed, isEmpty);
  });

  test('Papierkorb nach 30 Tagen: endgültig weg, auch auf dem Server und dem anderen Gerät', () async {
    final d = await a.add('alt.txt', _bytes(50));
    await a.run();
    await b.run();
    await a.store.trash(d);
    await a.run();
    await b.run();
    expect(server.files.length, 3); // Inhalt + 2 Metas
    now = now.add(const Duration(days: 31));
    final r = await a.run();
    expect(r.purgedRemote, 3, reason: r.summary());
    expect(server.files, isEmpty);
    final rb = await b.run();
    expect(rb.removedLocal, 3, reason: rb.summary());
    expect(await b.backend.list(), isEmpty);
    expect((await b.store.scan()).trashed, isEmpty);
  });

  test('vor Ablauf bleibt der Papierkorb', () async {
    final d = await a.add('alt.txt', _bytes(50));
    await a.store.trash(d);
    await a.run();
    now = now.add(const Duration(days: 29));
    final r = await a.run();
    expect(r.purgedRemote, 0);
    expect((await a.store.scan()).trashed.length, 1);
  });

  test('Konflikt: beide Geräte benennen dasselbe um – beide Fassungen bleiben, auf beiden Geräten gleich', () async {
    final d = await a.add('doc.txt', _bytes(80));
    await a.run();
    await b.run();
    now = now.add(const Duration(hours: 1));
    await a.store.rename(d, 'von-tablet.txt');
    now = now.add(const Duration(minutes: 1));
    final bd = (await b.store.scan()).docs.single;
    await b.store.rename(bd, 'von-handy.txt');
    await a.run();
    await b.run();
    await a.run();
    final sa = await a.store.scan();
    final sb = await b.store.scan();
    expect(sa.docs.length, 2);
    expect(sa.docs.map((x) => x.path).toList(), sb.docs.map((x) => x.path).toList());
    expect(sa.docs.where((x) => x.conflictCopy).length, 1);
    final c = sa.docs.firstWhere((x) => x.conflictCopy);
    expect(c.name, matches(RegExp(r'^von-tablet \(Konflikt Tablet 10\.03\.2026\)\.txt$')));
    expect(sa.docs.firstWhere((x) => !x.conflictCopy).name, 'von-handy.txt');
  });

  test('gleicher Inhalt auf zwei Geräten gleichzeitig gelöscht: kein Konflikt-Dokument', () async {
    final d = await a.add('x.txt', _bytes(80));
    await a.run();
    await b.run();
    now = now.add(const Duration(hours: 1));
    await a.store.trash(d);
    await b.store.trash((await b.store.scan()).docs.single);
    await a.run();
    await b.run();
    await a.run();
    final s = await a.store.scan();
    expect(s.docs, isEmpty);
    expect(s.trashed.length, 1);
  });

  test('Löschen gegen Umbenennen: Dokument bleibt erhalten (nichts geht verloren)', () async {
    final d = await a.add('x.txt', _bytes(80));
    await a.run();
    await b.run();
    now = now.add(const Duration(hours: 1));
    await a.store.trash(d);
    now = now.add(const Duration(minutes: 1));
    await b.store.rename((await b.store.scan()).docs.single, 'y.txt');
    await a.run();
    await b.run();
    await a.run();
    final sa = await a.store.scan();
    // jüngere Fassung (Umbenennen) gewinnt, die Löschung ist im Papierkorb-Zweig kein Dokument-Verlust
    expect(sa.docs.map((x) => x.name), contains('y.txt'));
    expect(await a.store.readAll(sa.docs.first), _bytes(80));
  });

  test('„Nur bei Bedarf laden“: nur die Liste kommt, Inhalt nicht', () async {
    await a.add('gross.bin', _bytes(2 * 1024 * 1024));
    await a.run();
    final c = _Device('Lesemaschine', server, keepAll: false, clock: clock);
    addTearDown(c.dispose);
    final r = await c.run(keep: false);
    expect(r.ok, isTrue, reason: r.summary());
    expect(r.downloaded, 1);
    expect((await c.backend.list()).where((f) => f.name.endsWith('.fab')), isEmpty);
    final strict = await c.store.scan();
    expect(strict.broken, isNotEmpty);
    final lax = await c.store.scan(cloudOnlyOk: true);
    expect(lax.docs.length, 1);
    expect(lax.cloudOnly, 1);
    expect(lax.broken, isEmpty);
    // umschalten auf „alles lokal“ holt den Inhalt nach
    final r2 = await c.run(keep: true);
    expect(r2.downloaded, 1);
    expect(await c.store.readAll((await c.store.scan()).docs.single), _bytes(2 * 1024 * 1024));
  });

  test('manipulierter Server-Inhalt wird abgelehnt und nicht sichtbar', () async {
    await a.add('x.txt', _bytes(3000));
    await a.run();
    final blobName = server.files.keys.firstWhere((n) => n.endsWith('.fab'));
    server.files[blobName] = Uint8List.fromList(server.files[blobName]!)..[100] ^= 1;
    final r = await b.run();
    expect(r.errors, isNotEmpty);
    expect((await b.backend.list()).where((f) => f.name == blobName), isEmpty);
    expect((await b.backend.list()).where((f) => f.name.endsWith('.part')), isEmpty);
    expect((await b.store.scan(cloudOnlyOk: true)).docs, isEmpty, reason: 'Meta wird nicht übernommen, wenn der Inhalt nicht stimmt');
  });

  test('Datei eines fremden Schlüssels wird nicht angenommen', () async {
    await a.add('x.txt', _bytes(300));
    await a.run();
    final other = _Device('Fremd', server, keySeed: 7, clock: clock);
    addTearDown(other.dispose);
    final r = await other.run();
    expect(r.errors, isNotEmpty);
    expect((await other.store.scan()).docs, isEmpty);
  });

  test('angefangener Download wird fortgesetzt', () async {
    await a.add('x.bin', _bytes(5 * 1024 * 1024));
    await a.run();
    final blobName = server.files.keys.firstWhere((n) => n.endsWith('.fab'));
    // halber Download liegt schon als .part vor
    await b.backend.create('$blobName.part', Uint8List.fromList(server.files[blobName]!.sublist(0, 2 * 1024 * 1024)));
    final r = await b.run();
    expect(r.ok, isTrue, reason: r.summary());
    expect(await b.backend.size(blobName), server.files[blobName]!.length);
    expect((await b.backend.list()).where((f) => f.name.endsWith('.part')), isEmpty);
  });

  test('kaputtes .part (zu lang) wird neu geladen', () async {
    await a.add('x.bin', _bytes(500));
    await a.run();
    final blobName = server.files.keys.firstWhere((n) => n.endsWith('.fab'));
    await b.backend.create('$blobName.part', Uint8List(100000));
    final r = await b.run();
    expect(r.ok, isTrue, reason: r.summary());
    expect(await b.store.readAll((await b.store.scan()).docs.single), _bytes(500));
  });

  test('Sicherung gegen Massenlöschung: fehlen viele Dateien auf dem Server, wird nichts gelöscht, bis du bestätigst', () async {
    for (var i = 0; i < 10; i++) {
      await a.add('d$i.txt', _bytes(40, i));
    }
    await a.run();
    await b.run();
    expect((await b.store.scan()).docs.length, 10);
    server.files.clear(); // Server-Ordner versehentlich geleert
    final r = await b.run();
    expect(r.needsConfirm, 20);
    expect((await b.store.scan()).docs.length, 10, reason: 'nichts gelöscht');
    final r2 = await b.run(confirm: true);
    expect(r2.removedLocal, 20);
  });

  test('fehlt auf dem Server nur wenig (normales Aufräumen), wird ohne Rückfrage nachgezogen', () async {
    for (var i = 0; i < 30; i++) {
      await a.add('d$i.txt', _bytes(40, i));
    }
    await a.run();
    await b.run();
    final one = server.files.keys.where((n) => n.endsWith('.fab')).first.substring(0, 32);
    server.files.removeWhere((n, _) => n.startsWith(one));
    final r = await b.run();
    expect(r.needsConfirm, 0);
    expect(r.removedLocal, 2);
    expect((await b.store.scan()).docs.length, 29);
  });

  test('Verliert der Server nur einen Inhalt (Meta bleibt), behält Feder die lokale Kopie und lädt sie neu hoch', () async {
    final d = await a.add('x.txt', _bytes(500));
    await a.run();
    server.files.remove('${d.blob}.fab');
    final r = await a.run();
    expect(r.removedLocal, 0);
    expect(r.uploaded, 1);
    expect(server.files.containsKey('${d.blob}.fab'), isTrue);
    expect(await a.store.readAll((await a.store.scan()).docs.single), _bytes(500));
  });

  test('Datei, die auf dem Server nie war, wird hochgeladen statt gelöscht', () async {
    await a.add('neu.txt', _bytes(40));
    await a.run();
    await a.add('noch-neuer.txt', _bytes(40));
    final r = await a.run();
    expect(r.uploaded, 2);
    expect(r.removedLocal, 0);
  });

  test('Netzsperre: nichts geht verloren, Status „wartet“, später klappt es', () async {
    await a.add('x.txt', _bytes(40));
    server.block = const NetBlockedException('wartet auf WLAN');
    final r = await a.run();
    expect(r.waiting, 'wartet auf WLAN');
    expect(server.files, isEmpty);
    expect((await a.store.scan()).docs.length, 1);
    server.block = null;
    final r2 = await a.run();
    expect(r2.ok, isTrue, reason: r2.summary());
    expect(server.files.length, 2);
  });

  test('Meta ohne Inhalt wird nicht hochgeladen', () async {
    final d = await a.add('x.txt', _bytes(40));
    await a.backend.delete('${d.blob}.fab');
    final r = await a.run();
    expect(r.errors, isNotEmpty);
    expect(server.files.keys.where((n) => n.endsWith('.fam')), isEmpty);
  });

  test('Abbrechen stoppt den Lauf sauber', () async {
    for (var i = 0; i < 4; i++) {
      await a.add('d$i.txt', _bytes(40, i));
    }
    var n = 0;
    final r = await a.sync().run(cancelled: () => ++n > 3);
    expect(r.cancelled, isTrue);
    final r2 = await a.run();
    expect(r2.ok, isTrue, reason: r2.summary());
    expect(server.files.length, 8);
  });

  test('Papierkorb-Tage lassen sich einstellen', () async {
    final d = await a.add('x.txt', _bytes(40));
    await a.store.trash(d);
    await a.run();
    now = now.add(const Duration(days: 8));
    final s = AblageSync(store: a.store, remote: server, state: a.state, keepAllLocal: true, trashDays: 7, clock: clock);
    final r = await s.run();
    expect(r.purgedRemote, 3);
  });

  group('Server-Antwort lesen', () {
    test('PROPFIND: Dateien mit Größe, Ordner entfallen', () {
      const xml = '''<?xml version="1.0"?>
<d:multistatus xmlns:d="DAV:">
<d:response><d:href>/remote.php/dav/files/u/Feder-Ablage/</d:href><d:propstat><d:prop><d:resourcetype><d:collection/></d:resourcetype></d:prop></d:propstat></d:response>
<d:response><d:href>/remote.php/dav/files/u/Feder-Ablage/ab%20cd.fab</d:href><d:propstat><d:prop><d:getcontentlength>1234</d:getcontentlength><d:resourcetype/></d:prop></d:propstat></d:response>
<d:response><d:href>/remote.php/dav/files/u/Feder-Ablage/00001</d:href><d:propstat><d:prop><d:getcontentlength>7</d:getcontentlength></d:prop></d:propstat></d:response>
</d:multistatus>''';
      final l = NcRemote.parsePropfind(xml);
      expect(l.map((e) => '${e.name}:${e.size}').toList(), ['ab cd.fab:1234', '00001:7']);
    });
  });
}
