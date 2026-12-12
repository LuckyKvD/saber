import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:xml/xml.dart';

/// Holt das Titelbild aus einer EPUB-Datei (Zip): `container.xml` → OPF → Titelbild laut Manifest.
abstract class EpubCover {
  /// Bytes des Titelbilds (JPEG, PNG, …) oder `null`, wenn keins zu finden ist.
  static Uint8List? extract(Uint8List epub) {
    try {
      final zip = ZipDecoder().decodeBytes(epub);
      final files = <String, List<int>>{};
      for (final f in zip) {
        if (!f.isFile) continue;
        final c = f.content;
        if (c is List<int>) files[f.name.replaceAll('\\', '/')] = c;
      }
      final container = _xml(files['META-INF/container.xml']);
      final opfPath = container?.findAllElements('rootfile').map((e) => e.getAttribute('full-path')).whereType<String>().firstOrNull;
      if (opfPath == null) return null;
      final opf = _xml(files[opfPath]);
      if (opf == null) return null;
      final dir = opfPath.contains('/') ? opfPath.substring(0, opfPath.lastIndexOf('/') + 1) : '';

      final items = [for (final i in opf.findAllElements('item')) i];
      String? href;
      // 1) EPUB 3: Eintrag mit properties="cover-image".
      for (final i in items) {
        if ((i.getAttribute('properties') ?? '').split(RegExp(r'\s+')).contains('cover-image')) {
          href = i.getAttribute('href');
          break;
        }
      }
      // 2) EPUB 2: <meta name="cover" content="id"/>.
      if (href == null) {
        final id = opf.findAllElements('meta').where((m) => m.getAttribute('name') == 'cover').map((m) => m.getAttribute('content')).firstOrNull;
        if (id != null) {
          for (final i in items) {
            if (i.getAttribute('id') == id && (i.getAttribute('media-type') ?? '').startsWith('image/')) {
              href = i.getAttribute('href');
              break;
            }
          }
        }
      }
      // 3) Ein Bild, dessen Id oder Name nach „cover“ aussieht.
      if (href == null) {
        for (final i in items) {
          final h = i.getAttribute('href') ?? '';
          if ((i.getAttribute('media-type') ?? '').startsWith('image/') && (h.toLowerCase().contains('cover') || (i.getAttribute('id') ?? '').toLowerCase().contains('cover'))) {
            href = h;
            break;
          }
        }
      }
      if (href == null) return null;
      final path = _resolve(dir, Uri.decodeFull(href));
      final data = files[path];
      return data == null || data.isEmpty ? null : Uint8List.fromList(data);
    } on Object {
      return null;
    }
  }

  static XmlElement? _xml(List<int>? b) {
    if (b == null) return null;
    try {
      return XmlDocument.parse(utf8.decode(b, allowMalformed: true)).rootElement;
    } on Object {
      return null;
    }
  }

  /// `dir` + `href` mit `..` und `.` aufgelöst.
  static String _resolve(String dir, String href) {
    final out = <String>[];
    for (final part in '$dir$href'.split('/')) {
      if (part == '..') {
        if (out.isNotEmpty) out.removeLast();
      } else if (part.isNotEmpty && part != '.') {
        out.add(part);
      }
    }
    return out.join('/');
  }
}
