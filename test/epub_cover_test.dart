import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:saber/data/pdf_library/epub_cover.dart';

Uint8List _zip(Map<String, List<int>> files) {
  final a = Archive();
  files.forEach((n, b) => a.addFile(ArchiveFile(n, b.length, b)));
  return Uint8List.fromList(ZipEncoder().encode(a));
}

const _container = '<?xml version="1.0"?><container xmlns="urn:oasis:names:tc:opendocument:xmlns:container"><rootfiles><rootfile full-path="OEBPS/content.opf" media-type="application/oebps-package+xml"/></rootfiles></container>';

String _opf(String manifest, [String meta = '']) =>
    '<?xml version="1.0"?><package xmlns="http://www.idpf.org/2007/opf" version="3.0"><metadata xmlns:dc="http://purl.org/dc/elements/1.1/">$meta</metadata><manifest>$manifest</manifest></package>';

void main() {
  final img = [1, 2, 3, 4, 5];

  test('EPUB-Cover: EPUB 3 (properties=cover-image), Pfad relativ zum OPF', () {
    final z = _zip({
      'META-INF/container.xml': utf8.encode(_container),
      'OEBPS/content.opf': utf8.encode(_opf('<item id="c" href="img/Titel%20Bild.jpg" media-type="image/jpeg" properties="cover-image"/>')),
      'OEBPS/img/Titel Bild.jpg': img,
    });
    expect(EpubCover.extract(z), img);
  });

  test('EPUB-Cover: EPUB 2 (meta cover), Rückfall auf Namen mit „cover“, sonst null', () {
    final z2 = _zip({
      'META-INF/container.xml': utf8.encode(_container),
      'OEBPS/content.opf': utf8.encode(_opf('<item id="x1" href="../pics/a.png" media-type="image/png"/>', '<meta name="cover" content="x1"/>')),
      'pics/a.png': img,
    });
    expect(EpubCover.extract(z2), img);
    final z3 = _zip({
      'META-INF/container.xml': utf8.encode(_container),
      'OEBPS/content.opf': utf8.encode(_opf('<item id="i" href="cover.jpeg" media-type="image/jpeg"/>')),
      'OEBPS/cover.jpeg': img,
    });
    expect(EpubCover.extract(z3), img);
    final z4 = _zip({
      'META-INF/container.xml': utf8.encode(_container),
      'OEBPS/content.opf': utf8.encode(_opf('<item id="t" href="t.xhtml" media-type="application/xhtml+xml"/>')),
    });
    expect(EpubCover.extract(z4), isNull);
    expect(EpubCover.extract(Uint8List.fromList([1, 2, 3])), isNull);
  });
}
