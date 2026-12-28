import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_quill/flutter_quill.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:saber/data/doc_layout.dart';
import 'package:saber/data/documents.dart';
import 'package:saber/pages/document/paged_editor.dart';

import 'doc_model_test.dart' show wrapTestDoc;

/// Bedienung des Seiteneditors mit Bildern (Auswahl, Platzierung, Verschieben).
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  Future<(QuillController, FederDoc, DocLayout Function())> pump(WidgetTester tester, String mode) async {
    tester.view.physicalSize = const Size(800, 1100);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    final doc = wrapTestDoc(mode);
    final controller = QuillController(
      document: Document.fromJson(doc.delta),
      selection: const TextSelection.collapsed(offset: 5),
    );
    DocLayout? layout;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Align(
            alignment: Alignment.topLeft,
            child: SizedBox(
              width: 800,
              height: 1100,
              child: PagedEditor(controller: controller, doc: doc, onLayout: (l) => layout = l),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    return (controller, doc, () => layout!);
  }

  // Seitenpunkt -> Bildschirmpunkt (800 px breit, Blatt 784 px, oben 8 px Rand)
  Offset view(Offset pt) {
    final k = 784 / FederDoc.a4W;
    return Offset(8 + pt.dx * k, 8 + pt.dy * k);
  }

  testWidgets('freies Bild: antippen, ziehen, Text antippen hebt die Auswahl auf', (tester) async {
    final (controller, doc, layout) = await pump(tester, 'free');
    final img = layout().pages[0].free.first.rect;
    await tester.tapAt(view(img.center));
    await tester.pump(const Duration(milliseconds: 500));
    expect(controller.selection.start, 0);
    expect(controller.selection.end, 1);
    expect(find.byIcon(Icons.rotate_right), findsOneWidget, reason: 'Griffe sichtbar');

    final x0 = doc.images['a']!.x;
    final y0 = doc.images['a']!.y;
    await tester.dragFrom(view(img.center), const Offset(-60, 40));
    await tester.pump(const Duration(milliseconds: 500));
    expect(doc.images['a']!.x, lessThan(x0), reason: 'x verschoben');
    expect(doc.images['a']!.y, greaterThan(y0), reason: 'y verschoben');

    await tester.tapAt(view(const Offset(120, 90)));
    await tester.pump(const Duration(milliseconds: 500));
    expect(controller.selection.isCollapsed, isTrue);
    expect(find.byIcon(Icons.rotate_right), findsNothing);
  });

  testWidgets('Umfluss: Platzierung über das Menü, ziehen, abwählen', (tester) async {
    final (controller, doc, layout) = await pump(tester, 'inline');
    // Bild liegt inline am Absatzanfang
    final at = layout().imageAtOffset(0)!;
    await tester.tapAt(view(at.image.rect.center));
    await tester.pump(const Duration(milliseconds: 500));
    expect(controller.selection.end - controller.selection.start, 1);
    expect(find.byIcon(Icons.wrap_text), findsOneWidget);

    await tester.tap(find.byIcon(Icons.wrap_text));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Text läuft herum'));
    await tester.pumpAndSettle();
    expect(doc.images['a']!.mode, 'wrap');
    expect(controller.selection.end - controller.selection.start, 1, reason: 'Bild bleibt gewählt');
    expect(find.byIcon(Icons.rotate_right), findsOneWidget, reason: 'Griffe nach Moduswechsel sichtbar');

    final img = layout().pages[0].free.first.rect;
    final x0 = doc.images['a']!.x;
    await tester.dragFrom(view(img.center), const Offset(-80, 30));
    await tester.pump(const Duration(milliseconds: 500));
    expect(doc.images['a']!.x, lessThan(x0), reason: 'Bild mit Umfluss verschoben');

    await tester.tapAt(view(const Offset(100, 700)));
    await tester.pump(const Duration(milliseconds: 500));
    expect(controller.selection.isCollapsed, isTrue);
    expect(find.byIcon(Icons.rotate_right), findsNothing);
  });

  testWidgets('Kontrolle: Text antippen ohne Bildauswahl', (tester) async {
    final (controller, _, _) = await pump(tester, 'free');
    await tester.tapAt(view(const Offset(100, 700)));
    await tester.pump(const Duration(milliseconds: 500));
    expect(controller.selection.isCollapsed, isTrue);
    expect(controller.selection.start, isNot(5));
  });

  testWidgets('Bild wählen, dann Text antippen (ohne Ziehen)', (tester) async {
    final (controller, _, layout) = await pump(tester, 'free');
    await tester.tapAt(view(layout().pages[0].free.first.rect.center));
    await tester.pump(const Duration(milliseconds: 500));
    await tester.tapAt(view(const Offset(100, 700)));
    await tester.pump(const Duration(milliseconds: 500));
    expect(controller.selection.isCollapsed, isTrue);
  });

  testWidgets('Bild wählen, dann Text weit weg vom Bild antippen (oben)', (tester) async {
    final (controller, _, layout) = await pump(tester, 'free');
    await tester.tapAt(view(layout().pages[0].free.first.rect.center));
    await tester.pump(const Duration(milliseconds: 500));
    await tester.tapAt(view(const Offset(120, 90)));
    await tester.pump(const Duration(milliseconds: 500));
    expect(controller.selection.isCollapsed, isTrue);
  });

  testWidgets('Pfeiltasten bewegen den Cursor im Text', (tester) async {
    final (controller, _, _) = await pump(tester, 'free');
    await tester.tapAt(view(const Offset(120, 90)));
    await tester.pump(const Duration(milliseconds: 500));
    final a = controller.selection.extentOffset;
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.pump();
    expect(controller.selection.extentOffset, a + 1, reason: 'rechts');
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
    await tester.pump();
    expect(controller.selection.extentOffset, a - 1, reason: 'links');
  });

  testWidgets('Ausrichtung per Befehl wirkt im Editor', (tester) async {
    tester.view.physicalSize = const Size(800, 1100);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    final doc = FederDoc(delta: [
      {'insert': 'Kurz\n'},
    ]);
    final controller = QuillController(
      document: Document.fromJson(doc.delta),
      selection: const TextSelection.collapsed(offset: 2),
    );
    DocLayout? layout;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SizedBox(width: 800, height: 1100, child: PagedEditor(controller: controller, doc: doc, onLayout: (l) => layout = l)),
        ),
      ),
    );
    await tester.pump();
    final left = layout!.caretRect(0)!.rect.left;
    controller.formatSelection(Attribute.rightAlignment);
    await tester.pump();
    expect(layout!.caretRect(0)!.rect.left, greaterThan(left + 100));
    controller.formatSelection(LineHeightAttribute.lineHeightDouble);
    await tester.pump();
    expect(layout!.paras[0].height, greaterThan(20));
  });

  testWidgets('Kommentarblase antippen meldet die Stelle im Dokument', (tester) async {
    final doc = FederDoc(
      delta: [
        {'insert': 'Ein Satz'},
        {
          'insert': {docCommentEmbed: docCommentValue('', 'Bitte prüfen')},
        },
        {'insert': ' mit Ende.\n'},
      ],
    );
    final controller = QuillController(
      document: Document.fromJson(doc.delta),
      selection: const TextSelection.collapsed(offset: 0),
    );
    DocLayout? layout;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SizedBox(width: 800, height: 1100, child: PagedEditor(controller: controller, doc: doc, onLayout: (l) => layout = l)),
        ),
      ),
    );
    await tester.pump();
    final found = <int>{};
    for (var x = 0.0; x < layout!.pageW; x += 4) {
      for (var y = 0.0; y < 200; y += 4) {
        final at = layout!.commentAt(0, Offset(x, y));
        if (at != null) found.add(at);
      }
    }
    expect(found, {8});
  });
}
