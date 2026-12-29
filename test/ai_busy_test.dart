import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/components/ai_busy.dart';

void main() {
  testWidgets('Fortschrittsfenster zählt die Zeit und schließt sich selbst', (t) async {
    final work = Completer<int>();
    late Future<int> result;
    await t.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (c) => TextButton(onPressed: () => result = withAiBusy(c, 'Die KI arbeitet', work.future), child: const Text('los')),
        ),
      ),
    );
    await t.tap(find.text('los'));
    await t.pump();
    await t.pump(const Duration(seconds: 65));
    expect(find.text('Läuft seit 1:05'), findsOneWidget);
    work.complete(7);
    await t.pumpAndSettle();
    expect(find.byKey(const Key('ai-busy')), findsNothing);
    expect(await result, 7);
  });
}
