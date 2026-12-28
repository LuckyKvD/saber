import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:flutter/services.dart';
import 'package:flutter_quill/flutter_quill.dart';
import 'package:flutter_quill/quill_delta.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:saber/data/doc_changes.dart';
import 'package:saber/data/doc_export.dart';
import 'package:saber/data/doc_import.dart';
import 'package:saber/data/documents.dart';
import 'package:saber/data/odf/odt_io.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  TrackingController controller(String text, {bool Function()? recording}) => TrackingController(
    document: Document.fromJson([
      {'insert': '$text\n'},
    ]),
    selection: const TextSelection.collapsed(offset: 0),
    recording: recording ?? () => true,
  );

  void replace(TrackingController c, int at, int len, String text) =>
      c.replaceText(at, len, text, TextSelection.collapsed(offset: at + text.length));

  String plain(Delta d) => d.toList().map((o) => o.data is String ? o.data as String : '▢').join();

  String accepted(Delta d) => plain(d.compose(resolveChanges(d, accept: true)));
  String rejected(Delta d) => plain(d.compose(resolveChanges(d, accept: false)));

  test('Einfügen, Löschen und Ersetzen werden aufgezeichnet', () {
    final c = controller('Der alte Text');
    replace(c, 4, 4, 'neue');
    replace(c, 0, 0, 'A ');
    final d = c.document.toDelta();
    expect(accepted(d), 'A Der neue Text\n');
    expect(rejected(d), 'Der alte Text\n');
    final revs = docRevisions(d);
    expect([for (final r in revs) (r.deleted, r.text)], [(false, 'A '), (false, 'neue'), (true, 'alte')]);
    expect(revs.every((r) => r.author == docOwnAuthor), isTrue);
  });

  test('Selbst Eingefügtes verschwindet beim Löschen, Rückschritt löscht weiter nach links', () {
    final c = controller('Haus');
    replace(c, 4, 0, 'boot');
    replace(c, 7, 1, '');
    expect(plain(c.document.toDelta()), 'Hausboo\n');
    replace(c, 3, 1, '');
    expect(c.selection.start, 3);
    replace(c, 2, 1, '');
    final d = c.document.toDelta();
    expect(accepted(d), 'Haboo\n');
    expect(rejected(d), 'Haus\n');
  });

  test('Neuer Absatz und gelöschter Absatzwechsel', () {
    final c = controller('EinsZwei');
    replace(c, 4, 0, '\n');
    var d = c.document.toDelta();
    expect(accepted(d), 'Eins\nZwei\n');
    expect(rejected(d), 'EinsZwei\n');

    final e = controller('Eins\nZwei');
    replace(e, 4, 1, '');
    d = e.document.toDelta();
    expect(accepted(d), 'EinsZwei\n');
    expect(rejected(d), 'Eins\nZwei\n');
  });

  test('Ohne Aufzeichnen erbt neuer Text keine Markierung', () {
    var on = true;
    final c = controller('ab', recording: () => on);
    replace(c, 1, 0, 'X');
    on = false;
    replace(c, 2, 0, 'Y');
    expect([for (final r in docRevisions(c.document.toDelta())) r.text], ['X']);
  });

  test('Zusammengesetzte Änderung', () {
    final c = controller('eins zwei drei');
    c.composeTracked(Delta()..retain(5)..delete(4)..insert('2'), c.selection);
    final d = c.document.toDelta();
    expect(accepted(d), 'eins 2 drei\n');
    expect(rejected(d), 'eins zwei drei\n');
  });

  test('Eine einzelne Änderung annehmen', () {
    final c = controller('abc');
    replace(c, 0, 0, '1');
    replace(c, 4, 0, '2');
    var d = c.document.toDelta();
    d = d.compose(resolveChanges(d, accept: false, only: docRevisions(d).first));
    expect(plain(d), 'abc2\n');
    expect(docRevisions(d).single.text, '2');
  });

  test('Änderungen in Tabellenzellen', () {
    final mark = docChangeValue('Test', DateTime.utc(2026));
    final row = DocTableRow(
      table: 't1',
      widths: [1],
      cells: [
        [
          {'insert': 'alt', 'attributes': {docDelAttr: mark}},
          {'insert': 'neu', 'attributes': {docInsAttr: mark}},
          {'insert': '\n'},
        ],
      ],
    );
    final d = Delta()
      ..insert({docRowEmbed: row.encode()})
      ..insert('\n');
    expect(docRevisions(d).single.inCells, isTrue);
    final out = d.compose(resolveChanges(d, accept: true, only: docRevisions(d).single));
    final cells = DocTableRow.parse((out.toList().first.data! as Map)[docRowEmbed] as String).cells;
    expect(plain(Delta.fromJson(cells.single)), 'neu\n');
  });

  FederDoc sample() {
    final a = docChangeValue('Anna Muster', DateTime.utc(2026, 1, 2, 3, 4, 5));
    return FederDoc(
      delta: [
        {'insert': 'Vorher '},
        {'insert': 'weg', 'attributes': {docDelAttr: a}},
        {'insert': 'dazu', 'attributes': {docInsAttr: a}},
        {'insert': ' nachher'},
        {'insert': '\n', 'attributes': {docDelAttr: a}},
        {'insert': 'Zweite Zeile'},
        {'insert': '\n', 'attributes': {docInsAttr: a}},
        {'insert': 'Ende\n'},
      ],
    )..trackChanges = true;
  }

  void check(FederDoc out) {
    final d = Delta.fromJson(out.delta);
    final want = Delta.fromJson(sample().delta);
    expect(accepted(d), accepted(want));
    expect(rejected(d), rejected(want));
    expect(docRevisions(d).map((r) => r.author).toSet(), {'Anna Muster'});
    expect(out.trackChanges, isTrue);
  }

  test('dump', () {
    void dump(String n, List<int> b) {
      final s = base64Encode(b);
      for (var i = 0; i < s.length; i += 4000) {
        // ignore: avoid_print
        print('DUMP $n ${s.substring(i, i + 4000 > s.length ? s.length : i + 4000)}');
      }
    }

    dump('c.docx', DocxExport.bytes(sample()));
    dump('c.odt', OdtExport.build(sample()));
  });

  test('Speichern und Laden', () {
    check(FederDoc.fromBytes(sample().toBytes()));
  });

  test('Word hin und zurück', () {
    final files = DocxExport.parts(sample());
    final zip = Archive();
    for (final e in files.entries) {
      zip.addFile(ArchiveFile(e.key, e.value.length, e.value));
    }
    final bytes = Uint8List.fromList(ZipEncoder().encode(zip));
    check(DocxImport.parse(bytes).doc);
  });

  test('OpenDocument hin und zurück', () {
    check(OdtImport.parse(OdtExport.build(sample())).doc);
  });
}
