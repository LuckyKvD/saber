import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/data/pptx/pptx_model.dart';
import 'package:saber/data/pptx/second_screen.dart';
import 'package:saber/pages/pptx/pptx_present_page.dart';
import 'package:saber/pages/pptx/pres_transition.dart';

PptxSlide _slide(String text, String notes) => PptxSlide(
  notes: notes,
  shapes: [
    PptxShape(kind: PptxKind.text, x: 10, y: 10, w: 300, h: 60, paras: [PptxPara([PptxRun(text)])]),
  ],
);

final _deck = PptxDeck(width: 720, height: 405, slides: [_slide('Eins', 'Notiz eins'), _slide('Zwei', ''), _slide('Drei', '')]);

String _page(WidgetTester tester) => tester.widget<Text>(find.byKey(const Key('present-page'))).data!;

void main() {
  final shown = <int>[];
  var closed = 0;
  var accept = true;

  setUp(() {
    shown.clear();
    closed = 0;
    accept = true;
    PptxPresentPage.debugCapture = (page) async => Uint8List.fromList([page]);
  });
  tearDown(() => PptxPresentPage.debugCapture = null);

  void mock(WidgetTester tester) {
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SecondScreen.channel, (call) async {
      switch (call.method) {
        case 'displays':
          return [
            {'name': 'Fernseher', 'width': 1920, 'height': 1080, 'own': false, 'usable': accept},
          ];
        case 'show':
          shown.add(((call.arguments as Map)['image'] as Uint8List).first);
          return accept;
        case 'close':
          closed++;
      }
      return null;
    });
  }

  testWidgets('Vollbild: Antippen und Tasten blättern', (tester) async {
    mock(tester);
    await tester.pumpWidget(MaterialApp(home: PptxPresentPage(deck: _deck)));
    await tester.pumpAndSettle();
    expect(_page(tester), '1 / 3');
    await tester.tap(find.byKey(const Key('present-area')));
    await tester.pumpAndSettle();
    expect(_page(tester), '2 / 3');
    await tester.sendKeyEvent(LogicalKeyboardKey.pageDown);
    await tester.pumpAndSettle();
    expect(_page(tester), '3 / 3');
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
    await tester.pumpAndSettle();
    expect(_page(tester), '2 / 3');
    expect(shown, isEmpty);
  });

  testWidgets('Zweiter Bildschirm: Folie wird gesendet, hier Notizen und nächste Folie', (tester) async {
    mock(tester);
    await tester.pumpWidget(MaterialApp(home: PptxPresentPage(deck: _deck, secondScreen: true)));
    await tester.pumpAndSettle();
    expect(shown, [0]);
    expect(find.text('Notiz eins'), findsOneWidget);
    expect(find.byKey(const Key('present-upcoming')), findsOneWidget);
    expect(find.byKey(const Key('present-problem')), findsNothing);
    await tester.tap(find.byKey(const Key('present-next')));
    await tester.pumpAndSettle();
    expect(shown, [0, 1]);
    await tester.tap(find.byKey(const Key('present-second')));
    await tester.pumpAndSettle();
    expect(closed, 1);
  });

  testWidgets('Ohne nutzbaren Bildschirm steht da, was Android meldet', (tester) async {
    mock(tester);
    accept = false;
    await tester.pumpWidget(MaterialApp(home: PptxPresentPage(deck: _deck, secondScreen: true)));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('present-problem')), findsOneWidget);
    expect(find.textContaining('Fernseher · 1920 × 1080 · nicht nutzbar'), findsOneWidget);
  });

  testWidgets('Animierte Objekte erscheinen Schritt für Schritt', (tester) async {
    mock(tester);
    PptxShape box(String text, [String anim = '']) => PptxShape(kind: PptxKind.text, x: 10, y: 10, w: 300, h: 60, anim: anim, paras: [PptxPara([PptxRun(text)])]);
    final deck = PptxDeck(
      width: 720,
      height: 405,
      slides: [
        PptxSlide(shapes: [box('fest'), box('erst', 'fly'), box('dann', 'fade')]),
        PptxSlide(transition: 'cube', shapes: [box('zwei')]),
      ],
    );
    bool sees(String text) => find.textContaining(text, findRichText: true).evaluate().isNotEmpty;
    Future<void> next() async {
      await tester.sendKeyEvent(LogicalKeyboardKey.pageDown);
      await tester.pumpAndSettle();
    }

    await tester.pumpWidget(MaterialApp(home: PptxPresentPage(deck: deck)));
    await tester.pumpAndSettle();
    expect([sees('fest'), sees('erst'), sees('dann')], [true, false, false]);
    await next();
    expect([sees('erst'), sees('dann')], [true, false]);
    await next();
    expect(sees('dann'), isTrue);
    await next();
    expect(_page(tester), '2 / 2');
    expect(sees('zwei'), isTrue);
    // Zurück: die vorige Folie ist vollständig, dann verschwindet eines nach dem anderen.
    await tester.sendKeyEvent(LogicalKeyboardKey.pageUp);
    await tester.pumpAndSettle();
    expect([_page(tester), sees('dann')], ['1 / 2', true]);
    await tester.sendKeyEvent(LogicalKeyboardKey.pageUp);
    await tester.pumpAndSettle();
    expect([_page(tester), sees('dann')], ['1 / 2', false]);
  });

  testWidgets('Alle Übergänge laufen ohne Fehler durch', (tester) async {
    for (final kind in ['fade', 'push', 'wipe', 'cube', 'page', 'fallin', 'fallout']) {
      for (final t in [0.0, 0.3, 0.7, 1.0]) {
        await tester.pumpWidget(MaterialApp(home: PresTransition(kind: kind, t: t, old: const Text('alt'), next: const Text('neu'))));
        expect(tester.takeException(), isNull, reason: '$kind $t');
        expect(find.text('neu'), findsOneWidget);
      }
    }
  });

}
