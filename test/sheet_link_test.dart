import 'package:flutter_test/flutter_test.dart';
import 'package:saber/data/sheet/sheet_link.dart';
import 'package:saber/data/sheet/sheet_model.dart';
import 'package:saber/data/sheet/xlsx_io.dart';

void main() {
  test('Ziele werden geprüft und ergänzt', () {
    expect(SheetLink.normalize('example.org'), 'https://example.org');
    expect(SheetLink.normalize('https://example.org/a'), 'https://example.org/a');
    expect(SheetLink.normalize('max@example.org'), 'mailto:max@example.org');
    expect(SheetLink.normalize('tel:+491234'), 'tel:+491234');
    expect(SheetLink.normalize('javascript:alert(1)'), isNull);
    expect(SheetLink.normalize('file:///etc/passwd'), isNull);
    expect(SheetLink.normalize('   '), isNull);
    expect(SheetLink.normalize('#Tabelle2!B3'), '#Tabelle2!B3');
    expect(SheetLink.normalize('#Mein Blatt!B3'), '#Mein Blatt!B3');
    expect(SheetLink.normalize('#kaputt'), isNull);
    expect(SheetLink.normalize('wort'), isNull);
  });

  test('Interne Ziele werden zerlegt', () {
    final i = SheetLink.internal("#'Mein Blatt'!C4")!;
    expect(i.sheet, 'Mein Blatt');
    expect(i.col, 2);
    expect(i.row, 3);
    expect(SheetLink.internal('#A1')!.sheet, '');
    expect(SheetLink.internal('https://example.org'), isNull);
  });

  test('Links bleiben beim Speichern und bei Excel erhalten; alte Dateien ohne Links gehen', () {
    final w = Workbook();
    w.setInput(0, 0, 0, 'Seite');
    w.setLink(0, 0, 0, 'https://example.org/a?x=1&y=2');
    w.setInput(0, 1, 2, 'Mail');
    w.setLink(0, 1, 2, 'mailto:max@example.org');
    w.setInput(0, 2, 2, 'Sprung');
    w.setLink(0, 2, 2, '#Tabelle1!A1');
    expect(w.linkAt(0, 0, 0), 'https://example.org/a?x=1&y=2');

    final j = Workbook.fromJsonString(w.toJsonString());
    expect(j.linkAt(0, 0, 0), 'https://example.org/a?x=1&y=2');
    expect(j.linkAt(0, 2, 2), '#Tabelle1!A1');

    final x = XlsxImport.parse(XlsxExport.build(w)).workbook;
    expect(x.linkAt(0, 0, 0), 'https://example.org/a?x=1&y=2');
    expect(x.linkAt(0, 1, 2), 'mailto:max@example.org');
    expect(x.linkAt(0, 2, 2), '#Tabelle1!A1');
    expect(x.linkAt(0, 5, 5), isNull);

    w.setLink(0, 0, 0, null);
    expect(w.linkAt(0, 0, 0), isNull);
    final plain = Workbook()..setInput(0, 0, 0, 'x');
    expect(Workbook.fromJsonString(plain.toJsonString()).sheets[0].links, isEmpty);
  });

  test('Links wandern mit, wenn Zeilen eingefügt werden', () {
    final w = Workbook();
    w.setInput(0, 0, 1, 'x');
    w.setLink(0, 0, 1, 'https://example.org');
    w.insertRows(0, 0, 2);
    expect(w.linkAt(0, 0, 3), 'https://example.org');
    expect(w.linkAt(0, 0, 1), isNull);
  });
}
