import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive_io.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:saber/data/doc_export.dart';
import 'package:saber/data/doc_import.dart';
import 'package:saber/data/doc_layout.dart';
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
}
