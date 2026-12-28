import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:saber/data/ablage/office_carry.dart';
import 'package:saber/data/doc_export.dart';
import 'package:saber/data/doc_import.dart';
import 'package:saber/data/documents.dart';
import 'package:saber/data/odf/ods_io.dart';
import 'package:saber/data/sheet/sheet_model.dart';
import 'package:saber/data/sheet/xlsx_io.dart';

Uint8List _with(Uint8List zip, Map<String, String> add) {
  final a = Archive();
  for (final f in ZipDecoder().decodeBytes(zip)) {
    if (!add.containsKey(f.name)) a.addFile(f);
  }
  for (final e in add.entries) {
    final b = utf8.encode(e.value);
    a.addFile(ArchiveFile(e.key, b.length, b));
  }
  return Uint8List.fromList(ZipEncoder().encode(a));
}

String _part(Uint8List zip, String name) => utf8.decode(ZipDecoder().decodeBytes(zip).findFile(name)!.content as List<int>);

void main() {
  test('Excel: Eigenschaften und Design bleiben erhalten', () {
    final written = XlsxExport.build(Workbook()..setRaw(0, 0, 0, 'x'));
    final original = _with(written, {'docProps/core.xml': '<core>Titel A</core>', 'xl/theme/theme1.xml': '<theme>Design A</theme>'});
    final out = OfficeCarry.apply('a.xlsx', original, written);
    expect(_part(out, 'docProps/core.xml'), contains('Titel A'));
    expect(_part(out, 'xl/theme/theme1.xml'), contains('Design A'));
    expect(_part(out, '[Content_Types].xml'), contains('/xl/theme/theme1.xml'));
    expect(_part(out, 'xl/_rels/workbook.xml.rels'), contains('theme/theme1.xml'));
    expect(_part(out, '_rels/.rels'), contains('docProps/core.xml'));
    expect(XlsxImport.parse(out).workbook.sheets.first.at(0, 0)?.raw, 'x');
    // Ein zweites Mal mit sich selbst als Vorlage ändert nichts.
    expect(OfficeCarry.apply('a.xlsx', out, out), out);
  });

  test('Word: Eigenschaften und Design bleiben erhalten', () async {
    final parts = DocxExport.parts(FederDoc(delta: [
      {'insert': 'Text\n'},
    ]));
    final a = Archive();
    for (final e in parts.entries) {
      a.addFile(ArchiveFile(e.key, e.value.length, e.value));
    }
    final written = Uint8List.fromList(ZipEncoder().encode(a));
    final original = _with(written, {'docProps/custom.xml': '<p>Feld</p>', 'word/theme/theme1.xml': '<theme/>'});
    final out = OfficeCarry.apply('a.docx', original, written);
    expect(_part(out, 'docProps/custom.xml'), contains('Feld'));
    expect(_part(out, 'word/_rels/document.xml.rels'), contains('theme/theme1.xml'));
    expect(DocxImport.parse(out).doc.delta, isNotEmpty);
  });

  test('OpenDocument: Metadaten bleiben erhalten, mimetype zuerst', () {
    final written = OdsExport.build(Workbook()..setRaw(0, 0, 0, 'x'));
    final original = _with(written, {'meta.xml': '<meta>Titel B</meta>'});
    final out = OfficeCarry.apply('a.ods', original, written);
    expect(_part(out, 'meta.xml'), contains('Titel B'));
    expect(ZipDecoder().decodeBytes(out).first.name, 'mimetype');
    expect(OdsImport.parse(out).workbook.sheets.first.at(0, 0)?.raw, 'x');
  });

  test('Kaputte Vorlage: Feders Datei bleibt', () {
    final written = XlsxExport.build(Workbook());
    expect(OfficeCarry.apply('a.xlsx', Uint8List.fromList([1, 2, 3]), written), written);
  });
}
