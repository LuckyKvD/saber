import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:saber/data/crypto/local_crypto.dart';
import 'package:saber/data/doc_export.dart';
import 'package:saber/data/doc_layout.dart';
import 'package:saber/data/documents.dart';

DocImage _img({String mode = 'inline', double rot = 0}) => DocImage(
  data: Uint8List.fromList(List.generate(300, (i) => (i * 7) % 256)),
  ext: 'jpg',
  wPt: 100,
  hPt: 50,
  rot: rot,
  mode: mode,
  hrel: 'page',
  vrel: 'page',
  x: 40,
  y: 20,
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('Alte Fassung (v1): Kopf- und Fußzeile werden übernommen', () {
    final doc = FederDoc.fromJsonString(
      jsonEncode({
        'v': 1,
        'm': [2.5, 2, 2.5, 2],
        'd': [
          {'insert': 'Hallo\n'},
        ],
        'h': 'Kopf',
        'f': 'Seite {Seite}',
      }),
    );
    expect(parseDelta(doc.header).first.runs.first.text, 'Kopf');
    expect(parseDelta(doc.footer).first.runs.first.text, 'Seite {Seite}');
    expect(doc.firstDiff, isFalse);
  });

  test('Dokument mit Bildern übersteht JSON', () {
    final doc = FederDoc(
      delta: [
        {'insert': 'A'},
        {
          'insert': {docImageEmbed: 'x1'},
        },
        {'insert': '\n'},
      ],
      images: {'x1': _img(mode: 'free', rot: 15), 'weg': _img()},
      firstDiff: true,
      headerFirst: textDelta('Briefkopf', size: 9),
    );
    final back = FederDoc.fromJsonString(doc.toJsonString());
    expect(back.firstDiff, isTrue);
    expect(back.images['x1']!.data, doc.images['x1']!.data);
    expect(back.images['x1']!.rot, 15);
    expect(back.images['x1']!.isFree, isTrue);
    back.pruneImages();
    expect(back.images.keys, ['x1']);
  });

  test('Dokument mit Bild: verschlüsseln, entschlüsseln, lesen', () async {
    final key = List<int>.generate(32, (i) => i);
    final doc = FederDoc(images: {'x1': _img()});
    final plain = Uint8List.fromList(utf8.encode(doc.toJsonString()));
    final enc = await LocalCrypto.encryptWithKey(key, plain);
    expect(LocalCrypto.isEncrypted(enc), isTrue);
    // Die Bild-Bytes dürfen nicht im Klartext in der Datei stehen.
    expect(utf8.decode(enc, allowMalformed: true).contains(base64Encode(doc.images['x1']!.data)), isFalse);
    final back = FederDoc.fromJsonString(utf8.decode(await LocalCrypto.decryptWithKey(key, enc)));
    expect(back.images['x1']!.data, doc.images['x1']!.data);
    expect(LocalCrypto.isEncryptablePath('/Dokumente/Brief.fdoc'), isTrue);
  });

  test('Bild zählt als ein Zeichen', () {
    final paras = parseDelta([
      {'insert': 'Hallo '},
      {
        'insert': {docImageEmbed: 'a'},
      },
      {'insert': ' Welt\n'},
    ]);
    expect(paras.length, 1);
    expect(paras.first.runs.map((r) => r.text.length).fold<int>(0, (a, b) => a + b), 12);
    expect(paras.first.runs[1].image, 'a');
  });

  test('Layout: Länge, freie Bilder, erste Seite anders', () {
    final doc = FederDoc(
      delta: [
        {'insert': 'Hallo '},
        {
          'insert': {docImageEmbed: 'in'},
        },
        {'insert': ' Welt'},
        {
          'insert': {docImageEmbed: 'fr'},
        },
        {'insert': '\n'},
      ],
      images: {'in': _img(), 'fr': _img(mode: 'free')},
      firstDiff: true,
      headerFirst: [
        {
          'insert': 'Briefkopf',
          'attributes': {'size': '40'},
        },
        {'insert': '\n'},
      ],
    );
    final l = DocLayout.build(doc);
    // 6 + 1 + 5 + 1 Zeichen + Absatzende
    expect(l.docLength, 14);
    expect(l.pages.first.free.length, 1);
    final r = l.pages.first.free.first.rect;
    expect(r.left, 40);
    expect(r.top, 20);
    expect(l.topOf(0), greaterThan(l.topOf(1)));
    final at = l.imageAtOffset(6);
    expect(at, isNotNull);
    expect(at!.image.id, 'in');
  });

  test('Word-Export: Kopfzeile, erste Seite, Bilder', () {
    final doc = FederDoc(
      delta: [
        {'insert': 'Text'},
        {
          'insert': {docImageEmbed: 'fr'},
        },
        {'insert': '\n'},
      ],
      images: {'fr': _img(mode: 'free', rot: 10)},
      firstDiff: true,
      header: textDelta('Seite {Seite}'),
      headerFirst: textDelta('Briefkopf'),
    );
    final parts = DocxExport.parts(doc);
    expect(parts.keys, containsAll(['word/document.xml', 'word/header1.xml', 'word/header2.xml', 'word/media/image1.jpg']));
    final d = utf8.decode(parts['word/document.xml']!);
    expect(d.contains('<w:titlePg/>'), isTrue);
    expect(d.contains('wp:anchor'), isTrue);
    expect(d.contains('rot="600000"'), isTrue);
    expect(utf8.decode(parts['word/header1.xml']!).contains('NUMPAGES') || utf8.decode(parts['word/header1.xml']!).contains('PAGE'), isTrue);
    expect(utf8.decode(parts['[Content_Types].xml']!).contains('header1.xml'), isTrue);
  });

  test('Vorlage: {Datum} wird beim Anlegen ersetzt, Bilder bleiben', () {
    final tpl = FederDoc(
      delta: [
        {'insert': 'Berlin, {Datum}\n'},
        {'insert': {'fimg': 'a'}},
        {'insert': '\n'},
      ],
      header: [
        {'insert': 'Kopf {Datum}\n'},
      ],
      images: {'a': _img()},
    );
    final d = tpl.instantiate(DateTime(2026, 3, 7));
    expect((d.delta.first as Map)['insert'], 'Berlin, 07.03.2026\n');
    expect((d.header.first as Map)['insert'], 'Kopf 07.03.2026\n');
    expect(d.images.containsKey('a'), isTrue);
    // Vorlage selbst bleibt unverändert.
    expect((tpl.delta.first as Map)['insert'], 'Berlin, {Datum}\n');
  });
}
