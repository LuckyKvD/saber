import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/components/dock/feder_dock.dart';

void main() {
  testWidgets('Dock-Blatt öffnet nur einmal, zweiter Druck schließt es', (tester) async {
    late BuildContext ctx;
    var opened = 0;
    await tester.pumpWidget(MaterialApp(home: Builder(builder: (c) {
      ctx = c;
      return const SizedBox();
    })));

    Future<void> open() async {
      opened++;
      await showModalBottomSheet<void>(
        context: ctx,
        builder: (c) {
          DockToggle.mark('t', c);
          return const SizedBox(height: 100, child: Text('Blatt'));
        },
      );
    }

    unawaited(DockToggle.toggle('t', open));
    await tester.pumpAndSettle();
    expect(find.text('Blatt'), findsOneWidget);
    expect(DockToggle.isOpen('t'), isTrue);

    // Zweiter Druck: schließt, öffnet nicht noch eins.
    unawaited(DockToggle.toggle('t', open));
    await tester.pumpAndSettle();
    expect(find.text('Blatt'), findsNothing);
    expect(opened, 1);
    expect(DockToggle.isOpen('t'), isFalse);

    // Dritter Druck: öffnet wieder.
    unawaited(DockToggle.toggle('t', open));
    await tester.pumpAndSettle();
    expect(find.text('Blatt'), findsOneWidget);
    expect(opened, 2);
    DockToggle.close('t');
    await tester.pumpAndSettle();
  });

  testWidgets('Schnelles Doppeltippen während des Ladens öffnet nur einmal', (tester) async {
    var opened = 0;
    await tester.pumpWidget(const MaterialApp(home: SizedBox()));
    Future<void> slow() async {
      opened++;
      await Future<void>.delayed(const Duration(milliseconds: 50));
    }

    unawaited(DockToggle.toggle('s', slow));
    unawaited(DockToggle.toggle('s', slow));
    await tester.pump(const Duration(milliseconds: 100));
    expect(opened, 1);
  });
}
