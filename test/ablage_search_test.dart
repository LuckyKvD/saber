import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:saber/data/ablage/ablage_backend.dart';
import 'package:saber/data/ablage/ablage_import.dart';
import 'package:saber/data/ablage/ablage_search.dart';
import 'package:saber/data/ablage/ablage_store.dart';
import 'package:saber/data/ablage/ablage_sync.dart';

import 'ablage_sync_test.dart' show MemoryRemote;

Uint8List _key([int seed = 0]) => Uint8List.fromList([for (var i = 0; i < 32; i++) (i + seed) & 255]);
Uint8List _u(String s) => Uint8List.fromList(utf8.encode(s));

Uint8List _zip(Map<String, String> files) {
  final a = Archive();
  for (final e in files.entries) {
    final b = utf8.encode(e.value);
    a.addFile(ArchiveFile(e.key, b.length, b));
  }
  return Uint8List.fromList(ZipEncoder().encode(a));
}

void main() {
  group('Text aus Dateien', () {
    test('Textdateien und Markup', () async {
      expect(await AblageTextExtractor.extract('a.txt', _u('Hallo   Welt\n\n\nZweite Zeile')), 'Hallo Welt\nZweite Zeile');
      expect(await AblageTextExtractor.extract('a.html', _u('<html><style>x{}</style><body><p>Rechnung &amp; Beleg</p></body></html>')), 'Rechnung & Beleg');
    });

    test('Feder-Dokument und Feder-Tabelle', () async {
      final doc = jsonEncode({
        'd': [
          {'insert': 'Kündigung der Versicherung\n'},
          {'insert': {'image': 'xyz'}},
          {'insert': 'zum Jahresende', 'attributes': {'bold': true}},
        ],
      });
      final t = await AblageTextExtractor.extract('x.fdoc', _u(doc));
      expect(t, contains('Kündigung der Versicherung'));
      expect(t, contains('zum Jahresende'));
      expect(t, isNot(contains('xyz')));
      final tab = jsonEncode({
        's': [
          {
            'n': 'Haushalt',
            'c': [
              [1, 0, 'Strom'],
              [0, 0, 'Posten'],
              [1, 1, '=SUM(A1)'],
              [0, 1, 'Miete'],
            ],
          },
        ],
      });
      final s = await AblageTextExtractor.extract('x.ftab', _u(tab));
      expect(s, contains('Haushalt'));
      expect(s, contains('Posten Strom'));
      expect(s, contains('Miete'));
      expect(s, isNot(contains('SUM')));
    });

    test('Word, Excel, Präsentationen, OpenDocument', () async {
      final docx = _zip({'word/document.xml': '<w:document xmlns:w="w"><w:body><w:p><w:r><w:t>Mietvertrag Müller</w:t></w:r></w:p><w:p><w:r><w:t>Kaution</w:t></w:r></w:p></w:body></w:document>'});
      expect(await AblageTextExtractor.extract('a.docx', docx), 'Mietvertrag Müller\nKaution');
      final xlsx = _zip({
        'xl/sharedStrings.xml': '<sst><si><t>Rechnungsnummer</t></si><si><t>Zahnarzt</t></si></sst>',
        'xl/workbook.xml': '<workbook><sheets><sheet name="Ausgaben"/></sheets></workbook>',
      });
      final x = await AblageTextExtractor.extract('a.xlsx', xlsx);
      expect(x, contains('Rechnungsnummer'));
      expect(x, contains('Zahnarzt'));
      expect(x, contains('Ausgaben'));
      final pptx = _zip({'ppt/slides/slide1.xml': '<p:sld xmlns:a="a" xmlns:p="p"><a:p><a:r><a:t>Quartalsbericht</a:t></a:r></a:p></p:sld>'});
      expect(await AblageTextExtractor.extract('a.pptx', pptx), 'Quartalsbericht');
      final odt = _zip({'content.xml': '<office:document-content xmlns:office="o" xmlns:text="t"><text:p>Gutachten Dach</text:p></office:document-content>'});
      expect(await AblageTextExtractor.extract('a.odt', odt), 'Gutachten Dach');
    });

    test('PDF nur mit Leser, Bilder gar nicht, kaputte Zip wirft nicht ins Leere', () async {
      expect(await AblageTextExtractor.extract('a.pdf', _u('x')), isNull);
      expect(await AblageTextExtractor.extract('a.pdf', _u('x'), pdf: (b) async => '  Vertrag  Nr. 5 '), 'Vertrag Nr. 5');
      expect(await AblageTextExtractor.extract('a.jpg', _u('x')), isNull);
      expect(AblageTextExtractor.supports('a.JPG'), isFalse);
      expect(AblageTextExtractor.supports('a.PDF'), isTrue);
    });
  });

  group('Suchindex', () {
    late Directory tmp;
    late AblageStore store;
    late DirBackend backend;
    setUp(() {
      tmp = Directory.systemTemp.createTempSync('ablsearch');
      backend = DirBackend(Directory('${tmp.path}/Feder-Ablage'));
      store = AblageStore(backend, _key(), useIsolate: false, indexFile: File('${tmp.path}/ablage_index.fai'));
    });
    tearDown(() => tmp.deleteSync(recursive: true));

    Future<AblageDoc> put(String name, String text, {String folder = ''}) => store.add(name: name, folder: folder, source: BytesSource(_u(text)), modified: 1);

    test('findet Inhalte, ignoriert Umlaute und Schreibweise, UND-Suche, Namen zählen mehr', () async {
      await put('einkauf.txt', 'Milch, Brötchen und Käse');
      await put('urlaub.txt', 'Hotel in Bayern, Brötchen inklusive', folder: 'Reisen');
      await put('brot.txt', 'nichts');
      final idx = AblageSearchIndex(File('${tmp.path}/ablage_search.fai'), _key());
      final r = await idx.update(store, await store.scan());
      expect(r.indexed, 3);
      var hits = await idx.search('BROTCHEN');
      expect(hits.length, 2);
      expect(hits.first.snippet, contains('Brötchen'));
      hits = await idx.search('brötchen käse');
      expect(hits.length, 1);
      hits = await idx.search('brot');
      expect(hits.first.inName, isTrue); // brot.txt: Name vor Inhalt
      expect(await idx.search('gibtesnicht'), isEmpty);
      expect(await idx.search('   '), isEmpty);
    });

    test('Umlaut-Schreibweisen gelten als gleich (ä = ae, ß = ss)', () async {
      await put('a.txt', 'Herr Müller wohnt in der Hauptstraße');
      await put('b.txt', 'Frau Mueller wohnt an der Hauptstrasse');
      final idx = AblageSearchIndex(File('${tmp.path}/ablage_search.fai'), _key());
      await idx.update(store, await store.scan());
      for (final q in ['müller', 'mueller', 'muller', 'MÜLLER']) {
        expect((await idx.search(q)).length, 2, reason: q);
      }
      for (final q in ['hauptstraße', 'hauptstrasse']) {
        expect((await idx.search(q)).length, 2, reason: q);
      }
      final hit = (await idx.search('mueller')).first;
      expect(hit.snippet, anyOf(contains('Müller'), contains('Mueller')));
    });

    test('unscharfe Suche: Tippfehler ab 5 Buchstaben, genaue Treffer zuerst', () async {
      await put('a.txt', 'Die Rechnung für den Zahnarzt liegt bei');
      await put('b.txt', 'Kündigungsschreiben Versicherung');
      final idx = AblageSearchIndex(File('${tmp.path}/ablage_search.fai'), _key());
      await idx.update(store, await store.scan());
      var hits = await idx.search('Rechnnug'); // Buchstaben vertauscht
      expect(hits.length, 1);
      expect(hits.single.fuzzy, isTrue);
      expect(hits.single.snippet, contains('Rechnung'));
      hits = await idx.search('Versicherng'); // Buchstabe fehlt
      expect(hits.single.fuzzy, isTrue);
      expect(await idx.search('Rechnnug', fuzzy: false), isEmpty);
      expect(await idx.search('Zahn'), isNotEmpty); // kurze Wörter nur genau
      expect(await idx.search('Zahm'), isEmpty);
      hits = await idx.search('rechnung');
      expect(hits.single.fuzzy, isFalse);
      expect(AblageSearchIndex.distance('rechnung', 'rechnnug', 2), 1);
      expect(AblageSearchIndex.distance('abc', 'xyzxyz', 2), 3);
    });

    test('Index ist verschlüsselt, überlebt Neustart, falscher Schlüssel baut neu auf', () async {
      await put('geheim.txt', 'Zugangscode Blaubeere');
      final f = File('${tmp.path}/ablage_search.fai');
      final idx = AblageSearchIndex(f, _key());
      await idx.update(store, await store.scan());
      final raw = f.readAsBytesSync();
      expect(utf8.decode(raw, allowMalformed: true), isNot(contains('Blaubeere')));
      expect(utf8.decode(raw, allowMalformed: true), isNot(contains('geheim')));
      final again = AblageSearchIndex(f, _key());
      expect((await again.search('blaubeere')).length, 1);
      final other = AblageSearchIndex(f, _key(7));
      expect(await other.search('blaubeere'), isEmpty);
      expect(await other.size, 0);
    });

    test('nur Neues wird gelesen, Änderungen und Papierkorb wirken', () async {
      final a = await put('a.txt', 'erste Fassung Apfel');
      final b = await put('b.txt', 'Birne');
      final idx = AblageSearchIndex(File('${tmp.path}/ablage_search.fai'), _key());
      await idx.update(store, await store.scan());
      var r = await idx.update(store, await store.scan());
      expect(r.indexed, 0);
      expect(r.unchanged, 2);
      await store.replaceContent(a, BytesSource(_u('zweite Fassung Zitrone')), modified: 2);
      r = await idx.update(store, await store.scan());
      expect(r.indexed, 1);
      expect(await idx.search('apfel'), isEmpty);
      expect((await idx.search('zitrone')).length, 1);
      await store.trash(b);
      await idx.update(store, await store.scan());
      expect(await idx.search('birne'), isEmpty);
    });

    test('Bild nur über den Namen, PDF ohne Textebene wird gezählt', () async {
      await put('foto.jpg', 'binär');
      await put('scan.pdf', 'x');
      final idx = AblageSearchIndex(File('${tmp.path}/ablage_search.fai'), _key());
      final r = await idx.update(store, await store.scan(), pdf: (b) async => '');
      expect(r.noText, 2);
      expect(r.scanned, 1);
      expect(await idx.scannedCount(), 1);
      expect((await idx.search('foto')).length, 1);
      expect((await idx.search('scan')).length, 1);
    });

    test('kaputte Datei bricht den Lauf nicht ab', () async {
      await put('kaputt.docx', 'kein zip');
      await put('gut.txt', 'Rosine');
      final idx = AblageSearchIndex(File('${tmp.path}/ablage_search.fai'), _key());
      final r = await idx.update(store, await store.scan());
      expect(r.failed, 1);
      expect((await idx.search('rosine')).length, 1);
    });
  });

  group('Alte Fassungen aufräumen', () {
    late Directory tmp;
    late AblageStore store;
    late DirBackend backend;
    var now = DateTime(2026, 1, 1);
    setUp(() {
      now = DateTime(2026, 1, 1);
      tmp = Directory.systemTemp.createTempSync('abloldv');
      backend = DirBackend(Directory('${tmp.path}/Feder-Ablage'));
      store = AblageStore(backend, _key(), useIsolate: false, clock: () => now);
    });
    tearDown(() => tmp.deleteSync(recursive: true));

    Future<AblageDoc> edit(AblageDoc d, String t, int addDays) {
      now = now.add(Duration(days: addDays));
      return store.replaceContent(d, BytesSource(_u(t)), modified: 5);
    }

    test('nur Fassungen, die länger als 60 Tage ersetzt sind; aktuelle bleibt', () async {
      var d = await store.add(name: 'a.txt', folder: '', source: BytesSource(_u('v1')), modified: 1);
      final b1 = d.blob;
      d = await edit(d, 'v2', 10); // v1 ersetzt am Tag 10
      final b2 = d.blob;
      d = await edit(d, 'v3', 10); // v2 ersetzt am Tag 20
      now = DateTime(2026, 1, 1).add(const Duration(days: 75)); // v1: 65 Tage, v2: 55 Tage
      final scan = await store.scan();
      final old = await store.oldVersions(scan);
      expect([for (final o in old) o.file], ['$b1.fab']);
      expect(old.single.docName, 'a.txt');
      expect(old.single.size, greaterThan(0));
      expect(old.any((o) => o.file == '$b2.fab' || o.file == '${d.blob}.fab'), isFalse);
      now = DateTime(2026, 1, 1).add(const Duration(days: 100));
      final later = await store.oldVersions(await store.scan());
      expect(later.length, 2);
      expect(later.any((o) => o.file == '${d.blob}.fab'), isFalse);
    });

    test('Papierkorb und frische Dokumente: nichts', () async {
      var d = await store.add(name: 'a.txt', folder: '', source: BytesSource(_u('v1')), modified: 1);
      d = await edit(d, 'v2', 1);
      now = now.add(const Duration(days: 90));
      await store.trash(d);
      expect(await store.oldVersions(await store.scan()), isEmpty);
      expect(await store.oldVersions(await store.scan(), days: 0), isEmpty);
    });

    test('nach dem Löschen sind Dokument und Scan unversehrt', () async {
      var d = await store.add(name: 'a.txt', folder: '', source: BytesSource(_u('v1')), modified: 1);
      d = await edit(d, 'v2', 1);
      now = now.add(const Duration(days: 90));
      final old = await store.oldVersions(await store.scan());
      expect(old.length, 1);
      await backend.delete(old.single.file);
      final scan = await store.scan();
      expect(scan.docs.length, 1);
      expect(scan.broken, isEmpty);
      expect(scan.orphans, isEmpty);
      expect(utf8.decode(await store.readAll(scan.docs.single)), 'v2');
      expect(await store.oldVersions(scan), isEmpty);
    });

    test('Abgleich: Server und Gerät löschen gemeinsam, nichts wird neu geladen', () async {
      final remote = MemoryRemote();
      final state = MemorySyncState();
      var d = await store.add(name: 'a.txt', folder: '', source: BytesSource(_u('v1')), modified: 1);
      d = await edit(d, 'v2', 1);
      AblageSync mk() => AblageSync(store: store, remote: remote, state: state, keepAllLocal: true, clock: () => now);
      await mk().run();
      now = now.add(const Duration(days: 90));
      final old = await store.oldVersions(await store.scan());
      expect(old.length, 1);
      final r = await mk().removeOldVersions([for (final o in old) o.file]);
      expect(r.removed, 1);
      expect(r.errors, isEmpty);
      expect(remote.files.containsKey(old.single.file), isFalse);
      expect(File('${tmp.path}/Feder-Ablage/${old.single.file}').existsSync(), isFalse);
      final again = await mk().run();
      expect(again.downloaded, 0);
      expect(again.uploaded, 0);
      expect(File('${tmp.path}/Feder-Ablage/${old.single.file}').existsSync(), isFalse);
    });

    test('schlägt das Löschen auf dem Server fehl, bleibt die lokale Datei', () async {
      final remote = _FailingDelete();
      final state = MemorySyncState();
      var d = await store.add(name: 'a.txt', folder: '', source: BytesSource(_u('v1')), modified: 1);
      d = await edit(d, 'v2', 1);
      AblageSync mk() => AblageSync(store: store, remote: remote, state: state, keepAllLocal: true, clock: () => now);
      await mk().run();
      now = now.add(const Duration(days: 90));
      final old = await store.oldVersions(await store.scan());
      final r = await mk().removeOldVersions([for (final o in old) o.file]);
      expect(r.removed, 0);
      expect(r.errors.length, 1);
      expect(File('${tmp.path}/Feder-Ablage/${old.single.file}').existsSync(), isTrue);
    });
  });
}

class _FailingDelete extends MemoryRemote {
  @override
  Future<void> delete(String name) async => throw StateError('Server sagt nein');
}
