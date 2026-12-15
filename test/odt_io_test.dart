import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:saber/data/doc_export.dart';
import 'package:saber/data/documents.dart';
import 'package:saber/data/odf/odf_common.dart';
import 'package:saber/data/odf/odt_io.dart';

List<dynamic> _roundtrip(List<dynamic> delta, {Map<String, DocImage>? images}) {
  final bytes = OdtExport.build(FederDoc(delta: delta, images: images));
  return OdtImport.parse(bytes).doc.delta;
}

void main() {
  test('Text, Überschrift, Formatierung, Listen und Ausrichtung überstehen den Rundlauf', () {
    final delta = [
      {'insert': 'Titel'},
      {
        'insert': '\n',
        'attributes': {'header': 1},
      },
      {
        'insert': 'Fett',
        'attributes': {'bold': true},
      },
      {'insert': ' und '},
      {
        'insert': 'kursiv',
        'attributes': {'italic': true, 'color': '#ff0000'},
      },
      {'insert': '\n'},
      {'insert': 'Eins'},
      {
        'insert': '\n',
        'attributes': {'list': 'bullet'},
      },
      {'insert': 'Zwei'},
      {
        'insert': '\n',
        'attributes': {'list': 'bullet'},
      },
      {'insert': 'Num'},
      {
        'insert': '\n',
        'attributes': {'list': 'ordered'},
      },
      {'insert': 'Mitte'},
      {
        'insert': '\n',
        'attributes': {'align': 'center'},
      },
    ];
    expect(_roundtrip(delta), equals(delta));
  });

  test('Sonderzeichen und mehrere Leerzeichen bleiben erhalten', () {
    final delta = [
      {'insert': 'a  b <c> & "d"\tÄöü'},
      {'insert': '\n'},
    ];
    expect(_roundtrip(delta), equals(delta));
  });

  test('Seitenumbruch, Fußnote, Hoch- und Tiefstellung', () {
    final delta = [
      {'insert': 'Vorher'},
      {'insert': '\n'},
      {
        'insert': {docBreakEmbed: '1'},
      },
      {'insert': '\n'},
      {'insert': 'Nachher'},
      {
        'insert': {docFootnoteEmbed: 'Notiztext'},
      },
      {
        'insert': 'x2',
        'attributes': {'script': 'super'},
      },
      {'insert': '\n'},
    ];
    expect(_roundtrip(delta), equals(delta));
  });

  test('Tabelle mit Kopfzeile', () {
    final row1 = DocTableRow(
      table: 't1',
      widths: [0.25, 0.75],
      cells: [
        [
          {'insert': 'A'},
          {'insert': '\n'},
        ],
        [
          {'insert': 'B'},
          {'insert': '\n'},
        ],
      ],
      header: true,
    );
    final row2 = DocTableRow(
      table: 't1',
      widths: [0.25, 0.75],
      cells: [
        [
          {'insert': '1'},
          {'insert': '\n'},
        ],
        <dynamic>[],
      ],
    );
    final delta = [
      {
        'insert': {docRowEmbed: row1.encode()},
      },
      {'insert': '\n'},
      {
        'insert': {docRowEmbed: row2.encode()},
      },
      {'insert': '\n'},
      {'insert': 'Danach'},
      {'insert': '\n'},
    ];
    final back = _roundtrip(delta);
    final rows = [
      for (final op in back)
        if (op is Map && op['insert'] is Map && (op['insert'] as Map)[docRowEmbed] != null) DocTableRow.parse((op['insert'] as Map)[docRowEmbed] as String),
    ];
    expect(rows, hasLength(2));
    expect(rows[0].header, isTrue);
    expect(rows[1].header, isFalse);
    expect(rows[0].table, rows[1].table);
    expect(rows[0].widths[0], closeTo(0.25, 0.01));
    expect(rows[0].cells[0].first, {'insert': 'A'});
    expect(rows[1].cells[1], isEmpty);
    expect((back.reversed.skip(1).first as Map)['insert'], 'Danach');
  });

  test('Bild im Text', () {
    final png = Uint8List.fromList(img.encodePng(img.Image(width: 2, height: 2)));
    final images = {'a': DocImage(data: png, ext: 'png', wPt: 50, hPt: 40)};
    final bytes = OdtExport.build(
      FederDoc(
        delta: [
          {
            'insert': {docImageEmbed: 'a'},
          },
          {'insert': '\n'},
        ],
        images: images,
      ),
    );
    final back = OdtImport.parse(bytes).doc;
    expect(back.images, hasLength(1));
    final im = back.images.values.single;
    expect(im.ext, 'png');
    expect(im.wPt, closeTo(50, 0.1));
    expect(im.hPt, closeTo(40, 0.1));
    expect(im.data, png);
  });

  test('Seitenränder und Kopf-/Fußzeile', () {
    final doc = FederDoc(
      delta: [
        {'insert': 'Text'},
        {'insert': '\n'},
      ],
      margins: const DocMargins(top: 3, bottom: 1.5, left: 2, right: 2.2),
      header: [
        {'insert': 'Kopf'},
        {'insert': '\n'},
      ],
      footer: [
        {'insert': 'Seite {Seite} von {Seiten}'},
        {'insert': '\n'},
      ],
    );
    final back = OdtImport.parse(OdtExport.build(doc)).doc;
    expect(back.margins.top, closeTo(3, 0.01));
    expect(back.margins.bottom, closeTo(1.5, 0.01));
    expect(back.margins.left, closeTo(2, 0.01));
    expect(back.margins.right, closeTo(2.2, 0.01));
    expect(back.header.first, {'insert': 'Kopf'});
    expect(back.footer.first, {'insert': 'Seite {Seite} von {Seiten}'});
  });

  test('Paket: mimetype zuerst und unkomprimiert', () {
    final bytes = OdtExport.build(FederDoc(delta: [
      {'insert': 'x'},
      {'insert': '\n'},
    ]));
    final zip = ZipDecoder().decodeBytes(bytes);
    expect(zip.first.name, 'mimetype');
    expect(utf8.decode(zip.first.content as List<int>), odtMime);
    expect(zip.any((f) => f.name == 'META-INF/manifest.xml'), isTrue);
  });

  test('Fremde ODT: Formatvorlagen und Eltern werden aufgelöst', () {
    const content = '''<?xml version="1.0" encoding="UTF-8"?>
<office:document-content $odfNs office:version="1.2">
<office:automatic-styles>
<style:style style:name="T1" style:family="text"><style:text-properties fo:font-weight="bold" fo:font-size="14pt"/></style:style>
<style:style style:name="P1" style:family="paragraph" style:parent-style-name="Standard"><style:paragraph-properties fo:text-align="end"/></style:style>
</office:automatic-styles>
<office:body><office:text>
<text:h text:outline-level="2">Kapitel</text:h>
<text:p text:style-name="P1"><text:span text:style-name="T1">Fett</text:span> normal<text:s text:c="2"/>x</text:p>
<text:list><text:list-item><text:p>Punkt</text:p></text:list-item></text:list>
</office:text></office:body></office:document-content>''';
    final bytes = OdfPackage.build(odtMime, {'content.xml': utf8.encode(content)});
    final res = OdtImport.parse(bytes);
    expect(res.doc.delta, [
      {'insert': 'Kapitel'},
      {
        'insert': '\n',
        'attributes': {'header': 2},
      },
      {
        'insert': 'Fett',
        'attributes': {'bold': true, 'size': '14'},
      },
      {'insert': ' normal  x'},
      {
        'insert': '\n',
        'attributes': {'align': 'right'},
      },
      {'insert': 'Punkt'},
      {
        'insert': '\n',
        'attributes': {'list': 'bullet'},
      },
    ]);
  });

  test('Ungültige und falsche Dateien', () {
    expect(() => OdtImport.parse(Uint8List.fromList([1, 2, 3])), throwsA(isA<OdfException>()));
    final ods = OdfPackage.build('application/vnd.oasis.opendocument.spreadsheet', {'content.xml': utf8.encode('<a/>')});
    expect(() => OdtImport.parse(ods), throwsA(isA<OdfException>()));
    final empty = OdfPackage.build(odtMime, {'x.txt': [1]});
    expect(() => OdtImport.parse(empty), throwsA(isA<OdfException>()));
  });
}
