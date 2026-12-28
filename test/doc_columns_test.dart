import 'dart:convert';
import 'package:saber/data/doc_styles.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:saber/data/doc_export.dart';
import 'package:saber/data/doc_import.dart';
import 'package:saber/data/doc_layout.dart';
import 'package:saber/data/documents.dart';
import 'package:saber/data/odf/odt_io.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  FederDoc sample({int lines = 90, int span = 1}) => FederDoc(
    delta: [
      {'insert': 'Titel\n${[for (var i = 0; i < lines; i++) 'Zeile $i'].join('\n')}\n'},
    ],
  )
    ..columns = 2
    ..colSpan = span;

  test('Seitenaufbau: erst die linke, dann die rechte Spalte', () {
    final l = DocLayout.build(sample());
    final parts = l.pages.first.parts;
    expect(parts.first.dx, 0);
    expect(parts.first.width, closeTo(l.contentW, 0.01));
    final right = parts.where((p) => p.dx > 0).toList();
    expect(right, isNotEmpty);
    expect(right.first.dx, closeTo(l.columnW + l.columnGap, 0.01));
    // Die rechte Spalte beginnt unter dem Titel.
    expect(right.first.y, closeTo(parts[1].y, 0.01));
    final one = DocLayout.build(sample()..columns = 1);
    expect(l.pages.length, lessThan(one.pages.length));
  });

  test('Treffer und Schreibmarke in der rechten Spalte', () {
    final l = DocLayout.build(sample());
    final right = l.pages.first.parts.firstWhere((p) => p.dx > 0);
    final offset = l.starts[right.para];
    final caret = l.caretRect(offset)!;
    expect(caret.rect.left, greaterThan(l.left + l.columnW));
    expect(l.offsetAtPoint(0, caret.rect.center), offset);
  });

  void check(FederDoc out) {
    expect(out.columns, 2);
    expect(out.colSpan, 1);
    expect(out.colGap, closeTo(1.25, 0.05));
    expect(parseDelta(out.delta).length, parseDelta(sample(lines: 3).delta).length);
  }

  test('dump', () {
    final doc = sample(lines: 120)
      ..styles = {'m': DocStyle('Merksatz', text: {'bold': true, 'color': '#c00000'}, block: {'align': 'center'})};
    doc.delta = [
      {'insert': 'Titel über alles'},
      {'insert': '\n', 'attributes': {'fsty': 'm', 'align': 'center'}},
      ...doc.delta.skip(0),
    ];
    doc.colSpan = 1;
    void dump(String n, List<int> b) {
      final s = base64Encode(b);
      for (var i = 0; i < s.length; i += 4000) {
        // ignore: avoid_print
        print('DUMP $n ${s.substring(i, i + 4000 > s.length ? s.length : i + 4000)}');
      }
    }

    dump('s.docx', DocxExport.bytes(doc));
    dump('s.odt', OdtExport.build(doc));
  });

  test('Speichern und Laden', () {
    check(FederDoc.fromBytes(sample(lines: 3).toBytes()));
  });

  test('Word hin und zurück', () {
    check(DocxImport.parse(DocxExport.bytes(sample(lines: 3))).doc);
    final all = DocxImport.parse(DocxExport.bytes(sample(lines: 3, span: 0))).doc;
    expect((all.columns, all.colSpan), (2, 0));
  });

  test('OpenDocument hin und zurück', () {
    check(OdtImport.parse(OdtExport.build(sample(lines: 3))).doc);
    final all = OdtImport.parse(OdtExport.build(sample(lines: 3, span: 0))).doc;
    expect((all.columns, all.colSpan), (2, 0));
  });
}
