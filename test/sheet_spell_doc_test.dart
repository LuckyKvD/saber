import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:saber/data/documents.dart';
import 'package:saber/pages/document/table_edit.dart';
import 'package:saber/data/sheet/sheet_model.dart';
import 'package:saber/data/sheet/sheet_spell.dart';
import 'package:saber/data/sheet/sheet_to_doc.dart';
import 'package:saber/data/spell_check.dart';

/// Einfacher Prüfer für Tests: „Fehlren“ und „Tehst“ sind falsch.
Future<List<SpellIssue>> fake(String text) async {
  final out = <SpellIssue>[];
  for (final w in ['Fehlren', 'Tehst']) {
    var i = text.indexOf(w);
    while (i >= 0) {
      out.add(SpellIssue(i, w.length, w));
      i = text.indexOf(w, i + 1);
    }
  }
  out.sort((a, b) => a.start.compareTo(b.start));
  return out;
}

Workbook sample() {
  final w = Workbook();
  w.setInput(0, 0, 0, 'Name');
  w.setInput(0, 1, 0, 'Wert');
  w.setInput(0, 0, 1, 'Ein Fehlren hier');
  w.setInput(0, 1, 1, '12,5');
  w.setInput(0, 0, 2, 'Tehst und Fehlren');
  w.setInput(0, 1, 2, '=B2*2');
  w.setInput(0, 0, 3, '12345');
  return w;
}

void main() {
  group('Rechtschreibung in Tabellen', () {
    test('findet nur Textzellen, keine Zahlen und Formeln', () async {
      final w = sample();
      final hits = await scanSheet(w, 0, check: fake);
      expect([for (final h in hits) '${h.col},${h.row},${h.issue.word}'], ['0,1,Fehlren', '0,2,Tehst', '0,2,Fehlren']);
    });

    test('Bereich und Ignorieren', () async {
      final w = sample();
      final inRange = await scanSheet(w, 0, range: (c1: 0, r1: 2, c2: 1, r2: 2), check: fake);
      expect(inRange.length, 2);
      final ign = await scanSheet(w, 0, check: fake, ignore: {'Fehlren'});
      expect([for (final h in ign) h.issue.word], ['Tehst']);
    });

    test('Ersetzen ändert die Zelle und Folgefunde bleiben auffindbar', () async {
      final w = sample();
      var hits = await scanSheet(w, 0, check: fake);
      expect(replaceHit(w, 0, hits[1], 'Test'), isTrue);
      expect(w.rawAt(0, 0, 2), 'Test und Fehlren');
      hits = await scanSheet(w, 0, check: fake);
      expect(hits.length, 2);
      final last = hits.last;
      expect(replaceHit(w, 0, last, 'Fehler'), isTrue);
      expect(w.rawAt(0, 0, 2), 'Test und Fehler');
      // veralteter Fund wird abgewiesen
      expect(replaceHit(w, 0, hits.first, 'x'), isTrue);
      expect(replaceHit(w, 0, hits.first, 'y'), isFalse);
    });

    test('Gesperrte Zellen werden übersprungen und gemeldet', () async {
      final w = sample();
      w.sheets[0].protected = true;
      var skipped = -1;
      final hits = await scanSheet(w, 0, check: fake, onSkipped: (n) => skipped = n);
      expect(hits, isEmpty);
      expect(skipped, 2);
    });

    test('Echtes Wörterbuch: Fehlerhafte Zelle wird gefunden', () async {
      TestWidgetsFlutterBinding.ensureInitialized();
      UserDictionary.words.clear();
      final w = Workbook();
      w.setInput(0, 0, 0, 'Dies ist ein Fehlren im Satz');
      final hits = await scanSheet(w, 0, check: SpellCheck.check);
      expect([for (final h in hits) h.issue.word], contains('Fehlren'));
    });
  });

  group('Tabelle → Dokumenttabelle', () {
    test('Bereich lesen', () {
      expect(parseSheetBox('a1:c6'), (c1: 0, r1: 0, c2: 2, r2: 5));
      expect(parseSheetBox(r'$B$2'), (c1: 1, r1: 1, c2: 1, r2: 1));
      expect(parseSheetBox('C3:A1'), (c1: 0, r1: 0, c2: 2, r2: 2));
      expect(parseSheetBox('Quatsch'), isNull);
      expect(parseSheetBox(''), isNull);
    });

    test('Genutzter Bereich', () {
      final w = sample();
      expect(usedBox(w, 0), (c1: 0, r1: 0, c2: 1, r2: 3));
    });

    test('Zeilen: Anzeigewerte, Kopfzeile fett, Zahlen rechts, Breiten summieren sich zu 1', () {
      final w = sample();
      final rows = sheetBoxToRows(w, 0, usedBox(w, 0), tableId: 't1');
      expect(rows.length, 4);
      expect(rows.first.header, isTrue);
      expect(rows[1].cells[0].first['insert'], 'Ein Fehlren hier');
      expect(rows.first.cells[0].first['attributes'], {'bold': true});
      expect(rows[1].cells[1].first['insert'], '12,5');
      expect(rows[1].cells[1].last['attributes'], {'align': 'right'});
      expect(rows[2].cells[1].first['insert'], '25');
      expect(rows[1].cells[0].last['attributes'], isNull);
      final sum = rows.first.widths.fold<double>(0, (a, b) => a + b);
      expect(sum, closeTo(1, 1e-9));
      expect(rows.first.widths.length, 2);
    });

    test('Ausgeblendete Zeilen entfallen', () {
      final w = sample();
      w.sheets[0].hiddenRows.add(2);
      final rows = sheetBoxToRows(w, 0, usedBox(w, 0), tableId: 't1');
      expect(rows.length, 3);
    });

    test('Verknüpfung bleibt beim Speichern erhalten und lässt sich lösen', () {
      final w = sample();
      final src = {'p': '/x', 'si': 0, 'n': 'Tabelle1', 'r': 'A1:B4', 'h': 1};
      final rows = sheetBoxToRows(w, 0, usedBox(w, 0), tableId: 't1', src: src);
      expect(rows.every((r) => r.src != null), isTrue);
      expect(DocTableRow.parse(rows[1].encode()).src, src);
      final img = DocImage(data: Uint8List(0), ext: 'png', wPt: 100, hPt: 10, rows: rows);
      expect(applyObjTableAction(img, 0, 0, TableAction.unlink), isFalse);
      expect(img.rows!.every((r) => r.src == null), isTrue);
      expect(img.rows!.length, 4);
    });
  });
}
