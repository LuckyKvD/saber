import 'dart:convert';

import 'package:flutter_quill/flutter_quill.dart';
import 'package:flutter_quill/quill_delta.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:saber/data/doc_export.dart';
import 'package:saber/data/doc_import.dart';
import 'package:saber/data/doc_styles.dart';
import 'package:saber/data/documents.dart';
import 'package:saber/data/odf/odt_io.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final style = DocStyle('Merksatz', text: {'bold': true, 'size': '14', 'color': '#c00000'}, block: {'align': 'center'});

  Delta base() => Delta.fromJson([
    {'insert': 'Erster Satz\nZweiter '},
    {'insert': 'schräg', 'attributes': {'italic': true}},
    {'insert': '\n\nEnde\n'},
  ]);

  Delta apply(Delta d, Delta fix) {
    if (fix.isEmpty) return d;
    final doc = Document.fromDelta(d)..compose(fix, ChangeSource.local);
    return doc.toDelta();
  }

  Delta styled() {
    final d = base();
    return apply(d, styleChange(d, paragraphEnds(d, 0, 22), 'm', style));
  }

  List<DocPara> paras(Delta d) => parseDelta(d.toJson());

  test('Zuweisen an mehrere Absätze', () {
    final p = paras(styled());
    expect([for (final x in p) x.style], ['m', 'm', null, null]);
    expect(p[0].align, 'center');
    expect(p[0].runs.single.bold, isTrue);
    expect(p[0].runs.single.size, 14);
    expect(p[1].runs.last.italic, isTrue);
    expect(p[3].runs.single.bold, isFalse);
  });

  test('Schreibmarke trifft nur den eigenen Absatz', () {
    expect(paragraphEnds(base(), 3, 3), {11});
    expect(paragraphEnds(base(), 0, 12), {11});
  });

  test('Ändern: Abweichungen bleiben, Zuordnung lässt sich lösen', () {
    var d = styled();
    d = apply(d, Delta()..retain(5)..retain(1, {'color': '#2e75b6'}));
    final next = DocStyle('Merksatz', text: {'italic': true, 'color': '#548235'});
    d = apply(d, styleChange(d, styledEnds(d, 'm'), 'm', next, old: style));
    final first = paras(d).first;
    expect(first.align, isNull);
    expect(first.runs.first.bold, isFalse);
    expect(first.runs.first.italic, isTrue);
    expect([for (final r in first.runs) r.color], [0xFF548235, 0xFF2E75B6, 0xFF548235]);
    d = apply(d, styleChange(d, styledEnds(d, 'm'), 'm', null));
    expect(styledEnds(d, 'm'), isEmpty);
    expect(paras(d).first.runs.first.italic, isTrue);
  });

  FederDoc sample() {
    var d = styled();
    // Im zweiten Absatz ist ein Stück nicht fett.
    d = apply(d, Delta()..retain(12)..retain(7, {'bold': null}));
    return FederDoc(delta: d.toJson())..styles = {'m': style};
  }

  void check(FederDoc out) {
    final id = out.styles.entries.singleWhere((e) => e.value.name == 'Merksatz').key;
    final s = out.styles[id]!;
    expect(s.text['bold'], isTrue);
    expect(s.text['size'], '14');
    expect(s.text['color'], '#c00000');
    expect(s.block['align'], 'center');
    final p = parseDelta(out.delta);
    expect([for (final x in p) x.style], [id, id, null, null]);
    expect(p[0].align, 'center');
    expect(p[0].runs.single.bold, isTrue);
    expect(p[0].runs.single.size, 14);
    expect(p[0].runs.single.color, 0xFFC00000);
    expect(p[1].runs.first.text, 'Zweiter');
    expect(p[1].runs.first.bold, isFalse);
    expect(p[3].runs.single.bold, isFalse);
  }

  test('Speichern und Laden', () {
    check(FederDoc.fromBytes(sample().toBytes()));
  });

  test('Word: Vorlage in styles.xml, hin und zurück', () {
    final parts = DocxExport.parts(sample());
    expect(utf8.decode(parts['word/styles.xml']!), contains('w:val="Merksatz"'));
    expect(utf8.decode(parts['word/document.xml']!), contains('<w:pStyle w:val="m"/>'));
    check(DocxImport.parse(DocxExport.bytes(sample())).doc);
  });

  test('OpenDocument: benannte Vorlage, hin und zurück', () {
    check(OdtImport.parse(OdtExport.build(sample())).doc);
  });
}
