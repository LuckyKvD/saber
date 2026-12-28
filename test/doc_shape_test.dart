import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:saber/data/doc_export.dart';
import 'package:saber/data/doc_import.dart';
import 'package:saber/data/doc_shape.dart';
import 'package:saber/data/documents.dart';
import 'package:saber/data/odf/odt_io.dart';

FederDoc _sample() {
  var n = 0;
  final doc = FederDoc(
    delta: [
      {'insert': 'Vorher '},
      for (final kind in DocShape.kinds.keys) ...[
        {
          'insert': {docImageEmbed: 's${n++}'},
        },
        {'insert': ' '},
      ],
      {'insert': 'nachher\n'},
    ],
  );
  n = 0;
  for (final kind in DocShape.kinds.keys) {
    final shape = DocShape.create(kind);
    if (!shape.isLine) shape.text = 'Zeile eins\nZeile <zwei>';
    doc.images['s${n++}'] = DocImage(data: Uint8List(0), ext: 'shp', wPt: 120, hPt: shape.isLine ? 40 : 60, shape: shape);
  }
  return doc;
}

List<DocShape> _shapes(FederDoc doc) => [
  for (final op in doc.delta)
    if (op is Map && op['insert'] is Map && (op['insert'] as Map)[docImageEmbed] != null)
      doc.images['${(op['insert'] as Map)[docImageEmbed]}']!.shape!,
];

void _expectSame(FederDoc doc) {
  final shapes = _shapes(doc);
  expect([for (final s in shapes) s.kind], DocShape.kinds.keys.toList());
  for (final s in shapes) {
    final want = DocShape.create(s.kind);
    expect(s.fill, want.fill, reason: s.kind);
    expect(s.line, want.line, reason: s.kind);
    if (!s.isLine) expect(s.text, 'Zeile eins\nZeile <zwei>', reason: s.kind);
  }
}

void _dump(String name, List<int> bytes) {
  final t = base64Encode(bytes);
  for (var i = 0; i < t.length; i += 800) {
    // ignore: avoid_print
    print('DUMP $name ${t.substring(i, i + 800 > t.length ? t.length : i + 800)}');
  }
}

void main() {
  test('ODT: Inhaltsverzeichnis und Inhalt nennen dieselbe Version (sonst lehnt LibreOffice die Datei ab)', () {
    final zip = ZipDecoder().decodeBytes(OdtExport.build(_sample()));
    String part(String n) => utf8.decode(zip.findFile(n)!.content as List<int>);
    expect(part('META-INF/manifest.xml'), contains('manifest:version="1.3"'));
    expect(part('content.xml'), contains('office:version="1.3"'));
  });

  test('Ausgabe zum Gegenprüfen', () {
    _dump('odt', OdtExport.build(_sample()));
    _dump('docx', DocxExport.bytes(_sample()));
  });

  test('Feder-Format behält Textfelder und Formen', () {
    _expectSame(FederDoc.fromBytes(_sample().toBytes()));
  });

  test('Word: Formen schreiben und wieder lesen', () {
    final bytes = DocxExport.bytes(_sample());
    final xml = utf8.decode(ZipDecoder().decodeBytes(bytes).findFile('word/document.xml')!.content as List<int>);
    expect(xml, contains('wordprocessingShape'));
    final result = DocxImport.parse(bytes);
    expect(result.notes, isEmpty);
    _expectSame(result.doc);
  });

  test('OpenDocument: Formen schreiben und wieder lesen', () {
    final result = OdtImport.parse(OdtExport.build(_sample()));
    expect(result.notes, isEmpty);
    _expectSame(result.doc);
  });

  test('PDF mit Formen lässt sich erzeugen', () async {
    TestWidgetsFlutterBinding.ensureInitialized();
    final pdf = await PdfExport.build(_sample());
    expect(pdf.length, greaterThan(1000));
  });
}
