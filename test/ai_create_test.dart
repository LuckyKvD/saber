import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/data/ai/ai_create.dart';
import 'package:saber/data/sheet/sheet_model.dart';
import 'package:saber/pages/ai/ai_create_dialog.dart';

void main() {
  group('Tabelle lesen', () {
    test('Tabulator, Zäune und Leerzeilen', () {
      final rows = AiCreate.parseTable('```\n\nMonat\tEinnahmen\tAusgaben\nJan\t1000\t800\n```\n\n');
      expect(rows, [
        ['Monat', 'Einnahmen', 'Ausgaben'],
        ['Jan', '1000', '800'],
      ]);
    });

    test('Markdown-Tabelle wird erkannt, Trennzeile fällt weg', () {
      final rows = AiCreate.parseTable('| Name | Preis |\n|---|:--:|\n| Brot | 2,50 |');
      expect(rows, [
        ['Name', 'Preis'],
        ['Brot', '2,50'],
      ]);
    });

    test('kürzere Zeilen werden aufgefüllt, zu viele Spalten gekappt', () {
      final rows = AiCreate.parseTable('A\tB\tC\nx');
      expect(rows[1], ['x', '', '']);
      final wide = AiCreate.parseTable(List.generate(40, (i) => 'c$i').join('\t'));
      expect(wide.single.length, AiCreate.maxCols);
      expect(AiCreate.parseTable('   \n  '), isEmpty);
    });
  });

  group('Formeln prüfen', () {
    test('richtige Formeln rechnen, erfundene Funktion wird gemeldet', () {
      final rows = AiCreate.parseTable('Posten\tBetrag\nA\t10\nB\t5,5\nSumme\t=SUMME(B2:B3)\nFalsch\t=SUMMENPRODUKTX(B2:B3)');
      final wb = AiCreate.toWorkbook(rows);
      expect(wb.displayAt(0, 1, 3), '15,5');
      final errs = AiCreate.formulaErrors(wb, rows);
      expect(errs.length, 1);
      expect(errs.single, startsWith('B5 (=SUMMENPRODUKTX(B2:B3)): '));
    });

    test('englische Namen kennt Feder, kaputte Klammer ergibt Fehler', () {
      final ok = AiCreate.parseTable('x\t1\ny\t2\nsum\t=SUM(B1:B2)');
      expect(AiCreate.formulaErrors(AiCreate.toWorkbook(ok), ok), isEmpty);
      final bad = AiCreate.parseTable('x\t1\ny\t2\nsum\t=SUMME(B1:B2');
      expect(AiCreate.formulaErrors(AiCreate.toWorkbook(bad), bad), isNotEmpty);
    });

    test('Verschieben der Formeln beim Einfügen ab C5', () {
      expect(Workbook.shiftRaw('=SUMME(B2:B3)', 2, 4), '=SUMME(D6:D7)');
    });
  });

  Future<void> open(WidgetTester tester, Future<void> Function(BuildContext) go) async {
    tester.view.physicalSize = const Size(1000, 1400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    late BuildContext ctx;
    await tester.pumpWidget(MaterialApp(home: Builder(builder: (c) {
      ctx = c;
      return const Scaffold();
    })));
    unawaited(go(ctx));
    await tester.pumpAndSettle();
  }

  testWidgets('Brief: Auftrag eingeben, Senden, Einfügen', (tester) async {
    String? sentSystem;
    String? sentUser;
    String? out;
    var closed = false;
    await open(tester, (c) async {
      out = await showAiWriteDialog(
        c,
        complete: ({required String system, required String user}) async {
          sentSystem = system;
          sentUser = user;
          return 'Betreff: Kündigung\n\nSehr geehrte Damen und Herren,\n\n[Name]';
        },
      );
      closed = true;
    });
    final send = find.byKey(const Key('ai-write-send'));
    expect(tester.widget<FilledButton>(send).onPressed, isNull, reason: 'ohne Auftrag nicht senden');
    await tester.enterText(find.byKey(const Key('ai-write-wish')), 'Kündige meinen Stromvertrag');
    await tester.pump();
    await tester.tap(send);
    await tester.pumpAndSettle();
    expect(sentSystem, AiCreate.letterSystem);
    expect(sentUser, 'Auftrag: Kündige meinen Stromvertrag');
    expect(find.byKey(const Key('ai-write-result')), findsOneWidget);
    expect(closed, isFalse, reason: 'erst nach Bestätigung einfügen');
    await tester.tap(find.byKey(const Key('ai-write-apply')));
    await tester.pumpAndSettle();
    expect(out, startsWith('Betreff: Kündigung'));
  });

  testWidgets('Text statt Brief: andere Anweisung', (tester) async {
    String? sentSystem;
    await open(tester, (c) async {
      await showAiWriteDialog(
        c,
        complete: ({required String system, required String user}) async {
          sentSystem = system;
          return 'Hallo';
        },
      );
    });
    await tester.tap(find.byKey(const Key('ai-kind-text')));
    await tester.pump();
    await tester.enterText(find.byKey(const Key('ai-write-wish')), 'Einladung');
    await tester.pump();
    await tester.tap(find.byKey(const Key('ai-write-send')));
    await tester.pumpAndSettle();
    expect(sentSystem, AiCreate.textSystem);
  });

  testWidgets('Tabelle: Vorschau zeigt Fehler, Korrektur, neues Blatt', (tester) async {
    final calls = <String>[];
    AiTableChoice? choice;
    await open(tester, (c) async {
      choice = await showAiTableDialog(
        c,
        insertLabel: 'Ab C5 einfügen',
        complete: ({required String system, required String user}) async {
          calls.add(system);
          if (system == AiCreate.sheetSystem) {
            return 'Posten\tBetrag\nA\t10\nB\t5\nSumme\t=SUMM(B2:B3)';
          }
          expect(user, contains('B4 (=SUMM(B2:B3))'));
          return 'Posten\tBetrag\nA\t10\nB\t5\nSumme\t=SUMME(B2:B3)';
        },
      );
    });
    await tester.enterText(find.byKey(const Key('ai-table-wish')), 'Kleine Liste mit Summe');
    await tester.pump();
    await tester.tap(find.byKey(const Key('ai-table-send')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('ai-table-preview')), findsOneWidget);
    expect(find.byKey(const Key('ai-table-errors')), findsOneWidget);
    expect(find.byKey(const Key('ai-table-ok')), findsNothing);

    await tester.tap(find.byKey(const Key('ai-table-repair')));
    await tester.pumpAndSettle();
    expect(calls, [AiCreate.sheetSystem, AiCreate.sheetRepairSystem]);
    expect(find.byKey(const Key('ai-table-ok')), findsOneWidget);
    expect(find.text('15'), findsOneWidget);
    expect(find.byKey(const Key('ai-table-repair')), findsNothing);

    await tester.tap(find.byKey(const Key('ai-table-new')));
    await tester.pumpAndSettle();
    expect(choice, isNotNull);
    expect(choice!.newSheet, isTrue);
    expect(choice!.rows.length, 4);
    expect(choice!.rows.last, ['Summe', '=SUMME(B2:B3)']);
  });

  testWidgets('Tabelle: ab Auswahl einfügen und Abbrechen', (tester) async {
    AiTableChoice? choice;
    var done = false;
    await open(tester, (c) async {
      choice = await showAiTableDialog(
        c,
        insertLabel: 'Ab C5 einfügen',
        complete: ({required String system, required String user}) async => 'a\tb\n1\t2',
      );
      done = true;
    });
    await tester.enterText(find.byKey(const Key('ai-table-wish')), 'x');
    await tester.pump();
    await tester.tap(find.byKey(const Key('ai-table-send')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('ai-table-here')));
    await tester.pumpAndSettle();
    expect(done, isTrue);
    expect(choice!.newSheet, isFalse);

    // Antwort ohne Tabelle: Fehlermeldung, nichts wird übernommen.
    await open(tester, (c) async {
      choice = await showAiTableDialog(
        c,
        complete: ({required String system, required String user}) async => '```\n```',
      );
    });
    await tester.enterText(find.byKey(const Key('ai-table-wish')), 'x');
    await tester.pump();
    await tester.tap(find.byKey(const Key('ai-table-send')));
    await tester.pumpAndSettle();
    expect(find.textContaining('keine Tabelle geliefert'), findsOneWidget);
  });

  testWidgets('Tabelle: markierte Zellen nur nach Ankreuzen mitgeschickt', (tester) async {
    String? sentUser;
    await open(tester, (c) async {
      await showAiTableDialog(
        c,
        selection: 'a\tb\n1\t2',
        complete: ({required String system, required String user}) async {
          sentUser = user;
          return 'a\tb';
        },
      );
    });
    await tester.enterText(find.byKey(const Key('ai-table-wish')), 'Summe');
    await tester.pump();
    await tester.tap(find.byKey(const Key('ai-table-send')));
    await tester.pumpAndSettle();
    expect(sentUser, 'Auftrag: Summe');
  });
}
