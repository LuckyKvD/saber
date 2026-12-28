import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:saber/data/doc_export.dart';
import 'package:saber/data/doc_import.dart';
import 'package:saber/data/documents.dart';
import 'package:saber/data/odf/odt_io.dart';


void _dump(String name, List<int> bytes) {
  final b = base64Encode(bytes);
  for (var i = 0; i < b.length; i += 4000) {
    // ignore: avoid_print
    print('DUMP $name ${b.substring(i, i + 4000 > b.length ? b.length : i + 4000)}');
  }
}

void main() {
  final doc = FederDoc(
    delta: [
      {'insert': 'Ein Satz'},
      {
        'insert': {docCommentEmbed: docCommentValue('Autor A', 'Bitte prüfen <&>\nzweite Zeile')},
      },
      {'insert': ' mit Ende.\n'},
    ],
  );

  String? comment(List<dynamic> ops) {
    for (final op in ops) {
      final insert = (op as Map)['insert'];
      if (insert is Map && insert[docCommentEmbed] != null) return '${insert[docCommentEmbed]}';
    }
    return null;
  }

  test('Marke: Autor und Text', () {
    expect(docComment(docCommentValue('A', 'x')), (author: 'A', text: 'x'));
    expect(docComment('nur Text'), (author: '', text: 'nur Text'));
  });

  test('Word: echter Kommentar, hin und zurück', () async {
    final parts = DocxExport.parts(doc);
    String part(String n) => utf8.decode(parts[n]!);
    expect(part('word/comments.xml'), contains('Autor A'));
    expect(part('word/document.xml'), contains('commentReference'));
    expect(part('[Content_Types].xml'), contains('/word/comments.xml'));
    expect(part('word/_rels/document.xml.rels'), contains('relationships/comments'));
    final zip = Archive();
    for (final e in parts.entries) {
      zip.addFile(ArchiveFile(e.key, e.value.length, e.value));
    }
    final back = DocxImport.parse(Uint8List.fromList(ZipEncoder().encode(zip)));
    expect(comment(back.doc.delta), docCommentValue('Autor A', 'Bitte prüfen <&>\nzweite Zeile'));
  });

  test('dump', () {
    final zip = Archive();
    for (final e in DocxExport.parts(doc).entries) {
      zip.addFile(ArchiveFile(e.key, e.value.length, e.value));
    }
    _dump('docx', ZipEncoder().encode(zip));
    _dump('odt', OdtExport.build(doc));
  });

  test('OpenDocument: Anmerkung, hin und zurück', () {
    final bytes = OdtExport.build(doc);
    final back = OdtImport.parse(Uint8List.fromList(bytes));
    expect(comment(back.doc.delta), docCommentValue('Autor A', 'Bitte prüfen <&>\nzweite Zeile'));
  });
}
