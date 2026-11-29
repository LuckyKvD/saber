import 'package:flutter/material.dart';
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
    final k = 784 / DocLayout.pageW;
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

    // ignore: avoid_print
    print('DIAG vor Tipp: sel=${controller.selection} handles=${find.byIcon(Icons.rotate_right).evaluate().length}');
    await tester.tapAt(view(const Offset(100, 700)));
    await tester.pump(const Duration(milliseconds: 500));
    // ignore: avoid_print
    print('DIAG nach Tipp: sel=${controller.selection} handles=${find.byIcon(Icons.rotate_right).evaluate().length}');
    await tester.tapAt(view(const Offset(100, 700)));
    await tester.pump(const Duration(milliseconds: 500));
    // ignore: avoid_print
    print('DIAG nach 2. Tipp: sel=${controller.selection} handles=${find.byIcon(Icons.rotate_right).evaluate().length}');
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
    // ignore: avoid_print
    print('DIAG Menü offen: ${find.text('Text läuft herum').evaluate().length}');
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
    // ignore: avoid_print
    print('DIAG A: sel=${controller.selection}');
    expect(controller.selection.isCollapsed, isTrue);
    expect(controller.selection.start, isNot(5));
  });

  testWidgets('Bild wählen, dann Text antippen (ohne Ziehen)', (tester) async {
    final (controller, _, layout) = await pump(tester, 'free');
    await tester.tapAt(view(layout().pages[0].free.first.rect.center));
    await tester.pump(const Duration(milliseconds: 500));
    await tester.tapAt(view(const Offset(100, 700)));
    await tester.pump(const Duration(milliseconds: 500));
    // ignore: avoid_print
    print('DIAG B: sel=${controller.selection}');
    expect(controller.selection.isCollapsed, isTrue);
  });

  testWidgets('Bild wählen, dann Text weit weg vom Bild antippen (oben)', (tester) async {
    final (controller, _, layout) = await pump(tester, 'free');
    await tester.tapAt(view(layout().pages[0].free.first.rect.center));
    await tester.pump(const Duration(milliseconds: 500));
    await tester.tapAt(view(const Offset(120, 90)));
    await tester.pump(const Duration(milliseconds: 500));
    // ignore: avoid_print
    print('DIAG C: sel=${controller.selection}');
    expect(controller.selection.isCollapsed, isTrue);
  });
}
