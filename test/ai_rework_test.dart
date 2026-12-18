import 'dart:async';

import 'package:dart_quill_delta/dart_quill_delta.dart';
import 'package:flutter_quill/flutter_quill.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/data/ai/ai_rework.dart';
import 'package:saber/data/sheet/sheet_model.dart';
import 'package:saber/pages/ai/ai_rework_dialog.dart';

Document _doc() => Document.fromDelta(
  Delta()
    ..insert('Titel')
    ..insert('\n', {'header': 1})
    ..insert('Eins\nZwei\nDrei\n'),
);

String _plain(Document d) => d.toPlainText();

Workbook _book() {
  final wb = Workbook();
  wb.setInput(0, 0, 0, 'Posten');
  wb.setInput(0, 1, 0, 'Wert');
  wb.setInput(0, 0, 1, 'x');
  wb.setInput(0, 1, 1, '3');
  wb.setInput(0, 0, 2, 'y');
  wb.setInput(0, 1, 2, '4');
  wb.setInput(0, 1, 3, '=SUMME(B2:B3)');
  return wb;
}

void main() {
  group('Dokument', () {
    test('Absätze und Anfrage mit gesperrten Objekten', () {
      final paras = AiRework.paragraphsOf('A\n\uFFFC\nB\n');
      expect(paras, ['A', '\uFFFC', 'B']);
      final req = AiRework.docRequest(paras, ' kürzen ');
      expect(req, contains('Auftrag: kürzen'));
      expect(req, contains('[2] [Objekt]'));
      expect(req, contains('[3] B'));
    });

    test('Antwort lesen: ändern, löschen, einfügen, Unbekanntes und Objekte ignorieren', () {
      final paras = ['Titel', 'Eins', '\uFFFC', 'Drei'];
      final e = AiRework.parseDoc(
        '```\n[2] Eins neu\nNeuer Absatz\n\n[3] Hack\n[4] [LÖSCHEN]\n[9] Nix\n[1] Titel\n```',
        paras,
      );
      expect(e.replace, {1: 'Eins neu'});
      expect(e.delete, {3});
      expect(e.insertAfter, {
        1: ['Neuer Absatz'],
      });
      expect(AiRework.parseDoc('Nur Plauderei ohne Nummern', paras).isEmpty, isTrue);
    });

    test('Delta ändert, entfernt und fügt ein; Überschrift bleibt Überschrift', () {
      final d = _doc();
      final paras = AiRework.paragraphsOf(_plain(d));
      expect(paras, ['Titel', 'Eins', 'Zwei', 'Drei']);
      final edits = DocEdits(
        replace: {0: 'Neuer Titel', 3: 'Drei neu'},
        delete: {1},
        insertAfter: {
          2: ['Nach Zwei'],
        },
      );
      d.compose(AiRework.docDelta(paras, edits), ChangeSource.local);
      expect(_plain(d), 'Neuer Titel\nZwei\nNach Zwei\nDrei neu\n');
      final ops = d.toDelta().toJson();
      expect(ops.first['insert'], 'Neuer Titel');
      expect(ops[1]['attributes'], {'header': 1});
    });

    test('letzten Absatz entfernen leert ihn nur; Einfügen am Ende', () {
      final d = _doc();
      final paras = AiRework.paragraphsOf(_plain(d));
      d.compose(
        AiRework.docDelta(
          paras,
          DocEdits(
            delete: {3},
            insertAfter: {
              3: ['Ganz hinten'],
            },
          ),
        ),
        ChangeSource.local,
      );
      expect(_plain(d), 'Titel\nEins\nZwei\n\nGanz hinten\n');
    });
  });

  group('Tabelle', () {
    test('Antwort lesen und auffüllen', () {
      final rows = AiRework.parseSheet('```\nA\tB\tC\nx\n```');
      expect(rows, [
        ['A', 'B', 'C'],
        ['x', '', ''],
      ]);
      expect(AiRework.parseSheet('  \n'), isNull);
    });

    test('Umarbeiten: neue Spalte mit Formeln, Änderungen und Fehler werden erkannt', () {
      final wb = _book();
      final old = [
        for (var r = 0; r < 4; r++) [for (var c = 0; c < 2; c++) wb.rawAt(0, c, r)],
      ];
      final req = AiRework.sheetRequest('Anteil', sheetName: 'Blatt 1', col: 0, row: 0, rows: old);
      expect(req, contains('beginnt in Zelle A1'));
      expect(req, contains('=SUMME(B2:B3)'));
      final neu = AiRework.parseSheet(
        'Posten\tWert\tAnteil\nx\t3\t=B2/B4\ny\t4\t=B3/B4\nSumme\t=SUMME(B2:B3)\t=SUMMX(C2:C3)',
      )!;
      // Zeile 4 (Index 3) war vorher "", "=SUMME(B2:B3)" -> A4 wird "Summe"
      final copy = Workbook.fromJsonString(wb.toJsonString());
      final changes = AiRework.apply(copy, 0, 0, 0, 4, 2, neu);
      expect(changes.map((c) => c.name), containsAll(['C1', 'C2', 'C3', 'A4', 'C4']));
      expect(changes.any((c) => c.name == 'B4'), isFalse, reason: 'gleiche Zelle bleibt unberührt');
      expect(copy.displayAt(0, 2, 1), contains('0,4'));
      final errs = AiRework.newErrors(copy, 0, changes);
      expect(errs.single, startsWith('C4 (=SUMMX(C2:C3)): '));
    });

    test('Verkleinern leert den Rest des alten Bereichs', () {
      final wb = _book();
      final ch = AiRework.apply(wb, 0, 0, 0, 4, 2, [
        ['Posten', 'Wert'],
      ]);
      expect(wb.rawAt(0, 0, 1), '');
      expect(wb.rawAt(0, 1, 3), '');
      expect(ch.length, 5);
    });
  });

  Future<void> open(WidgetTester tester, Future<void> Function(BuildContext) go) async {
    tester.view.physicalSize = const Size(1000, 1400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    late BuildContext ctx;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (c) {
            ctx = c;
            return const Scaffold();
          },
        ),
      ),
    );
    unawaited(go(ctx));
    await tester.pumpAndSettle();
  }

  testWidgets('Dokument-Dialog: senden, Vorschau, übernehmen', (tester) async {
    String? sent;
    DocEdits? out;
    await open(tester, (c) async {
      out = await showAiReworkDocDialog(
        c,
        paragraphs: const ['Alt eins', 'Zwei'],
        complete: ({required String system, required String user}) async {
          sent = user;
          return '[1] Neu eins';
        },
      );
    });
    final send = find.byKey(const Key('ai-doc-send'));
    expect(tester.widget<FilledButton>(send).onPressed, isNull);
    await tester.enterText(find.byKey(const Key('ai-doc-wish')), 'Straffen');
    await tester.pump();
    await tester.tap(send);
    await tester.pumpAndSettle();
    expect(sent, contains('[2] Zwei'));
    expect(find.byKey(const Key('ai-doc-count')), findsOneWidget);
    expect(out, isNull, reason: 'erst nach Bestätigung');
    await tester.tap(find.byKey(const Key('ai-doc-apply')));
    await tester.pumpAndSettle();
    expect(out!.replace, {0: 'Neu eins'});
  });

  testWidgets('Tabellen-Dialog: Vorschau mit Fehlermeldung, neues Blatt', (tester) async {
    final wb = _book();
    AiReworkSheetChoice? out;
    await open(tester, (c) async {
      out = await showAiReworkSheetDialog(
        c,
        workbookJson: wb.toJsonString(),
        sheetIndex: 0,
        col: 0,
        row: 0,
        rows: [
          for (var r = 0; r < 4; r++) [for (var cc = 0; cc < 2; cc++) wb.rawAt(0, cc, r)],
        ],
        wholeSheet: true,
        complete: ({required String system, required String user}) async =>
            'Posten\tWert\tAnteil\nx\t3\t=B2/B4\ny\t4\t=B3/B4\n\t=SUMME(B2:B3)\t=SUMMX(C2:C3)',
      );
    });
    await tester.enterText(find.byKey(const Key('ai-sheet-wish')), 'Anteil');
    await tester.pump();
    await tester.tap(find.byKey(const Key('ai-sheet-send')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('ai-sheet-count')), findsOneWidget);
    expect(find.byKey(const Key('ai-sheet-errors')), findsOneWidget);
    expect(find.byKey(const Key('ai-sheet-repair')), findsOneWidget);
    await tester.tap(find.byKey(const Key('ai-sheet-new')));
    await tester.pumpAndSettle();
    expect(out!.replace, isFalse);
    expect(out!.rows.length, 4);
  });
}
