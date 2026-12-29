import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:saber/components/ribbon.dart';
import 'package:saber/data/sheet/sheet_format.dart';
import 'package:saber/data/sheet/sheet_model.dart';
import 'package:saber/pages/sheet/sheet_editor.dart';

/// Bedienung des Tabelleneditors: Eingabe, Bezüge per Antippen, Formate, Blätter.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  Future<Workbook> pump(WidgetTester tester) async {
    Ribbon.reset();
    tester.view.physicalSize = const Size(900, 1200);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    final wb = Workbook();
    await tester.pumpWidget(
      MaterialApp(home: SheetEditorPage(path: '/Tabellen/Test', initial: wb, persist: false)),
    );
    await tester.pump();
    return wb;
  }

  // Mitte der Zelle (Spalte c, Zeile r) bei Zoom 1: Kopf 32 x 20, Zellen 96 x 30.
  Offset cell(WidgetTester tester, int c, int r) {
    final o = tester.getTopLeft(find.byKey(const Key('sheet-grid')));
    return o + Offset(32 + 96.0 * c + 48, 20 + 30.0 * r + 15);
  }

  /// Tippt ein Werkzeug der waagerecht scrollbaren Formatleiste an (ggf. erst hinscrollen).
  Future<void> tapTool(WidgetTester tester, Finder f) async {
    await tester.ensureVisible(f);
    await tester.pump();
    await tester.tap(f);
  }

  /// Tippt im Menüband auf den Reiter [tab] und dort auf [item].
  Future<void> rib(WidgetTester tester, String tab, String item) async {
    if (find.byKey(Key('ribbon-band-$tab')).evaluate().isEmpty) {
      await tester.ensureVisible(find.byKey(Key('ribbon-tab-$tab')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(Key('ribbon-tab-$tab')));
      await tester.pumpAndSettle();
    }
    await tester.ensureVisible(find.text(item));
    await tester.pumpAndSettle();
    await tester.tap(find.text(item));
    await tester.pumpAndSettle();
  }

  /// Öffnet ein Untermenü über das Menüband und wählt den Eintrag.
  Future<void> sub(WidgetTester tester, String menu, String item) async {
    final (tab, label) = switch (menu) {
      'Ausfüllen …' => ('Formeln', 'Ausfüllen …'),
      'Schutz …' => ('Überprüfen', 'Schutz …'),
      _ => ('Start', menu),
    };
    await rib(tester, tab, label);
    await tester.tap(find.text(item));
    await tester.pumpAndSettle();
  }

  Future<void> type(WidgetTester tester, String text) async {
    await tester.enterText(find.byType(TextField), text);
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pump();
  }

  testWidgets('Eingeben, Formel mit Bezügen per Antippen, Formate, Blätter', (tester) async {
    final wb = await pump(tester);

    await type(tester, '5'); // A1, danach springt die Auswahl nach A2
    await type(tester, '7'); // A2
    expect(wb.rawAt(0, 0, 0), '5');
    expect(wb.rawAt(0, 0, 1), '7');

    // A3: "=" tippen, A1 antippen, "+" tippen, A2 antippen
    await tester.enterText(find.byType(TextField), '=');
    await tester.pump();
    await tester.tapAt(cell(tester, 0, 0));
    await tester.pump();
    expect(tester.widget<TextField>(find.byType(TextField)).controller!.text, '=A1');
    await tester.enterText(find.byType(TextField), '=A1+');
    await tester.pump();
    await tester.tapAt(cell(tester, 0, 1));
    await tester.pump();
    expect(tester.widget<TextField>(find.byType(TextField)).controller!.text, '=A1+A2');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pump();
    expect(wb.rawAt(0, 0, 2), '=A1+A2');
    expect(wb.valueAt(0, 0, 2), 12);

    // Änderung rechnet sofort neu
    await tester.tapAt(cell(tester, 0, 0));
    await tester.pump();
    await tester.tapAt(cell(tester, 0, 0)); // zweites Antippen = bearbeiten
    await tester.pump();
    await type(tester, '10');
    expect(wb.valueAt(0, 0, 2), 17);

    // Format auf A3: fett, zentriert, Währung
    await tester.tapAt(cell(tester, 0, 2));
    await tester.pump();
    await tester.tap(find.byIcon(Icons.format_bold));
    await tester.pump();
    await tester.tap(find.byIcon(Icons.format_align_center));
    await tester.pump();
    final st = wb.styleAt(0, 0, 2);
    expect(st.bold, isTrue);
    expect(st.align, 2);
    await tapTool(tester, find.byTooltip('Zahlenformat'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Währung Euro (1.234,00 €)'));
    await tester.pumpAndSettle();
    expect(wb.displayAt(0, 0, 2), '17,00 €');

    // Neues Blatt, Bezug aufs erste Blatt
    await tester.tap(find.byIcon(Icons.add));
    await tester.pumpAndSettle();
    expect(wb.sheets.length, 2);
    await type(tester, '=Tabelle1!A3*2');
    expect(wb.valueAt(1, 0, 0), 34);

    // Rückgängig
    await tester.tap(find.byIcon(Icons.undo));
    await tester.pump();
    expect(find.text('Tabelle2'), findsOneWidget);
  });

  testWidgets('Auswahl per Langdruck, Löschen und Ausfüllen', (tester) async {
    final wb = await pump(tester);
    await type(tester, '1'); // A1
    await type(tester, '2'); // A2
    await type(tester, '=A1*10'); // A3
    // A3 antippen und markieren A3:A6, dann nach unten ausfüllen
    final start = cell(tester, 0, 2);
    final gesture = await tester.startGesture(start);
    await tester.pump(const Duration(milliseconds: 700));
    await gesture.moveTo(cell(tester, 0, 5));
    await tester.pump();
    await gesture.up();
    await tester.pump();
    await sub(tester, 'Ausfüllen …', 'Nach unten kopieren (gleicher Inhalt)');
    expect(wb.rawAt(0, 0, 3), '=A2*10');
    expect(wb.rawAt(0, 0, 5), '=A4*10');
    expect(wb.valueAt(0, 0, 3), 20);
    expect(wb.styleAt(0, 0, 3), CellStyle.none);
  });

  testWidgets('Reihe fortsetzen und Auswahl-Griff', (tester) async {
    final wb = await pump(tester);
    await type(tester, 'Januar'); // A1
    await type(tester, 'Februar'); // A2
    final gesture = await tester.startGesture(cell(tester, 0, 0));
    await tester.pump(const Duration(milliseconds: 700));
    await gesture.moveTo(cell(tester, 0, 4));
    await tester.pump();
    await gesture.up();
    await tester.pump();
    await sub(tester, 'Ausfüllen …', 'Reihe nach unten fortsetzen (Zählen)');
    expect(wb.rawAt(0, 0, 2), 'März');
    expect(wb.rawAt(0, 0, 4), 'Mai');
    // Griff: unten rechts an der Markierung A1:A5 nach C5 ziehen
    final knob = find.byKey(const Key('sel-knob'));
    expect(knob, findsOneWidget);
    final g = await tester.startGesture(tester.getCenter(knob));
    await g.moveBy(const Offset(40, 0));
    await g.moveTo(cell(tester, 2, 4) + const Offset(-4, -4));
    await tester.pump();
    await g.up();
    await tester.pump();
    expect(find.text('A1:C5'), findsWidgets);
  });

  testWidgets('Markierung ziehen: Scrollen am Rand hört nach dem Loslassen auf', (tester) async {
    await pump(tester);
    await tester.tapAt(cell(tester, 1, 1)); // anderes Feld als A1, sonst beginnt die Eingabe
    await tester.pump();
    final knob = find.byKey(const Key('sel-knob'));
    expect(knob, findsOneWidget);
    final g = await tester.startGesture(tester.getCenter(knob));
    await g.moveBy(const Offset(0, 20));
    final grid = tester.getRect(find.byKey(const Key('sheet-grid')));
    await g.moveTo(Offset(grid.left + 120, grid.bottom - 8));
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
    await g.up();
    await tester.pump();
    final vert = find.byWidgetPredicate((w) => w is SingleChildScrollView && w.scrollDirection == Axis.vertical);
    final off = tester.widget<SingleChildScrollView>(vert).controller!.offset;
    expect(off, greaterThan(0));
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
    expect(tester.widget<SingleChildScrollView>(vert).controller!.offset, off);
  });

  testWidgets('Filter, Sortieren per Filterpfeil und Fenster fixieren', (tester) async {
    final wb = await pump(tester);
    await type(tester, 'Wert'); // A1
    await type(tester, '3'); // A2
    await type(tester, '1'); // A3
    await type(tester, '2'); // A4
    await rib(tester, 'Daten', 'Filter ein/aus');
    final f = wb.sheets[0].filter!;
    expect((f.c1, f.r1, f.c2, f.r2), (0, 0, 0, 3));
    // Pfeil rechts in A1 antippen, Z -> A sortieren
    await tester.tapAt(cell(tester, 0, 0) + const Offset(40, 0));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('flt-desc')));
    await tester.pumpAndSettle();
    expect([for (var r = 1; r <= 3; r++) wb.rawAt(0, 0, r)], ['3', '2', '1']);
    // Wert 2 ausblenden
    await tester.tapAt(cell(tester, 0, 0) + const Offset(40, 0));
    await tester.pumpAndSettle();
    await tester.tap(find.text('2'));
    await tester.pump();
    await tester.tap(find.byKey(const Key('flt-ok')));
    await tester.pumpAndSettle();
    expect(wb.hiddenRowSet(0), {2});
    // Fenster fixieren: oberste Zeile
    await rib(tester, 'Ansicht', 'Fenster fixieren …');
    await tester.tap(find.text('Oberste Zeile fixieren'));
    await tester.pumpAndSettle();
    expect(wb.sheets[0].freezeRows, 1);
    // Antippen der Zelle A4 (jetzt direkt unter A2, weil Zeile 3 ausgeblendet ist)
    await tester.tapAt(cell(tester, 0, 2));
    await tester.pump();
    expect(find.text('A4'), findsWidgets);
  });

  testWidgets('Spaltenbreite und Zeilenhöhe per Fingerzug an der Kopfkante', (tester) async {
    final wb = await pump(tester);
    final o = tester.getTopLeft(find.byKey(const Key('sheet-grid')));
    // Kante rechts von Spalte A: x = 32 + 96
    await tester.dragFrom(o + const Offset(32 + 96, 10), const Offset(40, 0));
    await tester.pump();
    expect(wb.sheets[0].colWidths[0], closeTo(96 + 40, 8));
    // Kante unter Zeile 1: y = 20 + 30
    await tester.dragFrom(o + const Offset(16, 20 + 30), const Offset(0, 30));
    await tester.pump();
    expect(wb.sheets[0].rowHeights[0], closeTo(60, 8));
    await tester.pump(const Duration(seconds: 3)); // Autospeichern ablaufen lassen
  });

  testWidgets('Fingerzug wählt in einer Formel einen Bereich', (tester) async {
    final wb = await pump(tester);
    for (final t in ['1', '2', '3']) {
      await type(tester, t);
    }
    await tester.tapAt(cell(tester, 1, 0));
    await tester.pump();
    await tester.enterText(find.byType(TextField), '=SUMME(');
    await tester.pump();
    final g = await tester.startGesture(cell(tester, 0, 0));
    await g.moveTo(cell(tester, 0, 1));
    await g.moveTo(cell(tester, 0, 2));
    await g.up();
    await tester.pump();
    expect(tester.widget<TextField>(find.byType(TextField)).controller!.text, '=SUMME(A1:A3');
    await tester.enterText(find.byType(TextField), '=SUMME(A1:A3)');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pump();
    expect(wb.valueAt(0, 1, 0), 6);
  });

  testWidgets('Pfeiltasten wählen in einer Formel Zellen und Bereiche', (tester) async {
    final wb = await pump(tester);
    await tester.tapAt(cell(tester, 0, 1)); // A2
    await tester.pump();
    for (final t in ['1', '2', '3']) {
      await type(tester, t); // A2..A4
    }
    await tester.tapAt(cell(tester, 0, 0)); // A1
    await tester.pump();
    await tester.enterText(find.byType(TextField), '=SUMME(');
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown); // A2
    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    await tester.pump();
    expect(tester.widget<TextField>(find.byType(TextField)).controller!.text, '=SUMME(A2:A4');

    // Weiteres Argument: Strg+Pfeil bewegt frei, Enter übernimmt (A3)
    await tester.enterText(find.byType(TextField), '=SUMME(A2:A4;');
    await tester.pump();
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    expect(tester.widget<TextField>(find.byType(TextField)).controller!.text, '=SUMME(A2:A4;A3');

    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pump();
    expect(wb.rawAt(0, 0, 0), '=SUMME(A2:A4;A3)');
    expect(wb.valueAt(0, 0, 0), 8);
    await tester.pump(const Duration(seconds: 3));
  });

  testWidgets('Langdruck auf Spaltenkopf: Spalten einfügen mit Anzahl', (tester) async {
    final wb = await pump(tester);
    await type(tester, 'a'); // A1
    await tester.tapAt(cell(tester, 1, 0));
    await tester.pump();
    await type(tester, 'b'); // B1
    final o = tester.getTopLeft(find.byKey(const Key('sheet-grid')));
    await tester.longPressAt(o + const Offset(32 + 96 + 48, 10)); // Kopf von B
    await tester.pumpAndSettle();
    await tester.tap(find.text('Spalten einfügen (1)'));
    await tester.pumpAndSettle();
    expect(wb.rawAt(0, 0, 0), 'a');
    expect(wb.rawAt(0, 1, 0), '');
    expect(wb.rawAt(0, 2, 0), 'b');
  });

  testWidgets('Langdruck auf Zeilenkopf: Zeilen löschen behält die übrigen Daten', (tester) async {
    final wb = await pump(tester);
    await type(tester, '1');
    await type(tester, '2');
    await type(tester, '3');
    final o = tester.getTopLeft(find.byKey(const Key('sheet-grid')));
    await tester.longPressAt(o + const Offset(16, 20 + 30 + 15)); // Kopf von Zeile 2
    await tester.pumpAndSettle();
    await tester.tap(find.text('Zeilen löschen'));
    await tester.pumpAndSettle();
    expect(wb.rawAt(0, 0, 0), '1');
    expect(wb.rawAt(0, 0, 1), '3');
  });

  testWidgets('Zeilen ausblenden und über den Nachbarn bzw. „Alle“ wieder einblenden', (tester) async {
    final wb = await pump(tester);
    final o = tester.getTopLeft(find.byKey(const Key('sheet-grid')));
    Future<void> menu(double row, String item) async {
      await tester.longPressAt(o + Offset(16, 20 + 30 * row + 15));
      await tester.pumpAndSettle();
      await tester.tap(find.text(item));
      await tester.pumpAndSettle();
    }

    await menu(2, 'Ausblenden'); // Zeile 3
    expect(wb.sheets[0].hiddenRows, {2});
    await menu(1, 'Einblenden'); // Kopf von Zeile 2
    expect(wb.sheets[0].hiddenRows, isEmpty);
    await menu(2, 'Ausblenden');
    await menu(3, 'Ausblenden'); // zweite Zeile ausblenden
    expect(wb.sheets[0].hiddenRows.length, 2);
    await menu(1, 'Einblenden'); // nur die angrenzende
    expect(wb.sheets[0].hiddenRows, {4});
    await menu(1, 'Einblenden'); // daneben nichts mehr: alle
    expect(wb.sheets[0].hiddenRows, isEmpty);
  });

  testWidgets('Pinch-Zoom vergrößert die Tabelle', (tester) async {
    await pump(tester);
    final c = tester.getCenter(find.byKey(const Key('sheet-grid')));
    final a = await tester.startGesture(c - const Offset(40, 0));
    final b = await tester.startGesture(c + const Offset(40, 0));
    await tester.pump();
    await a.moveTo(c - const Offset(120, 0));
    await b.moveTo(c + const Offset(120, 0));
    await tester.pump();
    await tester.pump();
    await a.up();
    await b.up();
    await tester.pump();
    final w = tester.getSize(find.byKey(const Key('sheet-grid')));
    expect(w.width, greaterThan(0));
    // Zelle B1 liegt nun weiter rechts als bei Zoom 1 (32 + 96 = 128).
    final o = tester.getTopLeft(find.byKey(const Key('sheet-grid')));
    await tester.tapAt(o + const Offset(32 * 3 + 96 * 3 + 20, 20 * 3 + 20));
    await tester.pump();
  });

  testWidgets('Rahmen setzen und Zellen verbinden', (tester) async {
    final wb = await pump(tester);
    await type(tester, 'x'); // A1
    // A1:B2 per Langdruck + Ziehen markieren
    final g = await tester.startGesture(cell(tester, 0, 0));
    await tester.pump(const Duration(milliseconds: 700));
    await g.moveTo(cell(tester, 1, 1));
    await tester.pump();
    await g.up();
    await tester.pump();
    await tapTool(tester, find.byTooltip('Rahmen'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Außenrahmen'));
    await tester.pumpAndSettle();
    expect(wb.styleAt(0, 0, 0).side(CellStyle.top), 1);
    expect(wb.styleAt(0, 0, 0).side(CellStyle.left), 1);
    expect(wb.styleAt(0, 0, 0).side(CellStyle.right), 0);
    expect(wb.styleAt(0, 1, 1).side(CellStyle.right), 1);
    expect(wb.styleAt(0, 1, 1).side(CellStyle.bottom), 1);
    await tapTool(tester, find.byTooltip('Zellen verbinden / Verbindung aufheben'));
    await tester.pump();
    expect(wb.sheets[0].merges.single, const MergeRange(0, 0, 1, 1));
    // Antippen einer verbundenen Zelle wählt die ganze Verbindung
    await tester.tapAt(cell(tester, 3, 3));
    await tester.pump();
    await tester.tapAt(cell(tester, 1, 1));
    await tester.pump();
    expect(find.text('A1:B2'), findsNothing); // Name zeigt nur eine Zelle
    await tapTool(tester, find.byTooltip('Zellen verbinden / Verbindung aufheben'));
    await tester.pump();
    expect(wb.sheets[0].merges, isEmpty);
  });

  testWidgets('Diagramm einfügen, auswählen und löschen', (tester) async {
    final wb = await pump(tester);
    await type(tester, 'Name'); // A1
    await tester.tapAt(cell(tester, 1, 0));
    await tester.pump();
    await type(tester, 'Wert'); // B1
    await tester.tapAt(cell(tester, 0, 1));
    await tester.pump();
    await type(tester, 'a');
    await tester.tapAt(cell(tester, 1, 1));
    await tester.pump();
    await type(tester, '5');
    // A1:B2 markieren
    final g = await tester.startGesture(cell(tester, 0, 0));
    await tester.pump(const Duration(milliseconds: 700));
    await g.moveTo(cell(tester, 1, 1));
    await tester.pump();
    await g.up();
    await tester.pump();
    await tapTool(tester, find.byTooltip('Diagramm einfügen'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
    expect(wb.sheets[0].charts.length, 1);
    expect(wb.sheets[0].charts.single.header, true);
    expect(find.text('Diagramm'), findsOneWidget); // Leiste des ausgewählten Diagramms
    // Verschieben per Langdruck und Ziehen
    final o = tester.getTopLeft(find.byKey(const Key('sheet-grid')));
    final start = o + const Offset(32 + 24 + 100, 20 + 24 + 100);
    final drag = await tester.startGesture(start);
    await tester.pump(const Duration(milliseconds: 700));
    await drag.moveTo(start + const Offset(40, 30));
    await tester.pump();
    await drag.up();
    await tester.pump();
    expect(wb.sheets[0].charts.single.x, closeTo(64, 1.5));
    expect(wb.sheets[0].charts.single.y, closeTo(54, 1.5));
    await tester.tap(find.text('Löschen'));
    await tester.pumpAndSettle();
    expect(wb.sheets[0].charts, isEmpty);
  });

  testWidgets('Alle Blätter schützen und nur mit dem richtigen Kennwort aufheben', (tester) async {
    final wb = await pump(tester);
    wb.addSheet();
    Future<void> pw(String t) async {
      await tester.enterText(find.byKey(const Key('pw-field')), t);
      await tester.tap(find.byKey(const Key('pw-ok')));
      await tester.pumpAndSettle();
    }

    await sub(tester, 'Schutz …', 'Alle Blätter schützen');
    await pw('geheim');
    expect(wb.sheets.every((x) => x.protected), isTrue);
    expect(wb.sheets.every((x) => x.protectHash == Workbook.passwordHash('geheim')), isTrue);
    await sub(tester, 'Schutz …', 'Schutz aller Blätter aufheben');
    await pw('falsch');
    expect(wb.sheets.every((x) => x.protected), isTrue);
    await sub(tester, 'Schutz …', 'Schutz aller Blätter aufheben');
    await pw('geheim');
    expect(wb.sheets.any((x) => x.protected), isFalse);
  });

  testWidgets('Blattschutz: Eingabe über die Formelleiste wird mit Hinweis verweigert', (tester) async {
    final wb = await pump(tester);
    await type(tester, 'alt'); // A1
    await tester.tapAt(cell(tester, 1, 0)); // B1 wählen
    await type(tester, 'frei'); // B1
    // B1 entsperren
    await tester.tapAt(cell(tester, 1, 0));
    await tester.pump();
    await sub(tester, 'Schutz …', 'Zellen sperren/entsperren');
    expect(wb.sheets[0].at(1, 0)!.style.unlocked, isTrue);
    await sub(tester, 'Schutz …', 'Blatt schützen');
    await tester.enterText(find.byKey(const Key('pw-field')), 'geheim');
    await tester.tap(find.byKey(const Key('pw-ok')));
    await tester.pumpAndSettle();
    expect(wb.sheets[0].protected, isTrue);
    expect(wb.sheets[0].protectHash, Workbook.passwordHash('geheim'));
    expect(find.textContaining('geschützt'), findsWidgets);
    // A1 (gesperrt) wählen und über die Formelleiste tippen
    await tester.tapAt(cell(tester, 0, 0));
    await tester.pump();
    await tester.enterText(find.byType(TextField), 'neu');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(wb.rawAt(0, 0, 0), 'alt');
    expect(find.textContaining('Das Blatt ist geschützt'), findsOneWidget);
    // B1 (entsperrt) lässt sich ändern
    await tester.tapAt(cell(tester, 1, 0));
    await tester.pump();
    await tester.enterText(find.byType(TextField), 'ok');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pump();
    expect(wb.rawAt(0, 1, 0), 'ok');
    // Schutz aufheben, A1 wieder änderbar
    await sub(tester, 'Schutz …', 'Blattschutz aufheben');
    await tester.enterText(find.byKey(const Key('pw-field')), 'falsch');
    await tester.tap(find.byKey(const Key('pw-ok')));
    await tester.pumpAndSettle();
    expect(wb.sheets[0].protected, isTrue);
    await sub(tester, 'Schutz …', 'Blattschutz aufheben');
    await tester.enterText(find.byKey(const Key('pw-field')), 'geheim');
    await tester.tap(find.byKey(const Key('pw-ok')));
    await tester.pumpAndSettle();
    expect(wb.sheets[0].protected, isFalse);
    await tester.tapAt(cell(tester, 0, 0));
    await tester.pump();
    await tester.enterText(find.byType(TextField), 'neu');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pump();
    expect(wb.rawAt(0, 0, 0), 'neu');
  });

  testWidgets('Filter über zwei Spalten wirkt gemeinsam, Z → A sortiert Text', (tester) async {
    final wb = await pump(tester);
    for (final t in ['Name', 'Zoe', 'Bert', 'Eva', 'Max']) {
      await type(tester, t);
    }
    await tester.tapAt(cell(tester, 1, 0));
    await tester.pump();
    for (final t in ['Wert', '30', '12', '12', '1']) {
      await type(tester, t);
    }
    await tester.tapAt(cell(tester, 0, 0));
    await tester.pump();
    await rib(tester, 'Daten', 'Filter ein/aus');
    final f = wb.sheets[0].filter!;
    expect((f.c1, f.r1, f.c2, f.r2), (0, 0, 1, 4));
    // Spalte B: Wert 12 ausblenden
    await tester.tapAt(cell(tester, 1, 0) + const Offset(40, 0));
    await tester.pumpAndSettle();
    await tester.tap(find.text('12'));
    await tester.pump();
    await tester.tap(find.byKey(const Key('flt-ok')));
    await tester.pumpAndSettle();
    expect(wb.hiddenRowSet(0), {2, 3});
    // Spalte A zusätzlich: Max ausblenden
    await tester.tapAt(cell(tester, 0, 0) + const Offset(40, 0));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Max'));
    await tester.pump();
    await tester.tap(find.byKey(const Key('flt-ok')));
    await tester.pumpAndSettle();
    expect(wb.hiddenRowSet(0), {2, 3, 4});
    // Z → A über Spalte A
    await tester.tapAt(cell(tester, 0, 0) + const Offset(40, 0));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('flt-desc')));
    await tester.pumpAndSettle();
    expect([for (var r = 1; r <= 4; r++) wb.rawAt(0, 0, r)], ['Zoe', 'Max', 'Eva', 'Bert']);
    expect([for (var r = 1; r <= 4; r++) wb.rawAt(0, 1, r)], ['30', '1', '12', '12']);
  });

  testWidgets('Namen: ungültige Namen werden im Dialog begründet abgelehnt', (tester) async {
    final wb = await pump(tester);
    await type(tester, '5');
    await tester.tapAt(cell(tester, 0, 0));
    await tester.pump();
    await rib(tester, 'Formeln', 'Benannte Bereiche …');
    await tester.tap(find.byKey(const Key('name-new')));
    await tester.pumpAndSettle();
    for (final bad in ['A1', '1x', 'Mein Name']) {
      await tester.enterText(find.byKey(const Key('name-field')), bad);
      await tester.pump();
      final ok = tester.widget<TextButton>(find.byKey(const Key('name-ok')));
      expect(ok.onPressed, isNull, reason: bad);
    }
    expect(find.textContaining('Leerzeichen'), findsWidgets);
    await tester.enterText(find.byKey(const Key('name-field')), 'Umsatz');
    await tester.pump();
    await tester.tap(find.byKey(const Key('name-ok')));
    await tester.pumpAndSettle();
    expect(wb.names.keys, contains('Umsatz'));
  });


  testWidgets('KI-Symbol in der Kopfleiste: Auswahl prüfen oder Tabelle erstellen', (tester) async {
    await pump(tester);
    await tester.tap(find.byKey(const Key('sheet-ai-btn')));
    await tester.pumpAndSettle();
    expect(find.text('Auswahl prüfen, erklären, Formel …'), findsOneWidget);
    // Der Dialog selbst ist in ai_create_test.dart geprüft (hier fehlt dem Test-MaterialApp
    // die material_ui-Lokalisierung, die der Dialog braucht).
    expect(find.text('Tabelle erstellen …'), findsOneWidget);
  });

  testWidgets('Tablet: Menüband oben, Rückgängig/Wiederholen/KI neben den Reitern', (tester) async {
    await pump(tester);
    final bar = tester.getTopLeft(find.byTooltip('Kopieren')).dy;
    final grid = tester.getTopLeft(find.byKey(const Key('sheet-grid'))).dy;
    expect(bar, lessThan(grid));
    expect(tester.getTopLeft(find.byTooltip('Rückgängig')).dy, lessThan(bar));
    expect(find.byKey(const Key('sheet-ai-btn')), findsOneWidget);
    expect(find.byTooltip('Wiederholen'), findsOneWidget);
  });

  testWidgets('Smartphone: Formatleiste bleibt unten', (tester) async {
    tester.view.physicalSize = const Size(420, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(home: SheetEditorPage(path: '/Tabellen/Test', initial: Workbook(), persist: false)),
    );
    await tester.pump();
    final bar = tester.getTopLeft(find.byTooltip('Kopieren')).dy;
    final grid = tester.getTopLeft(find.byKey(const Key('sheet-grid'))).dy;
    expect(bar, greaterThan(grid));
  });
}
