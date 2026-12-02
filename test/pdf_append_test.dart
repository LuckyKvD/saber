import 'dart:convert';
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


Uint8List _threePagePdf({String page0Extra = ''}) {
  final objs = [
    '<< /Type /Catalog /Pages 2 0 R >>',
    '<< /Type /Pages /Kids [3 0 R 4 0 R] /Count 3 /MediaBox [0 0 200 400] >>',
    '<< /Type /Pages /Parent 2 0 R /Kids [5 0 R 6 0 R] /Count 2 >>',
    '<< /Type /Page /Parent 2 0 R >>',
    '<< /Type /Page /Parent 3 0 R $page0Extra>>',
    '<< /Type /Page /Parent 3 0 R >>',
  ];
  final b = StringBuffer('%PDF-1.4\n');
  final offs = <int>[];
  for (var i = 0; i < objs.length; i++) {
    offs.add(b.length);
    b.write('${i + 1} 0 obj\n${objs[i]}\nendobj\n');
  }
  final x = b.length;
  b.write('xref\n0 ${objs.length + 1}\n0000000000 65535 f \n');
  for (final o in offs) {
    b.write('${o.toString().padLeft(10, '0')} 00000 n \n');
  }
  b.write('trailer\n<< /Size ${objs.length + 1} /Root 1 0 R >>\nstartxref\n$x\n%%EOF\n');
  return Uint8List.fromList(latin1.encode(b.toString()));
}

double _dbl0(Object? v) => v is PdfNum ? double.parse(v.raw) : (v! as num).toDouble();

Uint8List _formPdf() {
  final objs = [
    '<< /Type /Catalog /Pages 2 0 R /AcroForm << /Fields [5 0 R 6 0 R] /NeedAppearances true >> >>',
    '<< /Type /Pages /Kids [3 0 R 4 0 R] /Count 2 /MediaBox [0 0 200 300] >>',
    '<< /Type /Page /Parent 2 0 R /Annots [5 0 R] >>',
    '<< /Type /Page /Parent 2 0 R /Annots [6 0 R] >>',
    '<< /Type /Annot /Subtype /Widget /FT /Tx /T (a) /Rect [10 10 100 30] /P 3 0 R >>',
    '<< /Type /Annot /Subtype /Widget /FT /Tx /T (b) /Rect [10 10 100 30] /P 4 0 R >>',
  ];
  final b = StringBuffer('%PDF-1.4\n');
  final offs = <int>[];
  for (var i = 0; i < objs.length; i++) {
    offs.add(b.length);
    b.write('${i + 1} 0 obj\n${objs[i]}\nendobj\n');
  }
  final x = b.length;
  b.write('xref\n0 ${objs.length + 1}\n0000000000 65535 f \n');
  for (final o in offs) {
    b.write('${o.toString().padLeft(10, '0')} 00000 n \n');
  }
  b.write('trailer\n<< /Size ${objs.length + 1} /Root 1 0 R >>\nstartxref\n$x\n%%EOF\n');
  return Uint8List.fromList(latin1.encode(b.toString()));
}

void _multiPageTests() {
  group('PdfAppender: beliebige Seiten, Striche in Seitenkoordinaten', () {
    test('pageAt findet Seiten im verschachtelten Seitenbaum', () {
      final doc = PdfDoc(_threePagePdf());
      expect((doc.pageAt(0).$1! as PdfRef).n, 5);
      expect((doc.pageAt(1).$1! as PdfRef).n, 6);
      expect((doc.pageAt(2).$1! as PdfRef).n, 4);
      expect(() => doc.pageAt(3), throwsA(isA<PdfAppendError>()));
    });

    test('Striche auf Seite 2 und 3, zweimal hintereinander gespeichert', () {
      final input = _threePagePdf();
      const a = PdfAnnotSpec.stroke(
        page: 1,
        points: [(0.5, 0.25), (0.6, 0.3)],
        rgb: [0, 0, 1],
        width: 0.01,
      );
      const b = PdfAnnotSpec.stroke(
        page: 2,
        points: [(0.1, 0.1)],
        rgb: [1, 0.9, 0],
        width: 0.05,
        alpha: 0.4,
      );
      final once = PdfAppender.build(input, [a, b]).apply(input);
      final twice = PdfAppender.build(once, [a]).apply(once);
      expect(twice.sublist(0, once.length), once);
      final doc = PdfDoc(twice);
      List<Object?> annots(int i) {
        final (_, pg) = doc.pageAt(i);
        final v = doc.res(pg['Annots']);
        return v is List ? v : const [];
      }

      expect(annots(0), isEmpty);
      expect(annots(1).length, 2);
      expect(annots(2).length, 1);
      final first = doc.res(annots(1).first)! as Map<String, Object?>;
      final ink = doc.res(first['InkList'])! as List;
      final pts = doc.res(ink.first)! as List;
      double d(Object? v) => v is PdfNum ? double.parse(v.raw) : (v! as num).toDouble();
      expect(d(pts[0]), closeTo(100, 1e-6));
      expect(d(pts[1]), closeTo(300, 1e-6));
      final marker = doc.res(annots(2).first)! as Map<String, Object?>;
      expect(d(doc.res(marker['CA'])), closeTo(0.4, 1e-9));
    });

    test('Gedrehte Seite: Striche landen richtig, Wiedereinlesen ergibt dieselben Werte', () {
      final input = _threePagePdf(page0Extra: '/Rotate 90 ');
      const a = PdfAnnotSpec.stroke(page: 0, points: [(0.5, 0.25), (0.6, 0.3)], rgb: [1, 0, 0], width: 0.01);
      final out = PdfAppender.build(input, [a]).apply(input);
      final doc = PdfDoc(out);
      final (_, pg) = doc.pageAt(0);
      final annotList = doc.res(pg['Annots'])! as List;
      final ann = doc.res(annotList.first)! as Map<String, Object?>;
      final ink = doc.res((doc.res(ann['InkList'])! as List).first)! as List;
      double d(Object? v) => v is PdfNum ? double.parse(v.raw) : (v! as num).toDouble();
      // 90 Grad: x = v * Breite, y = u * Höhe
      expect(d(ink[0]), closeTo(50, 1e-6));
      expect(d(ink[1]), closeTo(200, 1e-6));
      final (strokes, rot) = PdfAppender.readStrokes(out.length, (dst, off, len) => dst.setRange(off, off + len, out, off), 0);
      expect(rot, 90);
      expect(strokes.length, 1);
      expect(strokes.first.points.first.$1, closeTo(0.5, 1e-6));
      expect(strokes.first.points.first.$2, closeTo(0.25, 1e-6));
      expect(strokes.first.width, closeTo(0.01, 1e-6));
      expect(strokes.first.rgb[0], closeTo(1, 1e-9));
    });

    test('Alle vier Drehungen: Hin- und Rückrechnung stimmt', () {
      for (final rot in [0, 90, 180, 270]) {
        final input = _threePagePdf(page0Extra: '/Rotate $rot ');
        const a = PdfAnnotSpec.stroke(page: 0, points: [(0.2, 0.7), (0.9, 0.1)], rgb: [0, 0, 0], width: 0.02);
        final out = PdfAppender.build(input, [a]).apply(input);
        final (strokes, r) = PdfAppender.readStrokes(out.length, (dst, off, len) => dst.setRange(off, off + len, out, off), 0);
        expect(r, rot);
        expect(strokes.first.points[0].$1, closeTo(0.2, 1e-6), reason: 'u bei $rot');
        expect(strokes.first.points[0].$2, closeTo(0.7, 1e-6), reason: 'v bei $rot');
        expect(strokes.first.points[1].$1, closeTo(0.9, 1e-6));
        expect(strokes.first.points[1].$2, closeTo(0.1, 1e-6));
        expect(strokes.first.width, closeTo(0.02, 1e-6));
      }
    });

    test('Seite drehen setzt /Rotate; Strich entfernen nimmt ihn aus Annots', () {
      final input = _threePagePdf();
      const a = PdfAnnotSpec.stroke(page: 1, points: [(0.5, 0.5)], rgb: [0, 0, 0], width: 0.01);
      final once = PdfAppender.build(input, [a]).apply(input);
      final (strokes, _) = PdfAppender.readStrokes(once.length, (dst, off, len) => dst.setRange(off, off + len, once, off), 1);
      expect(strokes.length, 1);
      final upd = PdfAppender.build(once, const [], remove: {1: {strokes.first.objNum}}, rotate: {1: 270, 2: 90});
      final out = upd.apply(once);
      final doc = PdfDoc(out);
      final (_, p1) = doc.pageAt(1);
      expect(doc.res(p1['Annots']) as List, isEmpty);
      expect(_dbl0(doc.res(p1['Rotate'])), 270);
      final (_, p2) = doc.pageAt(2);
      expect(_dbl0(doc.res(p2['Rotate'])), 90);
      final (again, rot) = PdfAppender.readStrokes(out.length, (dst, off, len) => dst.setRange(off, off + len, out, off), 1);
      expect(again, isEmpty);
      expect(rot, 270);
    });
  });
}

void main() {
  _multiPageTests();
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
    test('Klassische Xref-Tabelle liegt weiter als 64 KB vor dem Dateiende', () {
      final out = BytesBuilder();
      final offs = <int>[];
      void w(String s) => out.add(latin1.encode(s));
      void obj(int n, String body) {
        offs.add(out.length);
        w('$n 0 obj\n$body\nendobj\n');
      }

      w('%PDF-1.4\n');
      obj(1, '<< /Type /Catalog /Pages 2 0 R >>');
      obj(2, '<< /Type /Pages /Count 1 /Kids [3 0 R] >>');
      obj(3, '<< /Type /Page /Parent 2 0 R /MediaBox [0 0 595 842] >>');
      for (var n = 4; n <= 6000; n++) {
        obj(n, 'null');
      }
      final x = out.length;
      w('xref\n0 6001\n0000000000 65535 f \n');
      for (final o in offs) {
        w('${o.toString().padLeft(10, '0')} 00000 n \n');
      }
      w('trailer\n<< /Size 6001 /Root 1 0 R >>\nstartxref\n$x\n%%EOF\n');
      final input = out.toBytes();
      expect(input.length - x, greaterThan(100000));
      void reader(Uint8List dst, int off, int len) => dst.setRange(off, off + len, input, off);
      final mem = PdfAppender.build(input, _specs);
      final sparse = PdfAppender.buildSparse(input.length, reader, (w, h) => _specs);
      expect(sparse.tail, mem.tail);
    });
  });

  group('PdfRewriter: Neuschreiben', () {
    int count(PdfDoc d) {
      var n = 0;
      while (true) {
        try {
          d.pageAt(n);
        } on PdfAppendError {
          return n;
        }
        n++;
      }
    }

    test('hintere Seite entfernen, MediaBox wird übernommen', () {
      final out = PdfRewriter.build(_threePagePdf(), const [PdfRewriteItem.page(0, 0), PdfRewriteItem.page(1, 0)]);
      final d = PdfDoc(out);
      expect(count(d), 2);
      final box = d.pageBox(d.pageAt(0).$2);
      expect((box.$3, box.$4), (200.0, 400.0));
    });

    test('Drehen, Kopieren, Leerseite, Umsortieren', () {
      final out = PdfRewriter.build(_threePagePdf(), const [
        PdfRewriteItem.page(2, 1),
        PdfRewriteItem.page(0, 0),
        PdfRewriteItem.page(0, 0),
        PdfRewriteItem.blank(100, 50),
      ]);
      final d = PdfDoc(out);
      expect(count(d), 4);
      expect(d.pageBox(d.pageAt(0).$2).$5, 90);
      final blank = d.pageBox(d.pageAt(3).$2);
      expect((blank.$3, blank.$4), (100.0, 50.0));
      // Jede Seite ist ein eigenes Objekt (kein doppelter Eintrag im Seitenbaum).
      final refs = {for (var i = 0; i < 4; i++) (d.pageAt(i).$1! as PdfRef).n};
      expect(refs.length, 4);
    });

    test('Formularfelder gelöschter Seiten entfallen, übrige bleiben', () {
      final out = PdfRewriter.build(_formPdf(), const [PdfRewriteItem.page(0, 0)]);
      final d = PdfDoc(out);
      final root = d.res(d.trailer!['Root'])! as Map<String, Object?>;
      final af = d.res(root['AcroForm'])! as Map<String, Object?>;
      expect((d.res(af['Fields'])! as List).length, 1);
      final page = d.pageAt(0).$2;
      expect((d.res(page['Annots'])! as List).length, 1);
    });

    test('annotatedPages: Links und Felder zählen nicht', () {
      final b = _formPdf();
      // Seite 2 bekommt statt Widget eine Textmarker-Annotation.
      // Gleiche Länge, damit die Xref-Offsets stimmen.
      const from = '/Subtype /Widget /FT /Tx /T (b)';
      final txt = latin1.decode(b).replaceFirst(from, '/Subtype /Highlight /T (b)'.padRight(from.length));
      final bytes = Uint8List.fromList(latin1.encode(txt));
      final r = PdfAppender.annotatedPages(bytes.length, (dst, off, len) => dst.setRange(off, off + len, bytes.sublist(off, off + len)));
      expect(r, [1]);
    });

    test('Formular: Felder lesen, Text schreiben (Umlaut), erneut lesen', () {
      final input = _formPdf();
      void rd(Uint8List b, Uint8List dst, int off, int len) => dst.setRange(off, off + len, b.sublist(off, off + len));
      final fields = PdfFormReader.readAll(input.length, (d, o, l) => rd(input, d, o, l));
      expect(fields.length, 2);
      expect(fields[0].kind, 'text');
      expect(fields[0].name, 'a');
      expect(fields[1].page, 1);
      expect(fields[0].l, closeTo(0.05, 1e-9));
      expect(fields[0].t, closeTo(0.9, 1e-9));
      final upd = PdfFormWriter.buildSparse(input.length, (d, o, l) => rd(input, d, o, l), [
        PdfFormChange(fields[0].widgetObj, fields[0].fieldObj, 'text', text: 'Müller (€)'),
      ]);
      final out = upd.apply(input);
      final back = PdfFormReader.readAll(out.length, (d, o, l) => rd(out, d, o, l));
      expect(back[0].value, 'Müller (€)'.replaceAll('€', '€'));
      expect(back[1].value, '');
      final tail = latin1.decode(upd.tail);
      expect(tail.contains('Tj'), isTrue);
      expect(tail.contains('/Helvetica'), isTrue);
      // Datei bleibt lesbar: Seitenbaum und Annotationen intakt.
      final d = PdfDoc(out);
      expect((d.res(d.pageAt(0).$2['Annots'])! as List).length, 1);
    });

    test('Lesezeichen: setzen, lesen, umbenennen, löschen', () {
      var data = _threePagePdf();
      void run(List<PdfBookmarkOp> ops) {
        final cur = data;
        final u = PdfBookmarkWriter.buildSparse(cur.length, (d, o, l) => d.setRange(o, o + l, cur.sublist(o, o + l)), ops);
        data = u.apply(cur);
      }

      List<PdfBookmark> rd() {
        final cur = data;
        return PdfBookmarkReader.readAll(cur.length, (d, o, l) => d.setRange(o, o + l, cur.sublist(o, o + l)));
      }

      expect(rd(), isEmpty);
      run(const [PdfBookmarkOp.add('Eins', 0)]);
      run(const [PdfBookmarkOp.add('Zwei', 2)]);
      var m = rd();
      expect([for (final x in m) x.title], ['Eins', 'Zwei']);
      expect([for (final x in m) x.page], [0, 2]);
      run([PdfBookmarkOp.rename(m[0].objNum, 'Ärger')]);
      m = rd();
      expect(m[0].title, 'Ärger');
      run([PdfBookmarkOp.remove(m[0].objNum)]);
      m = rd();
      expect(m.length, 1);
      expect(m[0].title, 'Zwei');
      run([PdfBookmarkOp.remove(m[0].objNum)]);
      expect(rd(), isEmpty);
      // Seitenbaum ist weiter intakt.
      expect(PdfDoc(data).pageAt(2).$1, isNotNull);
    });

    test('ohne Seiten wird abgelehnt', () {
      expect(() => PdfRewriter.build(_threePagePdf(), const []), throwsA(isA<PdfAppendError>()));
    });
  });
}
