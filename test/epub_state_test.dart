import 'package:flutter_test/flutter_test.dart';
import 'package:saber/data/pdf_library/epub_state.dart';
import 'package:saber/data/pdf_library/pdf_library.dart';

PdfBook _b(String rel) => PdfBook(rootName: 'Lib', rel: rel, uri: 'content://x', size: 1, modified: 1);

void main() {
  test('EPUB: Format erkennen, Titel ohne Endung, Schlüssel', () {
    expect(_b('Romane/Dune.EPUB').isEpub, isTrue);
    expect(_b('a/b.pdf').isEpub, isFalse);
    expect(_b('Romane/Dune.epub').title, 'Dune');
    expect(_b('a/Heft.pdf').title, 'Heft');
    expect(_b('Romane/Dune.epub').key, 'Lib/Romane/Dune.epub');
  });

  test('EPUB-Lesestand: Speichern und Lesen; kaputt, falsche Version und leere Werte ergeben nichts', () {
    final m = {'Lib/a.epub': 'epubcfi(/6/4!/4/2)', 'Lib/b.epub': 'epubcfi(/6/8)'};
    expect(EpubState.decode(EpubState.encode(m)), m);
    expect(EpubState.decode('{kaputt'), isEmpty);
    expect(EpubState.decode('{"v":2,"cfi":{"a":"x"}}'), isEmpty);
    expect(EpubState.decode('{"v":1,"cfi":{"a":"","b":3,"c":"ok"}}'), {'c': 'ok'});
    expect(EpubState.decode('[1]'), isEmpty);
  });
}
