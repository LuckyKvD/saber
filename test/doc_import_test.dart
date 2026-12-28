import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive_io.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:saber/data/doc_export.dart';
import 'package:saber/data/doc_import.dart';
import 'package:saber/data/documents.dart';

const _ns =
    'xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main" '
    'xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships" '
    'xmlns:wp="http://schemas.openxmlformats.org/drawingml/2006/wordprocessingDrawing" '
    'xmlns:a="http://schemas.openxmlformats.org/drawingml/2006/main" '
    'xmlns:pic="http://schemas.openxmlformats.org/drawingml/2006/picture"';

final _png = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNkYPhfDwAChwGA60e6kgAAAABJRU5ErkJggg==',
);

Future<Uint8List> _zip(Map<String, List<int>> parts) async {
  final dir = Directory.systemTemp.createTempSync('docx_test_');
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

String _plain(List<dynamic> ops) => [
  for (final o in ops)
    if (o is Map && o['insert'] is String) o['insert'] as String,
].join();

Map<String, dynamic>? _attrsOf(List<dynamic> ops, String text) {
  for (final o in ops) {
    if (o is Map && o['insert'] is String && (o['insert'] as String).contains(text)) {
      return (o['attributes'] as Map?)?.cast<String, dynamic>();
    }
  }
  return null;
}

Map<String, List<int>> _sample() => {
  '[Content_Types].xml': utf8.encode('<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types"/>'),
  'word/_rels/document.xml.rels': utf8.encode(
    '<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">'
    '<Relationship Id="rId5" Type="x" Target="media/image1.png"/>'
    '<Relationship Id="rId6" Type="x" Target="header1.xml"/>'
    '<Relationship Id="rId7" Type="x" Target="header2.xml"/>'
    '</Relationships>',
  ),
  'word/media/image1.png': _png,
  'word/styles.xml': utf8.encode(
    '<w:styles $_ns>'
    '<w:docDefaults><w:rPrDefault><w:rPr><w:rFonts w:ascii="Cambria"/><w:sz w:val="22"/></w:rPr></w:rPrDefault>'
    '<w:pPrDefault><w:pPr><w:spacing w:line="300" w:lineRule="auto"/></w:pPr></w:pPrDefault></w:docDefaults>'
    '<w:style w:type="paragraph" w:default="1" w:styleId="Standard"><w:name w:val="Normal"/></w:style>'
    '<w:style w:type="paragraph" w:styleId="U1"><w:name w:val="heading 1"/><w:basedOn w:val="Standard"/>'
    '<w:rPr><w:b/><w:sz w:val="40"/></w:rPr></w:style>'
    '<w:style w:type="paragraph" w:styleId="Blau"><w:name w:val="Blau"/><w:basedOn w:val="Standard"/>'
    '<w:rPr><w:color w:val="0000FF"/></w:rPr></w:style>'
    '</w:styles>',
  ),
  'word/numbering.xml': utf8.encode(
    '<w:numbering $_ns>'
    '<w:abstractNum w:abstractNumId="0"><w:lvl w:ilvl="0"><w:numFmt w:val="bullet"/></w:lvl></w:abstractNum>'
    '<w:abstractNum w:abstractNumId="1"><w:lvl w:ilvl="0"><w:numFmt w:val="decimal"/></w:lvl></w:abstractNum>'
    '<w:num w:numId="1"><w:abstractNumId w:val="0"/></w:num>'
    '<w:num w:numId="2"><w:abstractNumId w:val="1"/></w:num>'
    '</w:numbering>',
  ),
  'word/header1.xml': utf8.encode(
    '<w:hdr $_ns><w:p><w:r><w:t xml:space="preserve">Seite </w:t></w:r>'
    '<w:r><w:fldChar w:fldCharType="begin"/><w:instrText xml:space="preserve"> PAGE </w:instrText>'
    '<w:fldChar w:fldCharType="separate"/><w:t>7</w:t><w:fldChar w:fldCharType="end"/></w:r>'
    '<w:r><w:t xml:space="preserve"> von </w:t></w:r>'
    '<w:fldSimple w:instr=" NUMPAGES "><w:r><w:t>9</w:t></w:r></w:fldSimple></w:p></w:hdr>',
  ),
  'word/header2.xml': utf8.encode('<w:hdr $_ns><w:p><w:r><w:t>Erste Seite</w:t></w:r></w:p></w:hdr>'),
  'word/document.xml': utf8.encode(
    '<w:document $_ns><w:body>'
    '<w:p><w:pPr><w:pStyle w:val="U1"/></w:pPr><w:r><w:t>Titel</w:t></w:r></w:p>'
    '<w:p><w:pPr><w:jc w:val="center"/></w:pPr>'
    '<w:r><w:rPr><w:b/></w:rPr><w:t xml:space="preserve">Fett </w:t></w:r>'
    '<w:r><w:rPr><w:i/><w:color w:val="FF0000"/><w:sz w:val="28"/><w:rFonts w:ascii="Times New Roman"/></w:rPr><w:t>Rot</w:t></w:r></w:p>'
    '<w:p><w:pPr><w:pStyle w:val="Blau"/></w:pPr><w:r><w:t>Blau aus Vorlage</w:t></w:r></w:p>'
    '<w:p><w:pPr><w:numPr><w:ilvl w:val="0"/><w:numId w:val="1"/></w:numPr></w:pPr><w:r><w:t>Punkt</w:t></w:r></w:p>'
    '<w:p><w:pPr><w:numPr><w:ilvl w:val="0"/><w:numId w:val="2"/></w:numPr></w:pPr><w:r><w:t>Nummer</w:t></w:r></w:p>'
    '<w:p><w:r><w:t>Eins</w:t><w:br/><w:t>Zwei</w:t></w:r></w:p>'
    '<w:p><w:r><w:rPr><w:rFonts w:ascii="Wingdings 2"/></w:rPr><w:t></w:t></w:r><w:r><w:t> nach Symbol</w:t></w:r></w:p>'
    '<w:tbl><w:tblGrid><w:gridCol w:w="3000"/><w:gridCol w:w="6000"/></w:tblGrid>'
    '<w:tr><w:trPr><w:tblHeader/></w:trPr><w:tc><w:p><w:r><w:t>K1</w:t></w:r></w:p></w:tc><w:tc><w:p><w:r><w:t>K2</w:t></w:r></w:p></w:tc></w:tr>'
    '<w:tr><w:tc><w:p><w:r><w:t>a</w:t></w:r></w:p></w:tc><w:tc><w:p/></w:tc></w:tr>'
    '</w:tbl>'
    '<w:p><w:r><w:drawing><wp:inline><wp:extent cx="635000" cy="317500"/>'
    '<a:graphic><a:graphicData><pic:pic><pic:blipFill><a:blip r:embed="rId5"/></pic:blipFill></pic:pic></a:graphicData></a:graphic>'
    '</wp:inline></w:drawing></w:r></w:p>'
    '<w:p><w:r><w:drawing><wp:anchor><wp:positionH relativeFrom="margin"><wp:align>right</wp:align></wp:positionH>'
    '<wp:positionV relativeFrom="paragraph"><wp:posOffset>127000</wp:posOffset></wp:positionV>'
    '<wp:extent cx="1270000" cy="635000"/><wp:wrapSquare wrapText="bothSides"/>'
    '<a:graphic><a:graphicData><pic:pic><pic:blipFill><a:blip r:embed="rId5"/></pic:blipFill></pic:pic></a:graphicData></a:graphic>'
    '</wp:anchor></w:drawing></w:r><w:r><w:t>Ende</w:t></w:r></w:p>'
    '<w:sectPr><w:headerReference w:type="default" r:id="rId6"/><w:headerReference w:type="first" r:id="rId7"/>'
    '<w:pgSz w:w="11906" w:h="16838"/><w:pgMar w:left="1134" w:top="567" w:right="1701" w:bottom="1134"/><w:titlePg/></w:sectPr>'
    '</w:body></w:document>',
  ),
};

void main() {
  test('Word-Datei einlesen: Formate, Vorlagen, Listen, Tabelle, Bilder, Kopfzeile', () async {
    final res = DocxImport.parse(await _zip(_sample()));
    final doc = res.doc;
    final d = doc.delta;
    final text = _plain(d);
    expect(text, contains('Titel\n'));

    // Überschrift aus der Word-Vorlage
    final nl = d.firstWhere((o) => o is Map && o['insert'] == '\n') as Map;
    expect((nl['attributes'] as Map)['header'], 1);

    // direkte Formatierung
    final fett = _attrsOf(d, 'Fett');
    expect(fett?['bold'], true);
    final rot = _attrsOf(d, 'Rot')!;
    expect(rot['italic'], true);
    expect(rot['color'], '#ff0000');
    expect(rot['size'], '14');
    expect(rot['font'], 'LiberationSerif');

    // Farbe aus Absatzvorlage
    expect(_attrsOf(d, 'Blau aus Vorlage')?['color'], '#0000ff');

    // Ausrichtung
    final center = d.whereType<Map>().where((o) => o['attributes'] is Map && (o['attributes'] as Map)['align'] == 'center');
    expect(center, isNotEmpty);

    // Listen
    final lists = [
      for (final o in d.whereType<Map>())
        if (o['attributes'] is Map && (o['attributes'] as Map)['list'] != null) (o['attributes'] as Map)['list'],
    ];
    expect(lists, ['bullet', 'ordered']);

    // weicher Umbruch → zwei Absätze
    expect(text, contains('Eins\nZwei\n'));

    // Symbolschrift: kein Privatbereichszeichen
    expect(text.contains(''), isFalse);
    expect(text, contains('nach Symbol'));

    // Tabelle
    final rows = [
      for (final o in d.whereType<Map>())
        if (o['insert'] is Map && (o['insert'] as Map)[docRowEmbed] != null)
          DocTableRow.parse((o['insert'] as Map)[docRowEmbed] as String),
    ];
    expect(rows, hasLength(2));
    expect(rows[0].header, isTrue);
    expect(rows[0].widths[0], closeTo(1 / 3, 0.01));
    expect(_plain(rows[0].cells[1]), contains('K2'));
    expect(rows[1].cells[1], isEmpty);

    // Bilder
    expect(doc.images, hasLength(2));
    final inline = doc.images.values.firstWhere((i) => i.mode == 'inline');
    expect(inline.wPt, closeTo(50, 0.01));
    expect(inline.hPt, closeTo(25, 0.01));
    final fl = doc.images.values.firstWhere((i) => i.mode == 'wrap');
    expect(fl.vrel, 'para');
    expect(fl.y, closeTo(10, 0.01));
    final contentW = 595.28 - (doc.margins.left + doc.margins.right) * 28.3465;
    expect(fl.x, closeTo(contentW - 100, 1.0), reason: 'rechts am Rand (margins: ${doc.margins.toJson()})');

    // Seitenränder, Kopfzeile mit Feldern, erste Seite abweichend
    expect(doc.margins.left, closeTo(2.0, 0.01));
    expect(doc.margins.right, closeTo(3.0, 0.01));
    expect(doc.firstDiff, isTrue);
    final hdr = _plain(doc.header);
    expect(hdr, contains('Seite {Seite} von {Seiten}'));
    expect(hdr.contains('7'), isFalse);
    expect(_plain(doc.headerFirst), contains('Erste Seite'));

    // Dokument lässt sich speichern und laden
    final back = FederDoc.fromJsonString(doc.toJsonString());
    expect(back.images, hasLength(2));
  });

  test('Kein Word-Dokument: verständliche Fehlermeldung', () {
    expect(() => DocxImport.parse(Uint8List.fromList([1, 2, 3])), throwsA(isA<DocxImportException>()));
  });

  test('Rundreise: Feder → Word → Feder behält Text, Fett und Tabelle', () async {
    final row = DocTableRow(
      table: 'x',
      widths: [0.5, 0.5],
      cells: [
        [
          {'insert': 'Links\n'},
        ],
        [
          {'insert': 'Rechts\n'},
        ],
      ],
      header: true,
    );
    final src = FederDoc(
      delta: [
        {'insert': 'Hallo '},
        {
          'insert': 'Welt',
          'attributes': {'bold': true},
        },
        {'insert': '\n'},
        {
          'insert': {docRowEmbed: row.encode()},
        },
        {'insert': '\n'},
        {'insert': 'Schluss\n'},
      ],
    );
    final back = DocxImport.parse(await _zip(DocxExport.parts(src))).doc;
    final text = _plain(back.delta);
    expect(text, contains('Hallo Welt'));
    expect(text, contains('Schluss'));
    expect(_attrsOf(back.delta, 'Welt')?['bold'], true);
    final rows = [
      for (final o in back.delta.whereType<Map>())
        if (o['insert'] is Map && (o['insert'] as Map)[docRowEmbed] != null)
          DocTableRow.parse((o['insert'] as Map)[docRowEmbed] as String),
    ];
    expect(rows, hasLength(1));
    expect(_plain(rows.first.cells[0]), contains('Links'));
    expect(_plain(rows.first.cells[1]), contains('Rechts'));
  });

  test('Endnoten werden wie Fußnoten übernommen', () async {
    final res = DocxImport.parse(await _zip({
      '[Content_Types].xml': utf8.encode('<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types"/>'),
      'word/endnotes.xml': utf8.encode(
        '<w:endnotes $_ns><w:endnote w:id="2"><w:p><w:r><w:t>Quelle: Jahresbericht</w:t></w:r></w:p></w:endnote></w:endnotes>',
      ),
      'word/document.xml': utf8.encode(
        '<w:document $_ns><w:body><w:p><w:r><w:t>Text</w:t></w:r>'
        '<w:r><w:endnoteReference w:id="2"/></w:r></w:p></w:body></w:document>',
      ),
    }));
    final inserts = [for (final o in res.doc.delta) if (o is Map && o['insert'] is Map) o['insert'] as Map];
    expect(inserts.any((m) => m[docFootnoteEmbed] == 'Quelle: Jahresbericht'), isTrue);
  });

  test('Word-Kommentare werden zu Kommentar-Marken mit Autor', () async {
    final res = DocxImport.parse(await _zip({
      '[Content_Types].xml': utf8.encode('<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types"/>'),
      'word/comments.xml': utf8.encode(
        '<w:comments $_ns><w:comment w:id="0" w:author="Frau Muster"><w:p><w:r><w:t>Bitte prüfen</w:t></w:r></w:p></w:comment></w:comments>',
      ),
      'word/document.xml': utf8.encode(
        '<w:document $_ns><w:body><w:p><w:commentRangeStart w:id="0"/><w:r><w:t>Betrag</w:t></w:r><w:commentRangeEnd w:id="0"/>'
        '<w:r><w:commentReference w:id="0"/></w:r></w:p></w:body></w:document>',
      ),
    }));
    final inserts = [for (final o in res.doc.delta) if (o is Map && o['insert'] is Map) o['insert'] as Map];
    expect(inserts.any((m) => m[docCommentEmbed] == docCommentValue('Frau Muster', 'Bitte prüfen')), isTrue);
  });
}
