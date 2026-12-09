import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive_io.dart';
import 'package:flutter/painting.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:saber/data/doc_export.dart';
import 'package:saber/data/doc_import.dart';
import 'package:saber/data/doc_layout.dart';
import 'package:saber/data/doc_toc.dart';
import 'package:saber/data/documents.dart';

Future<Uint8List> _zip(Map<String, List<int>> parts) async {
  final dir = Directory.systemTemp.createTempSync('docx_word_');
  try {
    final out = '${dir.path}/t.docx';
    final enc = ZipFileEncoder()..create(out);
    var i = 0;
    for (final e in parts.entries) {
      final f = File('${dir.path}/p${i++}');
      await f.writeAsBytes(e.value);
      await enc.addFile(f, e.key);
    }
    await enc.close();
    return File(out).readAsBytesSync();
  } finally {
    dir.deleteSync(recursive: true);
  }
}

const _ns = 'xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main"';

Future<DocxImportResult> _import(String body) async => DocxImport.parse(
  await _zip({
    '[Content_Types].xml': utf8.encode('<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types"/>'),
    'word/document.xml': utf8.encode('<w:document $_ns><w:body>$body</w:body></w:document>'),
  }),
);

bool _hasBreak(List<dynamic> ops) =>
    ops.any((o) => o is Map && o['insert'] is Map && (o['insert'] as Map)[docBreakEmbed] != null);

void main() {
  group('Seitenumbruch', () {
    test('parseDelta erkennt den Umbruch-Absatz', () {
      final paras = parseDelta([
        {'insert': 'a\n'},
        {'insert': {docBreakEmbed: '1'}},
        {'insert': '\n'},
        {'insert': 'b\n'},
      ]);
      expect(paras.length, 3);
      expect(paras[1].isPageBreak, isTrue);
      expect(paras[0].hasBreak, isFalse);
    });

    test('Layout: nach dem Umbruch beginnt eine neue Seite', () {
      final doc = FederDoc(delta: [
        {'insert': 'Erste Seite\n'},
        {'insert': {docBreakEmbed: '1'}},
        {'insert': '\n'},
        {'insert': 'Zweite Seite\n'},
      ]);
      final l = DocLayout.build(doc);
      expect(l.pages.length, 2);
      expect(l.pages[1].parts.map((p) => p.para), [2]);
    });

    test('Umbruch als letzter Absatz erzeugt keine leere Seite', () {
      final doc = FederDoc(delta: [
        {'insert': 'Text\n'},
        {'insert': {docBreakEmbed: '1'}},
        {'insert': '\n'},
      ]);
      expect(DocLayout.build(doc).pages.length, 1);
    });

    test('Word-Import: <w:br w:type="page"/> und pageBreakBefore', () async {
      final r = await _import(
        '<w:p><w:r><w:t>Eins</w:t></w:r></w:p>'
        '<w:p><w:r><w:br w:type="page"/></w:r></w:p>'
        '<w:p><w:r><w:t>Zwei</w:t></w:r></w:p>'
        '<w:p><w:pPr><w:pageBreakBefore/></w:pPr><w:r><w:t>Drei</w:t></w:r></w:p>',
      );
      final paras = parseDelta(r.doc.delta);
      expect(paras.map((p) => p.isPageBreak ? '|' : p.runs.map((e) => e.text).join()).toList(), ['Eins', '|', 'Zwei', '|', 'Drei']);
      expect(r.notes.any((n) => n.contains('Seitenumbr')), isFalse);
      expect(DocLayout.build(r.doc).pages.length, 3);
    });

    test('Word-Import: Umbruch mitten im Absatz teilt ihn', () async {
      final r = await _import('<w:p><w:r><w:t>vor</w:t><w:br w:type="page"/><w:t>nach</w:t></w:r></w:p>');
      final paras = parseDelta(r.doc.delta);
      expect(paras.map((p) => p.isPageBreak ? '|' : p.runs.map((e) => e.text).join()).toList(), ['vor', '|', 'nach']);
    });

    test('Export enthält w:br page und kommt beim Import zurück', () async {
      final doc = FederDoc(delta: [
        {'insert': 'A\n'},
        {'insert': {docBreakEmbed: '1'}},
        {'insert': '\n'},
        {'insert': 'B\n'},
      ]);
      final parts = DocxExport.parts(doc);
      final xml = utf8.decode(parts['word/document.xml']! as List<int>);
      expect(xml, contains('<w:br w:type="page"/>'));
      expect(xml, isNot(contains('￼')));
      final back = DocxImport.parse(await _zip({for (final e in parts.entries) e.key: e.value as List<int>}));
      expect(_hasBreak(back.doc.delta), isTrue);
    });
  });

  group('Hoch-/Tiefgestellt und Textmarker', () {
    final delta = [
      {'insert': 'H'},
      {'insert': '2', 'attributes': {'script': 'sub'}},
      {'insert': 'O und x'},
      {'insert': '2', 'attributes': {'script': 'super'}},
      {'insert': ' ', 'attributes': {}},
      {'insert': 'markiert', 'attributes': {'background': '#ffff00'}},
      {'insert': '\n'},
    ];

    test('parseDelta liest script und background', () {
      final p = parseDelta(delta).first;
      expect(p.runs[1].script, 'sub');
      expect(p.runs[3].script, 'super');
      expect(p.runs.last.bg, 0xFFFFFF00);
    });

    test('Anzeige: Ziffern werden Unicode-hoch/-tief, Länge bleibt gleich', () {
      final p = parseDelta(delta).first;
      expect(DocLayout.shown(p.runs[1]), '₂');
      expect(DocLayout.shown(p.runs[3]), '²');
      expect(DocLayout.shown(p.runs[1]).length, p.runs[1].text.length);
      // Buchstaben ohne eigenes Zeichen: nur verkleinert
      final q = DocRun('xyz', script: 'super');
      expect(DocLayout.shown(q), 'xyz');
      expect(DocLayout.scriptScale(q), lessThan(1));
    });

    test('Word-Export und -Import: vertAlign und Hintergrund', () async {
      final doc = FederDoc(delta: delta);
      final parts = DocxExport.parts(doc);
      final xml = utf8.decode(parts['word/document.xml']! as List<int>);
      expect(xml, contains('<w:vertAlign w:val="subscript"/>'));
      expect(xml, contains('<w:vertAlign w:val="superscript"/>'));
      expect(xml, contains('w:fill="FFFF00"'));
      final back = DocxImport.parse(await _zip({for (final e in parts.entries) e.key: e.value as List<int>}));
      final p = parseDelta(back.doc.delta).first;
      expect(p.runs.any((r) => r.script == 'sub' && r.text == '2'), isTrue);
      expect(p.runs.any((r) => r.script == 'super'), isTrue);
      expect(p.runs.any((r) => r.bg == 0xFFFFFF00), isTrue);
    });

    test('Word-Import: highlight-Name und shd', () async {
      final r = await _import(
        '<w:p><w:r><w:rPr><w:highlight w:val="green"/></w:rPr><w:t>grün</w:t></w:r>'
        '<w:r><w:rPr><w:shd w:val="clear" w:fill="FFCC00"/><w:vertAlign w:val="superscript"/></w:rPr><w:t>1</w:t></w:r></w:p>',
      );
      final p = parseDelta(r.doc.delta).first;
      expect(p.runs.first.bg, 0xFF00FF00);
      expect(p.runs.last.bg, 0xFFFFCC00);
      expect(p.runs.last.script, 'super');
    });

    test('PDF-Fülldekoration für Textmarker', () {
      final doc = FederDoc(delta: delta);
      final l = DocLayout.build(doc);
      final t = paraText(l.paras.first, 0, l.paras.first.lineHeights.length);
      expect(t.decos.where((d) => d.fill).isNotEmpty, isTrue);
    });
  });
  group('Inhaltsverzeichnis', () {
    List<dynamic> sample() => [
      {'insert': 'Kapitel Eins'},
      {'insert': '\n', 'attributes': {'header': 1}},
      for (var i = 0; i < 70; i++) {'insert': 'Fülltext Zeile $i\n'},
      {'insert': 'Abschnitt 1.1'},
      {'insert': '\n', 'attributes': {'header': 2}},
      for (var i = 0; i < 70; i++) {'insert': 'Mehr Text $i\n'},
      {'insert': 'Kapitel Zwei'},
      {'insert': '\n', 'attributes': {'header': 1}},
      {'insert': 'Ende\n'},
    ];

    test('Verzeichniszeile endet mit der Seitenzahl, Punkte dazwischen', () {
      final t = DocToc.entryText('Einleitung', 12, 1, 450);
      expect(t, startsWith('Einleitung ...'));
      expect(t, endsWith(' 12'));
      expect(DocToc.parseEntry(t), ('Einleitung', 12));
    });

    test('Seitenzahlen enden unabhängig von der Titellänge am gleichen rechten Rand', () {
      const w = 450.0;
      double lastW(String t) {
        final p = TextPainter(
          text: TextSpan(text: t, style: const TextStyle(fontFamily: DocDefaults.defaultFont, fontSize: DocDefaults.fontSize)),
          textDirection: TextDirection.ltr,
        )..layout(maxWidth: w - 2);
        return p.computeLineMetrics().last.width;
      }

      final widths = [
        for (final (title, page) in [('Einleitung', 1), ('Grundlagen und mehr', 2), ('Kapitel mit längerem Titel', 10), ('Datenschutzbeauftragter', 11), ('Zu', 7)])
          lastW(DocToc.entryText(title, page, 1, w)),
      ];
      final max = widths.reduce((a, b) => a > b ? a : b);
      for (final x in widths) {
        expect(max - x, lessThan(1.6), reason: 'Abweichung $widths');
        expect(x, lessThanOrEqualTo(w - 2 + 0.01));
      }
    });

    test('Zu langer Titel wird umbrochen statt abgeschnitten', () {
      final long = List.generate(40, (i) => 'Wort$i').join(' ');
      final t = DocToc.entryText(long, 37, 2, 300);
      expect(t, isNot(contains('…')));
      final e = DocToc.parseEntry(t)!;
      expect(e.$1, long);
      expect(e.$2, 37);
      // im Layout mehrzeilig, Seitenzahl bleibt am Ende
      final l = DocLayout.build(FederDoc(delta: [
        {'insert': t},
        {'insert': '\n', 'attributes': {'indent': 1}},
      ]));
      expect(l.paras.first.lineHeights.length, greaterThanOrEqualTo(2));
      expect(t, endsWith(' 37'));
    });

    test('Umbruch an Bindestrichen: Zeile bleibt parsebar, Punkte füllen die letzte Zeile', () {
      final long = '${List.generate(14, (i) => 'Sicherheits-Konzept$i').join(' ')} Schluss-Teil';
      final t = DocToc.entryText(long, 9, 1, 300);
      final e = DocToc.parseEntry(t)!;
      expect(e.$1, long);
      expect(e.$2, 9);
      expect(RegExp(r'\.{3,}').hasMatch(t), isTrue);
    });

    test('rebuild fügt ein Verzeichnis mit echten Seitenzahlen ein', () {
      final doc = FederDoc(delta: sample());
      final next = DocToc.rebuild(doc);
      final ls = DocToc.lines(next);
      expect(DocToc.exists(next), isTrue);
      // Überschriftszeile + 3 Einträge
      final count = int.parse('${(ls.first.first['insert'] as Map)[docTocEmbed]}');
      expect(count, 3);
      final e = [for (var i = 1; i <= 3; i++) DocToc.parseEntry(ls[i].first['insert'] as String)!];
      expect(e[0].$1, 'Kapitel Eins');
      expect(e[2].$1, 'Kapitel Zwei');
      expect(e[0].$2, greaterThanOrEqualTo(1));
      expect(e[1].$2, greaterThanOrEqualTo(e[0].$2));
      expect(e[2].$2, greaterThan(e[0].$2));
      // Seitenzahl stimmt mit dem Layout überein
      final pages = DocToc.pagesOfLines(doc.withDelta(next));
      final heads = DocToc.headings(DocToc.lines(next));
      expect(pages[heads.last.$1], e[2].$2);
    });

    test('Aktualisieren ersetzt das alte Verzeichnis (idempotent)', () {
      final doc = FederDoc(delta: sample());
      final once = DocToc.rebuild(doc);
      final twice = DocToc.rebuild(doc.withDelta(once));
      expect(DocToc.lines(twice).length, DocToc.lines(once).length);
      expect(twice, once);
    });

    test('Neue Überschrift erscheint nach dem Aktualisieren', () {
      final doc = FederDoc(delta: sample());
      final once = DocToc.rebuild(doc);
      final more = [
        ...once,
        {'insert': 'Kapitel Drei'},
        {'insert': '\n', 'attributes': {'header': 1}},
      ];
      final upd = DocToc.rebuild(doc.withDelta(more));
      expect(DocToc.headings(DocToc.lines(upd)).length, 4);
      expect(int.parse('${(DocToc.lines(upd).first.first['insert'] as Map)[docTocEmbed]}'), 4);
    });

    test('Word-Export: rechter Tabstopp mit Punkten, Titel und Seitenzahl getrennt', () {
      final next = DocToc.rebuild(FederDoc(delta: sample()));
      final xml = utf8.decode(DocxExport.parts(FederDoc(delta: next))['word/document.xml']! as List<int>);
      expect(xml, contains('w:leader="dot"'));
      expect(xml, contains('<w:tab/>'));
      expect(xml, isNot(contains('...')));
      expect(xml, isNot(contains('\uFFFC')));
    });

    test('Word-Import: Verzeichnis-Stile werden zum Feder-Verzeichnis', () async {
      final r = DocxImport.parse(
        await _zip({
          '[Content_Types].xml': utf8.encode('<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types"/>'),
          'word/styles.xml': utf8.encode(
            '<w:styles $_ns>'
            '<w:style w:type="paragraph" w:styleId="Verzeichnis1"><w:name w:val="toc 1"/></w:style>'
            '<w:style w:type="paragraph" w:styleId="Verzeichnis2"><w:name w:val="toc 2"/></w:style>'
            '<w:style w:type="paragraph" w:styleId="TOCHeading"><w:name w:val="TOC Heading"/></w:style>'
            '</w:styles>',
          ),
          'word/document.xml': utf8.encode(
            '<w:document $_ns><w:body>'
            '<w:p><w:pPr><w:pStyle w:val="TOCHeading"/></w:pPr><w:r><w:t>Inhalt</w:t></w:r></w:p>'
            '<w:p><w:pPr><w:pStyle w:val="Verzeichnis1"/><w:tabs><w:tab w:val="right" w:leader="dot" w:pos="9000"/></w:tabs></w:pPr>'
            '<w:r><w:t>Einleitung</w:t></w:r><w:r><w:tab/></w:r><w:r><w:t>3</w:t></w:r></w:p>'
            '<w:p><w:pPr><w:pStyle w:val="Verzeichnis2"/></w:pPr><w:r><w:t>Unterpunkt</w:t></w:r><w:r><w:tab/></w:r><w:r><w:t>4</w:t></w:r></w:p>'
            '<w:p><w:r><w:t>Danach</w:t></w:r></w:p>'
            '</w:body></w:document>',
          ),
        }),
      );
      final ls = DocToc.lines(r.doc.delta);
      expect(DocToc.exists(r.doc.delta), isTrue);
      expect(DocToc.lines(r.doc.delta).first.first['insert'], {docTocEmbed: '2'});
      expect(ls[0][1]['insert'], 'Inhalt');
      expect(DocToc.parseEntry(ls[1].first['insert'] as String), ('Einleitung', 3));
      expect(DocToc.parseEntry(ls[2].first['insert'] as String), ('Unterpunkt', 4));
      expect(ls[2].last['attributes'], {'indent': 1});
      expect(ls[3].first['insert'], 'Danach');
    });
  });

  group('Fußnoten und Stichwörter im Word-Rundlauf', () {
    test('Fußnotentext und Indexeintrag kommen zurück', () async {
      final doc = FederDoc(delta: [
        {'insert': 'Text'},
        {'insert': {docFootnoteEmbed: 'Meine Fußnote'}},
        {'insert': ' weiter'},
        {'insert': {docIndexEmbed: 'Stichwort1'}},
        {'insert': '\n'},
      ]);
      final parts = DocxExport.parts(doc);
      final back = DocxImport.parse(await _zip({for (final e in parts.entries) e.key: e.value as List<int>}));
      final inserts = [for (final o in back.doc.delta) if (o is Map && o['insert'] is Map) o['insert'] as Map];
      expect(inserts.any((m) => m[docFootnoteEmbed] == 'Meine Fußnote'), isTrue);
      expect(inserts.any((m) => m[docIndexEmbed] == 'Stichwort1'), isTrue);
    });
  });
}
