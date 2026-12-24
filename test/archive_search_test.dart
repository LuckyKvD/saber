// Suche im Archiv: Eingabe, Umlaute, Wortteile, Tippfehler, Namensliste,
// eigener Isolate und Messung mit 20.000 erzeugten Dokumenten.
import 'dart:async';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:saber/data/ablage/ablage_search.dart';
import 'package:saber/data/archive/archive_catalog.dart';
import 'package:saber/data/archive/archive_keys.dart';
import 'package:saber/data/archive/archive_names.dart';
import 'package:saber/data/archive/archive_query.dart';
import 'package:saber/data/archive/archive_search.dart';
import 'package:saber/data/archive/archive_search_service.dart';
import 'package:saber/data/archive/archive_text.dart';

ArchiveDoc _doc(String id, String name, {String folder = '', int modified = 0, TextClass cls = TextClass.full, int version = 1}) => ArchiveDoc(
  id: id,
  blob: '$id-$version',
  folder: folder,
  name: name,
  size: 1,
  sha256: '$id-$version',
  modified: modified,
  added: 0,
  pages: 2,
  withText: cls == TextClass.none ? 0 : 2,
  cls: cls,
  version: version,
);

List<PageText> _pages(List<String> texts) => [for (final t in texts) PageText(t)];

void _indexAll(ArchiveSearchEngine e) {
  while (e.indexPending() > 0) {}
}

void main() {
  late Directory tmp;
  setUp(() => tmp = Directory.systemTemp.createTempSync('suche'));
  tearDown(() => tmp.deleteSync(recursive: true));

  final key = Uint8List.fromList(List.generate(32, (i) => i));

  ArchiveCatalog sample() {
    final c = ArchiveCatalog.open('${tmp.path}/c.db', key);
    c.put(_doc('a', 'Schreiben Vermieter.pdf', folder: 'Wohnung', modified: 1000), _pages(['Hiermit folgt die Mietkündigung zum Jahresende.', 'Die Kaution zahlen Sie zurück.']));
    c.put(_doc('b', 'Kündigung Strom.pdf', folder: 'Verträge', modified: 3000), _pages(['Vertrag beim Versorger.', 'Grüße aus Köln']));
    c.put(_doc('c', 'Rechnung 2024-001.pdf', folder: 'Rechnungen/2024', modified: 2000), _pages(['Rechnungsbetrag für die Heizung, zahlbar sofort.']));
    c.put(_doc('d', 'Urlaubsfoto Heizung.pdf', modified: 4000, cls: TextClass.none), _pages(['', '']));
    return c;
  }

  test('Eingabe: Wörter, genaue Folge, Ausschluss', () {
    final q = ArchiveQuery.parse('Miete "zum Jahresende" -Kaution 2024-001');
    expect(q.words, ['miete']);
    expect(q.phrases, [
      ['zum', 'jahresende'],
      ['2024', '001'],
    ]);
    expect(q.without, [
      ['kaution'],
    ]);
    expect(ArchiveQuery.parse('  "" - ').isEmpty, isTrue);
  });

  test('Eingabe: ODER, NICHT, Plus', () {
    final q = ArchiveQuery.parseAll('Miete+Garten ODER Pacht NICHT Kaution | -alt Zins');
    expect([for (final g in q) g.words], [
      ['miete', 'garten'],
      ['pacht'],
      ['zins'],
    ]);
    expect(q[1].without, [
      ['kaution'],
    ]);
    expect(q[2].without, [
      ['alt'],
    ]);
    expect(ArchiveQuery.parseAll('a UND b').single.words, ['a', 'b']);
  });

  test('Datum aus dem Dateinamen', () {
    expect(dateInName('2024-03-05 Rechnung.pdf'), DateTime(2024, 3, 5));
    expect(dateInName('Scan_20240305_1.pdf'), DateTime(2024, 3, 5));
    expect(dateInName('Brief 5.3.2024.pdf'), DateTime(2024, 3, 5));
    expect(dateInName('Nummer 120240305.pdf'), isNull);
    expect(dateInName('2024-02-31.pdf'), isNull);
  });

  test('Vereinfachter Text findet zurück ins Original', () {
    for (final s in ['Größe und Straße', 'Müller-Lüdenscheidt, Aussicht', 'ẞ İstanbul Äpfel 😀 Öl']) {
      expect(Folded.of(s).text, AblageSearchIndex.fold(s));
    }
    const text = 'Die Mietkündigung, fristgerecht.';
    final r = Folded.of(text).ranges([AblageSearchIndex.fold('kuendigung')]).single;
    expect(text.substring(r.start, r.end), 'kündigung');
    const broken = 'zum\n Jahresende';
    final p = Folded.of(broken).ranges(['zum jahresend']).single;
    expect(broken.substring(p.start, p.end), 'zum\n Jahresend');
  });

  test('Wortteile, Umlaute, Wörter über Seiten, Folge, Ausschluss, Tippfehler', () {
    final c = sample();
    final e = ArchiveSearchEngine(c.db);
    _indexAll(e);
    List<String> ids(String q, {ArchiveSort sort = ArchiveSort.best}) => [for (final h in e.search(ArchiveRequest(q, sort: sort)).hits) h.id];

    // Namenstreffer vor Inhaltstreffern.
    expect(ids('kündigung'), ['b', 'a']);
    expect(ids('kuendigung'), ['b', 'a']);
    expect(ids('miet kaution'), ['a']);
    expect(ids('"zum jahresende"'), ['a']);
    expect(ids('"jahresende zum"'), isEmpty);
    expect(ids('kündigung -kaution'), ['b']);
    expect(ids('koln'), ['b']);
    expect(ids('2024-001'), ['c']);
    expect(ids('heizung', sort: ArchiveSort.newest), ['d', 'c']);
    expect(ids('heizung', sort: ArchiveSort.name), ['c', 'd']);
    expect(ids('rechnugsbetrag'), ['c']);
    expect(e.search(const ArchiveRequest('rechnugsbetrag')).hits.single.fuzzy, isTrue);
    expect(ids('gibtesnicht'), isEmpty);
    expect(e.search(const ArchiveRequest('gibtesnicht')).nameOnly, 1);

    final hit = e.search(const ArchiveRequest('kaution')).hits.single;
    expect(hit.page, 2);
    expect(hit.snippet.substring(hit.marks.single.start, hit.marks.single.end), 'Kaution');
    expect(e.hitPages('a', hit.terms), [2]);
    c.close();
  });

  test('Filter nach Ordner, Zeitraum und „ohne Text“', () {
    final c = sample();
    final e = ArchiveSearchEngine(c.db);
    _indexAll(e);
    expect([for (final h in e.search(const ArchiveRequest('heizung', folder: 'Rechnungen')).hits) h.id], ['c']);
    expect([for (final h in e.search(const ArchiveRequest('kündigung', from: 2000)).hits) h.id], ['b']);
    expect([for (final h in e.search(const ArchiveRequest('kündigung', to: 2000)).hits) h.id], ['a']);
    expect([for (final h in e.search(const ArchiveRequest('', noText: true)).hits) h.id], ['d']);
    c.close();
  });

  test('Neue Fassung ersetzt den alten Eintrag im Index', () {
    final c = sample();
    final e = ArchiveSearchEngine(c.db);
    _indexAll(e);
    c.put(_doc('a', 'Schreiben Vermieter.pdf', folder: 'Wohnung', version: 2), _pages(['Jetzt steht hier Nebenkostenabrechnung.']));
    expect(e.pending, 1);
    _indexAll(e);
    expect(e.search(const ArchiveRequest('kaution', fuzzy: false)).hits, isEmpty);
    expect(e.search(const ArchiveRequest('nebenkosten')).hits.single.id, 'a');
    c.close();
  });

  test('Ein Archiv aus der ersten Version wird nachträglich durchsuchbar', () {
    var c = sample();
    c.db.execute('DROP TABLE fts; DROP TABLE fmap; DROP TABLE words; PRAGMA user_version = 1;');
    c.close();
    c = ArchiveCatalog.open('${tmp.path}/c.db', key);
    final e = ArchiveSearchEngine(c.db);
    expect(e.pending, 4);
    _indexAll(e);
    expect(e.search(const ArchiveRequest('kaution')).hits.single.id, 'a');
    c.close();
  });

  test('Suche im eigenen Isolate: baut den Index und antwortet', () async {
    sample().close();
    final s = await ArchiveSearchService.start('${tmp.path}/c.db', key);
    final done = Completer<ArchiveResult>();
    s.search(const ArchiveRequest('vermieter'), (r) {
      if (r.complete && !done.isCompleted) done.complete(r);
    });
    expect((await done.future).hits.single.id, 'a');
    final content = Completer<ArchiveResult>();
    Future<void>.delayed(const Duration(milliseconds: 500), () {
      s.search(const ArchiveRequest('kaution'), (r) {
        if (r.complete && !content.isCompleted) content.complete(r);
      });
    });
    expect((await content.future).hits.single.id, 'a');
    expect(await s.hitPages('a', ['kaution']), [2]);
    s.close();
  });

  test('Im Index und in der Datenbank steht kein Klartext', () {
    final c = sample();
    _indexAll(ArchiveSearchEngine(c.db));
    for (final f in tmp.listSync().whereType<File>()) {
      final raw = String.fromCharCodes(f.readAsBytesSync()).toLowerCase();
      expect(raw.contains('kaution') || raw.contains('vermieter'), isFalse, reason: f.path.split('/').last);
    }
    c.close();
  });

  test('Namensliste: nur mit dem Hauptschlüssel lesbar; dieser öffnet weder Index noch Dokumente', () async {
    sample().close();
    final master = List.generate(32, (i) => 200 - i);
    final file = File('${tmp.path}/names.bin');
    await ArchiveNames(file, () async => master).write(const [ArchiveName('a', 'Schreiben Vermieter.pdf', 'Wohnung'), ArchiveName('b', 'Kündigung Strom.pdf', 'Verträge')]);
    expect(String.fromCharCodes(file.readAsBytesSync()).contains('Vermieter'), isFalse);
    final read = await ArchiveNames(file, () async => master).read();
    expect(ArchiveNames.match(read, 'kuendigung').single.id, 'b');
    expect(ArchiveNames.match(read, 'wohnung').single.id, 'a');
    expect(ArchiveNames.match(read, 'schreiben -wohnung'), isEmpty);
    expect(await ArchiveNames(file, () async => List.filled(32, 1)).read(), isEmpty);
    expect(await ArchiveNames(file, () async => null).read(), isEmpty);
    expect(() => ArchiveCatalog.open('${tmp.path}/c.db', master), throwsA(anything));
    final fromMaster = await ArchiveKeys.catalogKey(Uint8List.fromList(master));
    expect(() => ArchiveCatalog.open('${tmp.path}/c.db', fromMaster), throwsA(anything));
  });

  test('Messung mit 20.000 erzeugten Dokumenten', () {
    final random = Random(7);
    const syllables = ['ab', 'ren', 'tung', 'miet', 'ver', 'trag', 'kos', 'ten', 'bau', 'amt', 'geld', 'haus', 'zin', 'plan', 'lich', 'ung', 'ste', 'uer', 'mel', 'dor'];
    final words = [
      for (var i = 0; i < 40000; i++) [for (var k = 0; k < 2 + random.nextInt(3); k++) syllables[random.nextInt(syllables.length)]].join(),
    ];
    String page() => [for (var i = 0; i < 180; i++) words[(pow(random.nextDouble(), 3) * words.length).floor()]].join(' ');

    final path = '${tmp.path}/gross.db';
    final c = ArchiveCatalog.open(path, key);
    c.db.execute('BEGIN');
    final doc = c.db.prepare('INSERT INTO docs VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)');
    final text = c.db.prepare('INSERT INTO pages VALUES (?, ?, ?)');
    for (var i = 0; i < 20000; i++) {
      doc.execute(['d$i', 'b$i', 'Ordner ${i % 50}', '${words[i % words.length]} $i.pdf', 1, 's$i', i, i, 3, 3, TextClass.full.index, 1]);
      for (var p = 1; p <= 3; p++) {
        text.execute(['d$i', p, p == 2 && i == 17000 ? '${page()} sondermerkmal' : page()]);
      }
    }
    doc.close();
    text.close();
    c.db.execute('COMMIT');

    final e = ArchiveSearchEngine(c.db);
    final build = Stopwatch()..start();
    _indexAll(e);
    build.stop();
    c.db.execute('PRAGMA wal_checkpoint(TRUNCATE)');

    final times = <String, int>{};
    ArchiveResult run(String label, String q) {
      final watch = Stopwatch()..start();
      final r = e.search(ArchiveRequest(q));
      times[label] = watch.elapsedMilliseconds;
      return r;
    }

    run('erste Suche', words[5]);
    expect(run('Name', '19999').hits, isNotEmpty);
    expect(run('seltenes Wort', 'sondermerkmal').hits.single.page, 2);
    run('häufiges Wort', words[0]);
    run('zwei Wörter', '${words[0]} ${words[1]}');
    run('Wortteil', 'miet');
    run('Folge', '"${words[0]} ${words[1]}"');
    run('Tippfehler', 'sondermerkmall');
    // ignore: avoid_print
    print(
      'MESSUNG 20000 Dokumente: Indexaufbau ${build.elapsed.inSeconds} s, Datenbank mit Texten und Index ${File(path).lengthSync() ~/ (1024 * 1024)} MB, '
      'Wörter ${c.db.select('SELECT count(*) FROM words').first.columnAt(0)}, Zeiten (ms) $times',
    );
    c.close();
  }, timeout: const Timeout(Duration(minutes: 9)));
}
