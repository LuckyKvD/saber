import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/components/theming/feder_edit_bar.dart';

void main() {
  testWidgets('Feste Bearbeiten-Zeile: alles auswählen, kopieren, ausschneiden, einfügen', (tester) async {
    String? clip;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') clip = (call.arguments as Map)['text'] as String?;
      if (call.method == 'Clipboard.getData') return <String, Object?>{'text': clip};
      return null;
    });
    addTearDown(() => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, null));

    final ctrl = TextEditingController(text: 'test');
    var changes = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          appBar: AppBar(
            title: TextField(controller: ctrl, autofocus: true),
            bottom: FederEditBar(controller: ctrl, onChanged: () => changes++),
          ),
        ),
      ),
    );
    await tester.pump();

    await tester.tap(find.byKey(const Key('edit-bar-all')));
    await tester.pump();
    expect(ctrl.selection, const TextSelection(baseOffset: 0, extentOffset: 4));

    await tester.tap(find.byKey(const Key('edit-bar-copy')));
    await tester.pump();
    expect(clip, 'test');

    await tester.tap(find.byKey(const Key('edit-bar-cut')));
    await tester.pump();
    expect(ctrl.text, '');
    expect(changes, 1);

    await tester.tap(find.byKey(const Key('edit-bar-paste')));
    await tester.pump();
    expect(ctrl.text, 'test');
    expect(changes, 2);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Ohne Markierung sind Ausschneiden und Kopieren ausgegraut', (tester) async {
    final ctrl = TextEditingController(text: 'abc');
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: FederEditBar(controller: ctrl))));
    TextButton button(String key) => tester.widget<TextButton>(find.byKey(Key('edit-bar-$key')));
    expect(button('cut').onPressed, isNull);
    expect(button('copy').onPressed, isNull);
    expect(button('paste').onPressed, isNotNull);
  });
}
