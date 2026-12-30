import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/components/theming/feder_context_menu.dart';

void main() {
  testWidgets('Textauswahl zeigt auch in der Ubuntu-Ansicht die Mobil-Leiste',
      (tester) async {
    final ctrl = TextEditingController(text: 'Hallo schöne Welt');
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(platform: TargetPlatform.linux),
        home: Scaffold(
          body: TextField(
            key: const Key('f'),
            controller: ctrl,
            contextMenuBuilder: federContextMenu,
          ),
        ),
      ),
    );
    await tester.tap(find.byKey(const Key('f')));
    await tester.pump();
    ctrl.selection = const TextSelection(baseOffset: 0, extentOffset: 5);
    await tester.pump();
    final state = tester.state<EditableTextState>(find.byType(EditableText));
    expect(state.showToolbar(), isTrue);
    await tester.pump();
    expect(find.byType(FederCompactToolbar), findsOneWidget);
    expect(find.byType(DesktopTextSelectionToolbar), findsNothing);
  });

  testWidgets('Die Leiste ist klein (höchstens 40 hoch) und hat Kopieren', (tester) async {
    final ctrl = TextEditingController(text: 'Hallo schöne Welt');
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Padding(
            padding: const EdgeInsets.only(top: 200),
            child: TextField(key: const Key('f'), controller: ctrl, contextMenuBuilder: federContextMenu),
          ),
        ),
      ),
    );
    await tester.tap(find.byKey(const Key('f')));
    await tester.pump();
    ctrl.selection = const TextSelection(baseOffset: 0, extentOffset: 5);
    await tester.pump();
    tester.state<EditableTextState>(find.byType(EditableText)).showToolbar();
    await tester.pump();
    final bar = tester.getSize(find.byKey(const Key('feder-compact-toolbar')));
    expect(bar.height, lessThanOrEqualTo(federToolbarHeight));
    expect(find.text('Copy'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Ein Tipp auf Kopieren legt den Text in die Zwischenablage', (tester) async {
    String? copied;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') copied = (call.arguments as Map)['text'] as String?;
      return null;
    });
    addTearDown(() => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, null));
    final ctrl = TextEditingController(text: 'Hallo schöne Welt');
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: TextField(key: const Key('f'), controller: ctrl, contextMenuBuilder: federContextMenu))));
    await tester.tap(find.byKey(const Key('f')));
    await tester.pump();
    ctrl.selection = const TextSelection(baseOffset: 0, extentOffset: 5);
    await tester.pump();
    tester.state<EditableTextState>(find.byType(EditableText)).showToolbar();
    await tester.pump();
    await tester.tap(find.text('Copy'));
    await tester.pump();
    expect(copied, 'Hallo');
  });

  testWidgets('Leiste liegt im Overlay unter der Kopfzeile und rutscht nicht nach oben heraus', (tester) async {
    final ctrl = TextEditingController(text: 'Hallo schöne Welt');
    // Wie in Feder: Kopfzeile als Geschwister über der App (eigenes Overlay beginnt erst darunter).
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: Column(
          children: [
            const SizedBox(height: 90),
            Expanded(
              child: MaterialApp(
                home: Scaffold(
                  body: Align(
                    alignment: Alignment.topLeft,
                    child: TextField(key: const Key('f'), controller: ctrl, contextMenuBuilder: federContextMenu),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
    await tester.tap(find.byKey(const Key('f')));
    await tester.pump();
    ctrl.selection = const TextSelection(baseOffset: 0, extentOffset: 5);
    await tester.pump();
    tester.state<EditableTextState>(find.byType(EditableText)).showToolbar();
    await tester.pump();
    await tester.pump();
    final r = tester.getRect(find.byKey(const Key('feder-compact-toolbar')));
    expect(r.top, greaterThanOrEqualTo(90));
    // Unter der Markierung, ohne sie zu verdecken
    final field = tester.getRect(find.byKey(const Key('f')));
    expect(r.top, greaterThanOrEqualTo(field.top));
    expect(tester.takeException(), isNull);
  });

  testWidgets('Ohne gemeldete Unterkante: Leiste landet trotzdem nicht hinter der Funktionsleiste (Overlay beginnt ganz oben)', (tester) async {
    federHeaderBottom.value = 0;
    final ctrl = TextEditingController(text: 'Hallo schöne Welt');
    // Wie auf dem Tablet: Das Overlay der App liegt unter der Funktionsleiste, die darüber gezeichnet wird.
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: Stack(
          children: [
            MaterialApp(
              home: Scaffold(
                body: Padding(
                  padding: const EdgeInsets.only(top: 50),
                  child: TextField(key: const Key('f'), controller: ctrl, contextMenuBuilder: federContextMenu),
                ),
              ),
            ),
            const Positioned(top: 0, left: 0, right: 0, height: 46, child: ColoredBox(color: Color(0xFF0B1A33))),
          ],
        ),
      ),
    );
    await tester.tap(find.byKey(const Key('f')));
    await tester.pump();
    ctrl.selection = const TextSelection(baseOffset: 0, extentOffset: 5);
    await tester.pump();
    tester.state<EditableTextState>(find.byType(EditableText)).showToolbar();
    await tester.pump();
    await tester.pump();
    final r = tester.getRect(find.byKey(const Key('feder-compact-toolbar')));
    expect(r.top, greaterThanOrEqualTo(46));
    final field = tester.getRect(find.byKey(const Key('f')));
    expect(r.top, greaterThanOrEqualTo(field.top));
    expect(tester.takeException(), isNull);
  });

  testWidgets('Die Leiste bleibt unter der obersten Funktionsleiste', (tester) async {
    federHeaderBottom.value = 120;
    addTearDown(() => federHeaderBottom.value = 0);
    final ctrl = TextEditingController(text: 'Hallo schöne Welt');
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Padding(
            padding: const EdgeInsets.only(top: 124),
            child: TextField(key: const Key('f'), controller: ctrl, contextMenuBuilder: federContextMenu),
          ),
        ),
      ),
    );
    await tester.tap(find.byKey(const Key('f')));
    await tester.pump();
    ctrl.selection = const TextSelection(baseOffset: 0, extentOffset: 5);
    await tester.pump();
    tester.state<EditableTextState>(find.byType(EditableText)).showToolbar();
    await tester.pump();
    expect(tester.getTopLeft(find.byKey(const Key('feder-compact-toolbar'))).dy, greaterThanOrEqualTo(120));
  });

  testWidgets('Die Funktionsleiste meldet ihre Unterkante', (tester) async {
    federHeaderBottom.value = 0;
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: Column(children: [SizedBox(height: 30), FederHeaderReporter(child: SizedBox(height: 80, width: 100)), Expanded(child: SizedBox())]),
        ),
      ),
    );
    await tester.pump();
    expect(federHeaderBottom.value, 110);
    await tester.pumpWidget(const MaterialApp(home: Scaffold(body: SizedBox())));
    await tester.pump();
    expect(federHeaderBottom.value, 0);
  });

  testWidgets('Auf Android hat die Markierung Anfasser, das Ubuntu-Aussehen bleibt', (tester) async {
    final theme = federTouchTheme(ThemeData(platform: TargetPlatform.linux));
    expect(theme.platform, TargetPlatform.android);
    expect(federUbuntu(theme), isTrue);
    final ctrl = TextEditingController(text: 'Hallo schöne Welt');
    await tester.pumpWidget(MaterialApp(theme: theme, home: Scaffold(body: TextField(key: const Key('f'), controller: ctrl, contextMenuBuilder: federContextMenu))));
    await tester.longPress(find.byKey(const Key('f')));
    await tester.pumpAndSettle();
    final state = tester.state<EditableTextState>(find.byType(EditableText));
    expect(state.selectionOverlay?.handlesAreVisible, isTrue);
  });
}
