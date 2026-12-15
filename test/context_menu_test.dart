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
    expect(find.byType(TextSelectionToolbar), findsOneWidget);
    expect(find.byType(DesktopTextSelectionToolbar), findsNothing);
  });
}
