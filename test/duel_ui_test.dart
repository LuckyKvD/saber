import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/data/flavor_config.dart';
import 'package:saber/data/games/saved_games.dart';
import 'package:saber/data/prefs.dart';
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
  setUp(() => stows.savedGames.value = '');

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

  testWidgets('Schach: Partie bleibt nach dem Schließen erhalten', (t) async {
    tester(t);
    await t.pumpWidget(MaterialApp(home: ChessPage(ai: (fen, level) async => 'e7e5')));
    await t.tap(find.byKey(const Key('sq-12')));
    await t.pump();
    await t.tap(find.byKey(const Key('sq-28')));
    await t.pumpAndSettle();
    expect(tester0(t, 'move-0-b'), 'e5');
    await t.pumpWidget(const MaterialApp(home: SizedBox()));
    expect(SavedGames.last('schach')!.moves, ['e2e4', 'e7e5']);
    await t.pumpWidget(MaterialApp(home: ChessPage(ai: (fen, level) async => null)));
    await t.pump();
    expect(tester0(t, 'move-0-w'), 'e4');
    expect(tester0(t, 'move-0-b'), 'e5');
  });

  testWidgets('Schach: zwei Spieler am Tisch mit Namen, Regeln im Menü', (t) async {
    tester(t);
    SavedGames.upsert(SavedGame(id: 'x', game: 'schach', name: 'Test', mode: 'table', p1: 'Anna', p2: 'Ben', moves: ['e2e4']));
    await t.pumpWidget(MaterialApp(home: ChessPage(ai: (fen, level) async => null)));
    await t.pump();
    expect(find.text('Schach · 2 Spieler'), findsOneWidget);
    expect(find.byKey(const Key('chess-status-top')), findsOneWidget);
    expect(t.widget<Text>(find.byKey(const Key('chess-status-top'))).data, 'Ben, du bist dran.');
    // Schwarz zieht e7-e5, dann ist Anna wieder dran.
    await t.tap(find.byKey(const Key('sq-52')));
    await t.pump();
    await t.tap(find.byKey(const Key('sq-36')));
    await t.pumpAndSettle();
    expect(t.widget<Text>(find.byKey(const Key('chess-status'))).data, 'Anna, du bist dran.');
    expect(find.text('Anna'), findsWidgets);
    await t.tap(find.byKey(const Key('chess-menu')));
    await t.pumpAndSettle();
    await t.tap(find.text('Regeln'));
    await t.pumpAndSettle();
    expect(find.byKey(const Key('rules-sheet')), findsOneWidget);
  });

  testWidgets('Dame: Neues Spiel zu zweit über den Dialog und Partie merken', (t) async {
    tester(t);
    await t.pumpWidget(MaterialApp(home: DamePage(ai: (b, side, level) async => null)));
    await t.pump();
    await t.tap(find.byKey(const Key('dame-menu')));
    await t.pumpAndSettle();
    await t.tap(find.text('Neues Spiel …'));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('mode-table')));
    await t.pump();
    await t.enterText(find.byKey(const Key('name-p1')), 'Mia');
    await t.enterText(find.byKey(const Key('name-p2')), 'Tom');
    await t.tap(find.byKey(const Key('new-duel-ok')));
    await t.pumpAndSettle();
    expect(find.text('Dame · 2 Spieler'), findsOneWidget);
    expect(t.widget<Text>(find.byKey(const Key('dame-status'))).data, 'Mia, du bist dran.');
    await t.tap(find.byKey(const Key('sq-18')));
    await t.pump();
    await t.tap(find.byKey(const Key('sq-27')));
    await t.pumpAndSettle();
    expect(t.widget<Text>(find.byKey(const Key('dame-status-top'))).data, 'Tom, du bist dran.');
    final saved = SavedGames.last('dame')!;
    expect(saved.p1, 'Mia');
    expect(saved.moves, ['18>27']);
  });
}
