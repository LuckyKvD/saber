import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';

/// Nimmt beim Speichern aus der bisherigen Datei mit, was Feder selbst nicht schreibt:
/// Dokumenteigenschaften und (bei Word und Excel) das Farb- und Schriftdesign.
/// Geht dabei etwas schief, bleibt die von Feder geschriebene Datei unverändert.
abstract class OfficeCarry {
  static Uint8List apply(String name, Uint8List original, Uint8List written) {
    final i = name.lastIndexOf('.');
    final ext = i < 0 ? '' : name.substring(i + 1).toLowerCase();
    try {
      return switch (ext) {
            'docx' => _ooxml(original, written, main: 'word', mainPart: 'document.xml'),
            'xlsx' => _ooxml(original, written, main: 'xl', mainPart: 'workbook.xml'),
            'odt' || 'ods' => _odf(original, written),
            _ => null,
          } ??
          written;
    } catch (_) {
      return written;
    }
  }

  static Map<String, List<int>> _files(Uint8List zip) => {
    for (final f in ZipDecoder().decodeBytes(zip))
      if (f.isFile) f.name: f.content as List<int>,
  };

  static Uint8List _pack(Map<String, List<int>> files) {
    final a = Archive();
    for (final e in files.entries) {
      // `mimetype` muss bei OpenDocument zuerst und unkomprimiert bleiben (die Reihenfolge bleibt erhalten).
      a.addFile(e.key == 'mimetype' ? ArchiveFile.noCompress(e.key, e.value.length, e.value) : ArchiveFile(e.key, e.value.length, e.value));
    }
    return Uint8List.fromList(ZipEncoder().encode(a));
  }

  static Uint8List? _odf(Uint8List original, Uint8List written) {
    final meta = _files(original)['meta.xml'];
    if (meta == null) return null;
    final out = _files(written);
    // Nur ersetzen, wenn Feder selbst eine meta.xml angelegt hat (dann steht sie auch im Inhaltsverzeichnis).
    if (!out.containsKey('meta.xml')) return null;
    out['meta.xml'] = meta;
    return _pack(out);
  }

  static const _rel = 'http://schemas.openxmlformats.org/officeDocument/2006/relationships';
  static const _props = <String, (String, String)>{
    'docProps/core.xml': (
      'http://schemas.openxmlformats.org/package/2006/relationships/metadata/core-properties',
      'application/vnd.openxmlformats-package.core-properties+xml',
    ),
    'docProps/custom.xml': ('$_rel/custom-properties', 'application/vnd.openxmlformats-officedocument.custom-properties+xml'),
  };

  static Uint8List? _ooxml(Uint8List original, Uint8List written, {required String main, required String mainPart}) {
    final from = _files(original), out = _files(written);
    var types = utf8.decode(out['[Content_Types].xml']!);
    var root = utf8.decode(out['_rels/.rels']!);
    var changed = false;

    void override(String part, String type) {
      if (types.contains('PartName="/$part"')) return;
      types = types.replaceFirst('</Types>', '<Override PartName="/$part" ContentType="$type"/></Types>');
    }

    for (final e in _props.entries) {
      final data = from[e.key];
      if (data == null || out.containsKey(e.key)) continue;
      out[e.key] = data;
      override(e.key, e.value.$2);
      root = root.replaceFirst('</Relationships>', '<Relationship Id="rIdCarry${e.key.hashCode.abs()}" Type="${e.value.$1}" Target="${e.key}"/></Relationships>');
      changed = true;
    }

    final theme = '$main/theme/theme1.xml';
    final data = from[theme];
    // Ein Design mit eigenen Bildverweisen bräuchte weitere Teile; dann lieber weglassen.
    if (data != null && !out.containsKey(theme) && !from.containsKey('$main/theme/_rels/theme1.xml.rels')) {
      final relsName = '$main/_rels/$mainPart.rels';
      var rels = out[relsName] == null
          ? '<?xml version="1.0" encoding="UTF-8" standalone="yes"?><Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships"></Relationships>'
          : utf8.decode(out[relsName]!);
      if (!rels.contains('/theme"')) {
        rels = rels.replaceFirst('</Relationships>', '<Relationship Id="rIdCarryTheme" Type="$_rel/theme" Target="theme/theme1.xml"/></Relationships>');
        out[relsName] = utf8.encode(rels);
        out[theme] = data;
        override(theme, 'application/vnd.openxmlformats-officedocument.theme+xml');
        changed = true;
      }
    }
    if (!changed) return null;
    out['[Content_Types].xml'] = utf8.encode(types);
    out['_rels/.rels'] = utf8.encode(root);
    return _pack(out);
  }
}
