import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:saber/data/pdf_lab/pdf_append.dart';

// Gleiche Annotationen wie im Python-Prototyp (proto/pdfappend.py), mit dem
// die erwarteten Dateien erzeugt und mit qpdf, PDFium und pikepdf geprüft wurden.
const _specs = [
  PdfAnnotSpec.ink(
    rect: [50, 700, 150, 760],
    points: [(60, 710), (80, 750), (100, 710), (120, 750), (140, 710)],
    rgb: [0.78, 0, 0],
    width: 3,
  ),
  PdfAnnotSpec.highlight(
    rect: [50, 640, 300, 660],
    rgb: [1, 0.92, 0],
    alpha: 0.43,
  ),
];

Uint8List _read(String name) =>
    File('test/fixtures/pdf_append/$name').readAsBytesSync();

void main() {
  group('PdfAppender: anhängendes Update', () {
    for (final n in [
      'classic',
      'objstm',
      'linear',
      'indirect_annots',
      'direct_annots',
      'chain',
      'chain_x',
    ]) {
      test('$n: Ausgabe entspricht Byte für Byte dem geprüften Prototyp', () {
        final input = _read('$n.pdf');
        final upd = PdfAppender.build(input, _specs);
        final out = upd.apply(input);
        expect(out, _read('$n.expected.pdf'));
        expect(upd.originalLength, input.length);
        // Original-Bytes unberührt, Zuwachs klein.
        expect(out.sublist(0, input.length), input);
        expect(upd.tail.length, lessThan(4000));
      });
    }

    test('Ergebnis lässt sich erneut lesen: Seite 1 hat die Annotationen', () {
      final input = _read('classic.pdf');
      final out = PdfAppender.build(input, _specs).apply(input);
      final doc = PdfDoc(out);
      final (_, page) = doc.page1();
      final annots = doc.res(page['Annots']);
      expect(annots, isA<List<Object?>>());
      expect((annots! as List).length, 2);
      final first = doc.res((annots as List).first)! as Map<String, Object?>;
      expect((first['Subtype']! as PdfName).name, 'Ink');
      expect(first['AP'], isNotNull);
    });

    test('Zweimal anhängen ergibt vier Annotationen', () {
      final input = _read('objstm.pdf');
      final once = PdfAppender.build(input, _specs).apply(input);
      final twice = PdfAppender.build(once, _specs).apply(once);
      final doc = PdfDoc(twice);
      final (_, page) = doc.page1();
      expect((doc.res(page['Annots'])! as List).length, 4);
      expect(twice.sublist(0, once.length), once);
    });

    test('Verschlüsselte PDF wird abgelehnt', () {
      expect(
        () => PdfAppender.build(_read('encrypted.pdf'), _specs),
        throwsA(isA<PdfAppendError>()),
      );
    });

    test('Beschädigte Eingaben werfen PdfAppendError (nie etwas anderes)', () {
      final good = _read('classic.pdf');
      final cases = <Uint8List>[
        Uint8List(0),
        Uint8List.fromList(List.generate(500, (i) => (i * 37) & 255)),
        good.sublist(0, good.length - 40), // startxref abgeschnitten
        good.sublist(0, good.length ~/ 2),
      ];
      for (final c in cases) {
        expect(
          () => PdfAppender.build(c, _specs),
          throwsA(isA<PdfAppendError>()),
          reason: 'Länge ${c.length}',
        );
      }
    });
  });

  group('PdfAppender: Bereichslesen (buildSparse)', () {
    for (final n in ['classic', 'objstm', 'linear', 'indirect_annots', 'direct_annots', 'chain', 'chain_x']) {
      test('$n: gleicher Anhang wie im Speicher-Weg', () {
        final input = _read('$n.pdf');
        void reader(Uint8List dst, int off, int len) => dst.setRange(off, off + len, input, off);
        final mem = PdfAppender.build(input, _specs);
        final sparse = PdfAppender.buildSparse(input.length, reader, (w, h) => _specs);
        expect(sparse.originalLength, mem.originalLength);
        expect(sparse.tail, mem.tail);
        final full = sparse.apply(input);
        void reader2(Uint8List dst, int off, int len) => dst.setRange(off, off + len, full, off);
        expect(PdfAppender.countPage1Annots(full.length, reader2), greaterThanOrEqualTo(2));
      });
    }

    test('Seitengröße kommt aus der MediaBox', () {
      final input = _read('classic.pdf');
      void reader(Uint8List dst, int off, int len) => dst.setRange(off, off + len, input, off);
      double? w, h;
      PdfAppender.buildSparse(input.length, reader, (pw, ph) {
        w = pw;
        h = ph;
        return _specs;
      });
      expect(w, greaterThan(100));
      expect(h, greaterThan(100));
    });

    test('Kaputte Eingabe wirft PdfAppendError', () {
      final good = _read('classic.pdf');
      void reader(Uint8List dst, int off, int len) => dst.setRange(off, off + len, good, off);
      expect(
        () => PdfAppender.buildSparse(good.length ~/ 2, reader, (w, h) => _specs),
        throwsA(isA<PdfAppendError>()),
      );
    });
  });
}
