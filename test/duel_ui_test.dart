import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/data/flavor_config.dart';
import 'package:saber/pages/games/chess_page.dart';
import 'package:saber/pages/games/dame_page.dart';
import 'package:saber/pages/games/games_page.dart';

int sq(String s) => 'abcdefgh'.indexOf(s[0]) + (int.parse(s[1]) - 1) * 8;

String tester0(WidgetTester t, String key) => t.widget<Text>(find.byKey(Key(key))).data!;

void tester(WidgetTester t) {
  t.view.physicalSize = const Size(412 * 3, 2400);
  t.view.devicePixelRatio = 3;
  addTearDown(t.view.reset);
}

void main() {
  setUpAll(FlavorConfig.setupFromEnvironment);

  testWidgets('Schach: Zug per Antippen, Computer antwortet, Zug zurück', (t) async {
    tester(t);
    await t.pumpWidget(MaterialApp(home: ChessPage(ai: (fen, level) async => 'e7e5')));
    await t.pump();
    await t.tap(find.byKey(const Key('sq-12')));
    await t.pump();
    expect(find.byKey(const Key('dot-28')), findsOneWidget);
    await t.tap(find.byKey(const Key('sq-28')));
    await t.pumpAndSettle();
    expect(find.text('Letzter Zug: e7–e5'), findsOneWidget);
    expect(find.byKey(const Key('move-0-w')), findsOneWidget);
    expect(tester0(t, 'move-0-w'), 'e4');
    expect(tester0(t, 'move-0-b'), 'e5');
    await t.tap(find.byKey(const Key('chess-undo')));
    await t.pumpAndSettle();
    expect(find.text('Weiß beginnt.'), findsOneWidget);
  });

  testWidgets('Schach: Zug per Ziehen mit dem Finger', (t) async {
    tester(t);
    await t.pumpWidget(MaterialApp(home: ChessPage(ai: (fen, level) async => null)));
    await t.pump();
    final g = await t.startGesture(t.getCenter(find.byKey(const Key('sq-12'))));
    await g.moveTo(t.getCenter(find.byKey(const Key('sq-28'))), timeStamp: const Duration(milliseconds: 50));
    await g.moveTo(t.getCenter(find.byKey(const Key('sq-28'))) + const Offset(1, 1), timeStamp: const Duration(milliseconds: 100));
    await g.up();
    await t.pumpAndSettle();
    expect(find.text('Letzter Zug: e2–e4'), findsOneWidget);
  });

  testWidgets('Schach: Matt wird erkannt und eingetragen', (t) async {
    tester(t);
    await t.pumpWidget(MaterialApp(home: ChessPage(fen: '6k1/5ppp/8/8/8/8/8/R3K3 w - - 0 1', ai: (fen, level) async => null)));
    await t.pump();
    await t.tap(find.byKey(const Key('sq-0')));

    await t.pump();
    await t.tap(find.byKey(const Key('sq-56')));
    await t.pump();
    await t.pump(const Duration(milliseconds: 600));
    expect(find.text('Gewonnen!'), findsOneWidget);
  });

  testWidgets('Dame: Zug per Antippen, Computer antwortet', (t) async {
    tester(t);
    await t.pumpWidget(MaterialApp(home: DamePage(ai: (b, side, level) async => [sq('b6'), sq('a5')])));
    await t.pump();
    // c3 (18) → d4 (27)
    await t.tap(find.byKey(const Key('sq-18')));
    await t.pump();
    expect(find.byKey(const Key('dot-27')), findsOneWidget);
    await t.tap(find.byKey(const Key('sq-27')));
    await t.pumpAndSettle();
    expect(find.text('Du bist dran.'), findsOneWidget);
    expect(find.byKey(const Key('dame-undo')), findsOneWidget);
    expect(tester0(t, 'move-0-w'), 'c3-d4');
    expect(tester0(t, 'move-0-b'), 'b6-a5');
  });

  testWidgets('Spiele-Auswahl zeigt Schach und Dame', (t) async {
    tester(t);
    await t.pumpWidget(const MaterialApp(home: GamesPage()));
    expect(find.byKey(const Key('game-schach')), findsOneWidget);
    expect(find.byKey(const Key('game-dame')), findsOneWidget);
  });
}
