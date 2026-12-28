import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:xml/xml.dart';

/// Fehler beim Lesen einer OpenDocument-Datei (.odt, .ods).
class OdfException implements Exception {
  OdfException(this.message);
  final String message;
  @override
  String toString() => message;
}

/// Alle Dateien eines OpenDocument-Pakets (Name → Bytes) samt Medientyp.
class OdfPackage {
  OdfPackage(this.files, this.mime);
  final Map<String, List<int>> files;
  final String mime;

  /// Entpackt [bytes]; wirft [OdfException], wenn es kein Zip oder nicht vom erwarteten Typ ist.
  static OdfPackage open(Uint8List bytes, {required String kind, required String label}) {
    final Archive zip;
    try {
      zip = ZipDecoder().decodeBytes(bytes);
    } catch (_) {
      throw OdfException('Die Datei ist keine gültige $label.');
    }
    final files = <String, List<int>>{};
    for (final f in zip) {
      if (!f.isFile) continue;
      final c = f.content;
      if (c is List<int>) files[f.name.replaceAll('\\', '/')] = c;
    }
    final mime = utf8.decode(files['mimetype'] ?? const [], allowMalformed: true).trim();
    if (!files.containsKey('content.xml')) {
      throw OdfException('Die Datei enthält keinen Inhalt (content.xml fehlt).');
    }
    if (mime.isNotEmpty && !mime.contains('opendocument.$kind')) {
      throw OdfException('Das ist keine $label, sondern: $mime');
    }
    return OdfPackage(files, mime);
  }

  XmlElement? xml(String path) {
    final b = files[path];
    if (b == null) return null;
    try {
      return XmlDocument.parse(utf8.decode(b, allowMalformed: true)).rootElement;
    } catch (_) {
      return null;
    }
  }

  /// Baut das Zip: `mimetype` zuerst und unkomprimiert (so verlangt es ODF).
  static Uint8List build(String mime, Map<String, List<int>> parts) {
    final archive = Archive();
    final m = utf8.encode(mime);
    archive.addFile(ArchiveFile.noCompress('mimetype', m.length, m));
    for (final e in parts.entries) {
      archive.addFile(ArchiveFile(e.key, e.value.length, e.value));
    }
    return Uint8List.fromList(ZipEncoder().encode(archive));
  }
}

// ------------------------------------------------------------ XML-Helfer

/// Attribut nach lokalem Namen (ohne Präfix).
String? odfAttr(XmlElement? e, String name) {
  if (e == null) return null;
  for (final x in e.attributes) {
    if (x.name.local == name) return x.value;
  }
  return null;
}

XmlElement? odfChild(XmlElement? e, String name) {
  if (e == null) return null;
  for (final x in e.childElements) {
    if (x.name.local == name) return x;
  }
  return null;
}

Iterable<XmlElement> odfChildren(XmlElement? e, String name) =>
    e == null ? const [] : e.childElements.where((x) => x.name.local == name);

/// Länge wie `12pt`, `0.5cm`, `10mm`, `1in`, `8px` in Punkt. `null`, wenn nicht lesbar (z. B. Prozent).
double? odfPt(String? s) {
  if (s == null) return null;
  final m = RegExp(r'^\s*(-?[\d.]+)\s*(pt|cm|mm|in|px|pc)?\s*$').firstMatch(s);
  if (m == null) return null;
  final v = double.tryParse(m.group(1)!);
  if (v == null) return null;
  return switch (m.group(2)) {
    'cm' => v * 72 / 2.54,
    'mm' => v * 72 / 25.4,
    'in' => v * 72,
    'px' => v * 0.75,
    'pc' => v * 12,
    _ => v,
  };
}

/// Länge in Zentimetern.
double? odfCm(String? s) {
  final pt = odfPt(s);
  return pt == null ? null : pt * 2.54 / 72;
}

/// `#rrggbb` (klein) oder `null`, wenn keine Farbe.
String? odfColor(String? s) {
  if (s == null) return null;
  final t = s.trim();
  return RegExp(r'^#[0-9a-fA-F]{6}$').hasMatch(t) ? t.toLowerCase() : null;
}

/// Maskiert Text für XML (Inhalt und Attribute).
String odfEsc(String s) => s.replaceAll('&', '&amp;').replaceAll('<', '&lt;').replaceAll('>', '&gt;').replaceAll('"', '&quot;');

/// Text mit Leerzeichen-, Tab- und Zeilenumbruch-Elementen, wie ODF sie verlangt.
String odfText(String s) {
  final b = StringBuffer();
  var spaces = 0;
  void flush() {
    if (spaces == 0) return;
    b.write(' ');
    if (spaces > 1) b.write('<text:s text:c="${spaces - 1}"/>');
    spaces = 0;
  }

  for (final r in s.runes) {
    final ch = String.fromCharCode(r);
    if (ch == ' ') {
      spaces++;
      continue;
    }
    flush();
    switch (ch) {
      case '\t':
        b.write('<text:tab/>');
      case '\n':
        b.write('<text:line-break/>');
      case '&':
        b.write('&amp;');
      case '<':
        b.write('&lt;');
      case '>':
        b.write('&gt;');
      default:
        // Steuerzeichen sind in XML verboten
        if (r >= 0x20 || r == 0x9 || r == 0xA) b.write(ch);
    }
  }
  flush();
  return b.toString();
}

const odfNs =
    'xmlns:office="urn:oasis:names:tc:opendocument:xmlns:office:1.0" '
    'xmlns:style="urn:oasis:names:tc:opendocument:xmlns:style:1.0" '
    'xmlns:text="urn:oasis:names:tc:opendocument:xmlns:text:1.0" '
    'xmlns:table="urn:oasis:names:tc:opendocument:xmlns:table:1.0" '
    'xmlns:draw="urn:oasis:names:tc:opendocument:xmlns:drawing:1.0" '
    'xmlns:fo="urn:oasis:names:tc:opendocument:xmlns:xsl-fo-compatible:1.0" '
    'xmlns:xlink="http://www.w3.org/1999/xlink" '
    'xmlns:svg="urn:oasis:names:tc:opendocument:xmlns:svg-compatible:1.0" '
    'xmlns:number="urn:oasis:names:tc:opendocument:xmlns:datastyle:1.0" '
    'xmlns:manifest="urn:oasis:names:tc:opendocument:xmlns:manifest:1.0" '
    'xmlns:of="urn:oasis:names:tc:opendocument:xmlns:of:1.2" '
    'xmlns:dc="http://purl.org/dc/elements/1.1/" '
    'xmlns:meta="urn:oasis:names:tc:opendocument:xmlns:meta:1.0"';

const odfXmlHead = '<?xml version="1.0" encoding="UTF-8"?>\n';

/// `META-INF/manifest.xml` für [mime] und die übrigen Dateien [names].
String odfManifest(String mime, Iterable<String> names) {
  final b = StringBuffer(
    '$odfXmlHead<manifest:manifest xmlns:manifest="urn:oasis:names:tc:opendocument:xmlns:manifest:1.0" manifest:version="1.2">'
    '<manifest:file-entry manifest:full-path="/" manifest:version="1.2" manifest:media-type="$mime"/>',
  );
  for (final n in names) {
    final type = switch (n.substring(n.lastIndexOf('.') + 1)) {
      'xml' => 'text/xml',
      'png' => 'image/png',
      'jpg' || 'jpeg' => 'image/jpeg',
      'gif' => 'image/gif',
      'bmp' => 'image/bmp',
      'webp' => 'image/webp',
      _ => '',
    };
    b.write('<manifest:file-entry manifest:full-path="${odfEsc(n)}" manifest:media-type="$type"/>');
  }
  b.write('</manifest:manifest>');
  return b.toString();
}
