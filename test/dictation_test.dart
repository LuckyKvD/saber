import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/components/voice/dictation_dialog.dart';

void main() {
  testWidgets('Diktier-Dialog: erst Start-Knopf, nie automatische Aufnahme; Abbrechen schließt', (t) async {
    String? result = 'unberührt';
    await t.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (c) => Scaffold(
            body: TextButton(
              key: const Key('open'),
              onPressed: () async => result = await dictateText(c),
              child: const Text('auf'),
            ),
          ),
        ),
      ),
    );
    await t.tap(find.byKey(const Key('open')));
    await t.pumpAndSettle();
    expect(find.byKey(const Key('dictation-dialog')), findsOneWidget);
    expect(find.byKey(const Key('dictation-start')), findsOneWidget);
    expect(find.byKey(const Key('dictation-time')), findsNothing);
    await t.tap(find.text('Abbrechen'));
    await t.pumpAndSettle();
    expect(find.byKey(const Key('dictation-dialog')), findsNothing);
    expect(result, isNull);
  });
}
