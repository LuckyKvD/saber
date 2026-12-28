import 'package:material_ui/material_ui.dart';
import 'package:saber/data/extern/extern_files.dart';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as im;
import 'package:saber/data/crypto/local_crypto.dart';
import 'package:saber/data/doc_export.dart';
import 'package:saber/data/doc_layout.dart';
import 'package:saber/data/documents.dart';
import 'package:saber/data/odf/odt_io.dart';
import 'package:saber/data/doc_import.dart';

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

DocImage _wrapImg(String mode, {double x = 280, double y = 0}) => DocImage(
  data: Uint8List.fromList(List.generate(300, (i) => (i * 7) % 256)),
  ext: 'jpg',
  wPt: 150,
  hPt: 200,
  rot: 0,
  mode: mode,
  hrel: 'margin',
  vrel: 'para',
  x: x,
  y: y,
);

/// Dokument für Umfluss-Tests: Bild am Anfang eines langen Absatzes.
DocImage wrapTestImage(String mode, {double x = 280, double y = 0}) => _wrapImg(mode, x: x, y: y);

FederDoc wrapTestDoc(String mode) => FederDoc(
  delta: [
    {
      'insert': {docImageEmbed: 'a'},
    },
    {'insert': 'Der schnelle braune Fuchs springt über den faulen Hund. ' * 40},
    {'insert': '\nZweiter Absatz mit etwas Text.\n'},
  ],
  images: {'a': _wrapImg(mode)},
);

FederDoc _wrapDoc(String mode) => wrapTestDoc(mode);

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

  test('Umfluss: Zeilen neben dem Bild sind schmaler, Cursor und Treffer passen', () {
    final doc = _wrapDoc('wrap');
    final lay = DocLayout.build(doc);
    final lp = lay.paras[0];
    expect(lp.flow, isNotNull);
    final widths = lp.flow!.map((l) => l.width).toList();
    expect(widths.first, lessThan(widths.last));
    expect(lay.pages[0].free.length, 1);
    expect(lay.docLength, doc.delta.fold<int>(0, (a, op) => a + (op is Map && op['insert'] is String ? (op['insert'] as String).length : 1)));
    for (final off in [0, 5, 120, 400, 900]) {
      final c = lay.caretRect(off)!;
      final back = lay.offsetAtPoint(c.page, c.rect.center);
      expect((back - off).abs() <= 1, isTrue, reason: 'offset $off -> $back');
    }
    expect(lay.selectionRects(0, 3, 300), isNotEmpty);
  });

  test('Umfluss oben/unten: kein Text im Bildbereich', () {
    final lay = DocLayout.build(_wrapDoc('tb'));
    final lp = lay.paras[0];
    expect(lp.flow, isNotNull);
    final img = lay.pages[0].free.first.rect;
    final part = lay.pages[0].parts.first;
    for (var j = part.firstLine; j < part.endLine; j++) {
      final top = part.y + lp.lineTops[j] - part.paintOffset;
      final bottom = top + lp.flow![j].textH;
      final inside = bottom > img.top && top < img.bottom;
      expect(inside, isFalse, reason: 'Zeile $j');
    }
  });

  test('PDF: gleiche Seitenzahl wie das Layout, mit Bild und Umfluss', () async {
    final doc = _wrapDoc('wrap');
    doc.images['a']!
      ..data = Uint8List.fromList(im.encodePng(im.Image(width: 8, height: 8)))
      ..ext = 'png';
    final bytes = await PdfExport.build(doc);
    expect(String.fromCharCodes(bytes.sublist(0, 5)), '%PDF-');
    final lay = DocLayout.build(doc);
    final n = RegExp(r'/Type\s*/Page[^s]').allMatches(latin1.decode(bytes)).length;
    expect(n, lay.pages.length);
  });

  test('Umfluss beidseitig: Text links und rechts vom Bild in einer Zeile', () {
    final doc = FederDoc(
      delta: [
        {
          'insert': {docImageEmbed: 'a'},
        },
        {'insert': 'Der schnelle braune Fuchs springt über den faulen Hund. ' * 40},
        {'insert': '\n'},
      ],
      images: {'a': _wrapImg('wrap', x: 150)},
    );
    final lay = DocLayout.build(doc);
    final f = lay.paras[0].flow!;
    var both = false;
    for (var k = 1; k < f.length; k++) {
      if (f[k].top == f[k - 1].top && f[k].dx > f[k - 1].dx) both = true;
    }
    expect(both, isTrue);
    for (final off in [0, 30, 200, 700]) {
      final c = lay.caretRect(off)!;
      final back = lay.offsetAtPoint(c.page, c.rect.center);
      expect((back - off).abs() <= 1, isTrue, reason: 'offset $off -> $back');
    }
  });

  test('Umfluss: Bild über früherem Absatz wird dort verankert und wirkt', () {
    const t = 'Der schnelle braune Fuchs springt über den faulen Hund. ';
    final doc = FederDoc(
      delta: [
        {'insert': '${t * 20}\n'},
        {
          'insert': {docImageEmbed: 'a'},
        },
        {'insert': '${t * 20}\n'},
      ],
      images: {'a': _wrapImg('wrap', x: 150, y: -100)},
    );
    final lay = DocLayout.build(doc);
    final embedAt = lay.starts[1];
    final r = lay.reanchorFor(embedAt);
    expect(r, isNotNull, reason: 'Anker liegt im falschen Absatz');
    expect(r!.offset, lay.starts[0]);
    expect(r.y, greaterThan(100));
    // nach dem Umhängen läuft der Text des ersten Absatzes um das Bild
    final moved = FederDoc(
      delta: [
        {
          'insert': {docImageEmbed: 'a'},
        },
        {'insert': '${t * 20}\n'},
        {'insert': '${t * 20}\n'},
      ],
      images: {'a': _wrapImg('wrap', x: 150, y: r.y)},
    );
    final l2 = DocLayout.build(moved);
    expect(l2.paras[0].flow, isNotNull);
    expect(l2.reanchorFor(0), isNull, reason: 'bleibt verankert');
  });

  test('Umfluss gedrehtes Bild: folgt dem Umriss, keine schmalen Wortsäulen', () {
    const t = 'Der schnelle braune Fuchs springt über den faulen Hund. ';
    final img = _wrapImg('wrap', x: 120, y: 40)
      ..rot = 25
      ..wPt = 200
      ..hPt = 260;
    final doc = FederDoc(
      delta: [
        {'insert': '${t * 60}\n'},
        {
          'insert': {docImageEmbed: 'a'},
        },
      ],
      images: {'a': img},
    );
    // Bild im ersten Absatz verankern (Embed an den Anfang)
    final doc2 = FederDoc(
      delta: [
        {
          'insert': {docImageEmbed: 'a'},
        },
        {'insert': '${t * 60}\n'},
      ],
      images: doc.images,
    );
    final lay = DocLayout.build(doc2);
    final f = lay.paras[0].flow!;
    for (final l in f) {
      expect(l.width, greaterThanOrEqualTo(59), reason: 'Streifen bei ${l.top} zu schmal: ${l.width}');
    }
  });

  test('Kopfzeile: Bild mit Umfluss, Text läuft daneben, Kopf wird so hoch wie nötig', () {
    const t = 'Musterstraße 1, 12345 Musterstadt, Telefon 01234 0000, ';
    final img = _wrapImg('wrap', x: 300, y: 0)
      ..wPt = 120
      ..hPt = 90;
    final doc = FederDoc(
      delta: [
        {'insert': 'Hallo\n'},
      ],
      header: [
        {
          'insert': {docImageEmbed: 'a'},
        },
        {'insert': '${t * 6}\n'},
      ],
      images: {'a': img},
    );
    final lay = DocLayout.build(doc);
    final hf = lay.hfLayoutFor(false, 0);
    expect(hf.paras, isNotEmpty);
    expect(hf.paras.first.flow, isNotNull, reason: 'Kopfzeile läuft um das Bild');
    expect(hf.height, greaterThanOrEqualTo(90));
    expect(lay.hfFree(false, 0), hasLength(1));
    // Text beginnt unterhalb der Kopfzeile
    expect(lay.topOf(0), greaterThanOrEqualTo(DocLayout.headerDist + hf.height));
  });

  test('Ausrichtung: kurze Zeilen werden zentriert und rechtsbündig gesetzt', () {
    FederDoc d(String? align) => FederDoc(
      delta: [
        {'insert': 'Kurz'},
        {'insert': '\n', if (align != null) 'attributes': {'align': align}},
      ],
    );
    double x(String? a) => DocLayout.build(d(a)).caretRect(0)!.rect.left;
    final l = x(null), c = x('center'), r = x('right');
    expect(c, greaterThan(l + 50), reason: 'zentriert');
    expect(r, greaterThan(c + 50), reason: 'rechtsbündig');
  });

  test('Zeilenabstand: Absatz wird entsprechend höher', () {
    const t = 'Der schnelle braune Fuchs springt über den faulen Hund. ';
    FederDoc d(double? lh) => FederDoc(
      delta: [
        {'insert': t * 8},
        {'insert': '\n', if (lh != null) 'attributes': {'line-height': lh}},
      ],
    );
    final a = DocLayout.build(d(1.0)).paras[0].height;
    final b = DocLayout.build(d(null)).paras[0].height;
    final c = DocLayout.build(d(2.0)).paras[0].height;
    expect(b, greaterThan(a));
    expect(c, greaterThan(b * 1.5));
    expect(parseDelta(d(1.5).delta).first.lineHeight, 1.5);
  });

  test('Kopfzeile: {Tagesdatum} wird durch das heutige Datum ersetzt', () {
    final doc = FederDoc(
      delta: [
        {'insert': 'Text\n'},
      ],
      header: [
        {'insert': 'Stand {Tagesdatum}\n'},
      ],
    );
    final hf = DocLayout.build(doc).hfLayoutFor(false, 0);
    final txt = hf.paras.first.src!.runs.map((r) => r.text).join();
    expect(txt, contains(todayText()));
    expect(txt, isNot(contains('{')));
    expect(todayText(DateTime(2026, 3, 5)), '05.03.2026');
  });

  test('Vorlage: {Tagesdatum} im Text wird beim Anlegen ersetzt, in der Kopfzeile bleibt es Feld', () {
    final doc = FederDoc(
      delta: [
        {'insert': 'Datum: {TagesDatum} und {Datum}\n'},
      ],
      header: [
        {'insert': 'Kopf {TagesDatum} {Datum}\n'},
      ],
    );
    final c = doc.instantiate(DateTime(2026, 11, 29));
    expect((c.delta.first as Map)['insert'], 'Datum: 29.11.2026 und 29.11.2026\n');
    expect((c.header.first as Map)['insert'], 'Kopf {TagesDatum} 29.11.2026\n');
    final hf = DocLayout.build(c).hfLayoutFor(false, 0);
    final txt = hf.paras.first.src!.runs.map((r) => r.text).join();
    expect(txt, contains(todayText()));
    expect(txt, isNot(contains('{')));
  });

  test('Zeilenabstand 0,5 und 0,8 wird gesetzt und nach Word übertragen', () {
    double height(double? lh) {
      final doc = FederDoc(
        delta: [
          {'insert': 'Zeile eins\nZeile zwei\nZeile drei'},
          {
            'insert': '\n',
            if (lh != null) 'attributes': {'line-height': lh},
          },
        ],
      );
      final lay = DocLayout.build(doc);
      return lay.paras.last.lineHeights.fold<double>(0, (a, b) => a + b);
    }

    final h10 = height(1.0), h08 = height(0.8), h05 = height(0.5);
    expect(h08, lessThan(h10));
    expect(h05, lessThan(h08));
    final xml = utf8.decode(
      DocxExport.parts(
        FederDoc(
          delta: [
            {'insert': 'A'},
            {
              'insert': '\n',
              'attributes': {'line-height': 0.5},
            },
          ],
        ),
      )['word/document.xml']!,
    );
    expect(xml, contains('w:line="120"'));
  });

  test('Zeichenebene: Striche bleiben je Seite erhalten und kommen ins PDF', () async {
    final doc = FederDoc(
      delta: [
        {'insert': 'Mit freundlichen Grüßen\n'},
      ],
      ink: {
        0: [
          DocStroke(color: 0xFF1D4ED8, w: 1.6, marker: false, pts: [10, 20, 30.04, 40, 55, 41]),
          DocStroke(color: 0xFFFACC15, w: 12, marker: true, pts: [5, 5]),
        ],
        2: [],
      },
    );
    expect(doc.hasInk, isTrue);
    final back = FederDoc.fromJsonString(doc.toJsonString());
    expect(back.ink[0]!.length, 2);
    expect(back.ink[0]![0].pts, [10, 20, 30, 40, 55, 41]);
    expect(back.ink[0]![1].marker, isTrue);
    expect(back.ink.containsKey(2), isFalse);
    expect(FederDoc().hasInk, isFalse);
    final withInk = await PdfExport.build(doc);
    final without = await PdfExport.build(doc, withInk: false);
    expect(withInk.length, greaterThan(without.length));
  });

  test('Ein gedrehtes Bild im Text bekommt eine höhere Zeile und bleibt in seiner Größe', () {
    DocLayout lay(double rot) => DocLayout.build(FederDoc(
      images: {'in': _img(rot: rot)},
      delta: [
        {
          'insert': {docImageEmbed: 'in'},
        },
        {'insert': '\n'},
      ],
    ));
    final flat = lay(0).paras.first;
    final turned = lay(90).paras.first;
    expect(turned.height, greaterThan(flat.height + 40));
    final r = lay(90).imageAtOffset(0)!.image.rect;
    expect([r.width, r.height], [closeTo(100, .1), closeTo(50, .1)]);
  });

  testWidgets('Die Leiste zur Originaldatei erscheint nur beim direkten Bearbeiten', (tester) async {
    Future<void> show() => tester.pumpWidget(MaterialApp(home: Scaffold(body: ExternalOriginalBar(key: UniqueKey(), path: '/_Extern/1/Liste', content: () => ''))));
    await show();
    expect(find.byKey(const Key('extern-to-feder')), findsNothing);
    ExternalFiles.instance.sessions['/_Extern/1/Liste'] = ExternalSession(
      info: const ExternalFileInfo(uri: 'x', name: 'Liste.xlsx', canWrite: true),
      path: '/_Extern/1/Liste',
    );
    addTearDown(ExternalFiles.instance.sessions.clear);
    await show();
    expect(find.byKey(const Key('extern-to-feder')), findsOneWidget);
    expect(find.textContaining('Liste.xlsx'), findsOneWidget);
  });

  test('Papierformat und Querformat bleiben in Feder, Word und OpenDocument erhalten', () {
    final doc = FederDoc(delta: [
      {'insert': 'Text\n'},
    ])..setPage(612, 396);
    for (final back in [FederDoc.fromBytes(doc.toBytes()), DocxImport.parse(DocxExport.bytes(doc)).doc, OdtImport.parse(OdtExport.build(doc)).doc]) {
      expect([back.pageW, back.pageH], [closeTo(612, 1), closeTo(396, 1)]);
    }
    final lay = DocLayout.build(doc);
    expect(lay.pageW, 612);
    expect(FederDoc().pageW, FederDoc.a4W);
  });
}

