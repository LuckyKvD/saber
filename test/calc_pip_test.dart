import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/components/pip_windows.dart';
import 'package:saber/data/kino/kino_player_service.dart';

void main() {
  tearDown(() {
    FederPip.closeAll();
    FederPip.testBuilders = null;
  });

  test('Rechner ist ein Fenster-Bereich mit eigenem Schlüssel', () {
    expect(PipKind.values, contains(PipKind.calc));
    expect(PipKind.calc.title, 'Rechner');
    expect(PipKind.calc.prefix, 'calcpip');
  });

  testWidgets('Rechner-Fenster öffnen, verkleinern, schließen', (tester) async {
    await tester.binding.setSurfaceSize(const Size(900, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    FederPip.testBuilders = {for (final k in PipKind.values) k: (_) => Center(child: Text('Inhalt ${k.name}'))};
    await tester.pumpWidget(
      MaterialApp(
        navigatorKey: kinoNavigatorKey,
        home: const Scaffold(body: Center(child: Text('Seite darunter'))),
      ),
    );
    expect(FederPip.open(PipKind.calc), isTrue);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    expect(find.byKey(const Key('calcpip-window')), findsOneWidget);
    expect(find.text('Inhalt calc'), findsOneWidget);
    await tester.tap(find.byKey(const Key('calcpip-mini')));
    await tester.pump();
    expect(find.byKey(const Key('calcpip-bubble')), findsOneWidget);
    await tester.tap(find.byKey(const Key('calcpip-bubble')));
    await tester.pump();
    await tester.tap(find.byKey(const Key('calcpip-close')));
    await tester.pump();
    expect(FederPip.isOpen(PipKind.calc), isFalse);
  });

  testWidgets('Browser-Fenster behält seinen Stand beim Verkleinern', (tester) async {
    await tester.binding.setSurfaceSize(const Size(900, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    FederPip.testBuilders = {for (final k in PipKind.values) k: (_) => const Material(child: TextField(key: Key('pip-feld')))};
    await tester.pumpWidget(MaterialApp(navigatorKey: kinoNavigatorKey, home: const Scaffold()));
    expect(FederPip.open(PipKind.browser), isTrue);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    await tester.enterText(find.byKey(const Key('pip-feld')), 'Stand');
    await tester.tap(find.byKey(const Key('browserpip-mini')));
    await tester.pump();
    expect(find.byKey(const Key('browserpip-bubble')), findsOneWidget);
    await tester.tap(find.byKey(const Key('browserpip-bubble')));
    await tester.pump();
    expect(find.text('Stand'), findsOneWidget);
  });
}
