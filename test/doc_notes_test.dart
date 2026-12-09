import 'package:flutter_test/flutter_test.dart';
import 'package:saber/data/doc_export.dart';
import 'package:saber/data/doc_layout.dart';
import 'package:saber/data/doc_toc.dart';
import 'package:saber/data/documents.dart';

List<dynamic> withNotes() => [
  {'insert': 'Erster Absatz mit Fußnote'},
  {'insert': {docFootnoteEmbed: 'Quelle A'}},
  {'insert': ' und mehr Text.\n'},
  {'insert': 'Zweiter Absatz'},
  {'insert': {docFootnoteEmbed: 'Quelle B'}},
  {'insert': '.\n'},
];

void main() {
  group('Fußnoten', () {
    test('Modell: Marke wird zum Lauf mit Text', () {
      final ps = parseDelta(withNotes());
      expect(ps[0].runs.where((r) => r.fn != null).single.fn, 'Quelle A');
      expect(ps[1].runs.where((r) => r.fn != null).single.fn, 'Quelle B');
    });

    test('Layout: nummeriert in Reihenfolge, Notizen stehen auf der Seite', () {
      final l = DocLayout.build(FederDoc(delta: withNotes()));
      expect(l.paras[0].fnNos, [1]);
      expect(l.paras[1].fnNos, [2]);
      final pg = l.pages.first;
      expect(pg.notes.map((n) => n.no), [1, 2]);
      expect(pg.noteH, greaterThan(fnSep));
      expect(l.notesTop(0), lessThan(l.bottomOf(0)));
    });

    test('Layout: Text und Fußnote landen zusammen auf einer Seite', () {
      final ops = <dynamic>[];
      for (var i = 0; i < 70; i++) {
        ops.add({'insert': 'Zeile $i'});
        if (i % 10 == 5) ops.add({'insert': {docFootnoteEmbed: 'Anmerkung $i mit etwas mehr Text'}});
        ops.add({'insert': '\n'});
      }
      final l = DocLayout.build(FederDoc(delta: ops));
      expect(l.pages.length, greaterThan(1));
      var total = 0;
      for (var pg = 0; pg < l.pages.length; pg++) {
        final page = l.pages[pg];
        total += page.notes.length;
        // Text endet über dem Fußnotenblock
        if (page.notes.isNotEmpty) {
          for (final part in page.parts) {
            expect(part.y + part.height, lessThanOrEqualTo(l.notesTop(pg) + 0.5));
          }
        }
      }
      expect(total, 7);
    });

    test('docx: Rundlauf behält Fußnotentexte', () {
      final parts = DocxExport.parts(FederDoc(delta: withNotes()));
      expect(parts.containsKey('word/footnotes.xml'), isTrue);
      final xml = String.fromCharCodes(parts['word/footnotes.xml']!);
      expect(xml, contains('Quelle A'));
      expect(xml, contains('Quelle B'));
      final doc = String.fromCharCodes(parts['word/document.xml']!);
      expect('footnoteReference'.allMatches(doc).length, 2);
    });
  });

  group('Stichwortverzeichnis', () {
    List<dynamic> marked() => [
      {'insert': 'Einleitung'},
      {'insert': {docIndexEmbed: 'Zebra'}},
      {'insert': '\n'},
      {'insert': 'Text mit Ärger'},
      {'insert': {docIndexEmbed: 'Ärger'}},
      {'insert': ' und Apfel'},
      {'insert': {docIndexEmbed: 'apfel'}},
      {'insert': {docIndexEmbed: 'Apfel'}},
      {'insert': '\n'},
    ];

    test('Sortierung ohne Umlaute und Groß-/Kleinschreibung', () {
      expect(DocIndex.sortKey('Ärger'), 'arger');
      final ms = DocToc.lines(marked());
      final m = DocIndex.marks(ms);
      expect(m.length, 4);
      final es = DocIndex.entries(m, {0: 1, 1: 2});
      expect([for (final e in es) e.$1], ['apfel', 'Ärger', 'Zebra']);
      expect(es.last.$2, [1]);
      expect(DocIndex.pagesText([7, 3, 7, 12]), '3, 7, 12');
    });

    test('rebuild fügt das Verzeichnis ein und ist beim Aktualisieren stabil', () {
      final doc = FederDoc(delta: marked());
      final next = DocIndex.rebuild(doc, insertAtLine: 0);
      expect(DocIndex.exists(next), isTrue);
      final ls = DocToc.lines(next);
      final count = int.parse('${(ls.first.first['insert'] as Map)[docIndexListEmbed]}');
      expect(count, 3);
      expect(DocToc.lines(next)[1].first['insert'] as String, startsWith('apfel ...'));
      final again = DocIndex.rebuild(doc.withDelta(next));
      expect(DocToc.lines(again).length, ls.length);
      // Marken im Verzeichnis zählen nicht doppelt
      expect(DocIndex.marks(DocToc.lines(again)).length, 4);
    });

    test('docx: Stichwort wird zum XE-Feld, Verzeichniszeile bekommt Tabulator', () {
      final next = DocIndex.rebuild(FederDoc(delta: marked()), insertAtLine: 0);
      final parts = DocxExport.parts(FederDoc(delta: next));
      final doc = String.fromCharCodes(parts['word/document.xml']!);
      expect(doc, contains('XE "Zebra"'));
      expect(doc, contains('w:leader="dot"'));
    });
  });
}
