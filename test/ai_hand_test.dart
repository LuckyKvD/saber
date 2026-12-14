import 'dart:math';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/data/flavor_config.dart';
import 'package:saber/data/games/backgammon.dart';
import 'package:saber/data/prefs.dart';
import 'package:saber/pages/games/ai_hand.dart';
import 'package:saber/pages/games/backgammon_page.dart';
import 'package:saber/pages/games/chess_page.dart';

void tester(WidgetTester t) {
  t.view.physicalSize = const Size(412 * 3, 2400);
  t.view.devicePixelRatio = 3;
  addTearDown(t.view.reset);
}

void main() {
  setUpAll(FlavorConfig.setupFromEnvironment);
  setUp(() {
    stows.savedGames.value = '';
    stows.gameHand.value = true;
    stows.gameSpeed.value = 2;
    GameTempo.forceHand = true;
  });
  tearDown(() => GameTempo.forceHand = false);

  test('Tempo: langsam ist länger als schnell, in Tests ohne Hand-Erzwingung gleich null', () {
    stows.gameSpeed.value = 0;
    final slow = GameTempo.ms(1000);
    stows.gameSpeed.value = 2;
    final fast = GameTempo.ms(1000);
    expect(slow, greaterThan(fast));
    GameTempo.forceHand = false;
    expect(GameTempo.ms(1000), Duration.zero);
    expect(GameTempo.handOn, isFalse);
  });

  testWidgets('Schach: Hand erscheint beim Zug des Computers und verschwindet danach', (t) async {
    tester(t);
    await t.pumpWidget(
      MaterialApp(
        home: ChessPage(
          fen: 'rnbqkbnr/pppppppp/8/8/4P3/8/PPPP1PPP/RNBQKBNR b KQkq - 0 1',
          resumeLast: false,
          ai: (fen, level) async => 'e7e5',
        ),
      ),
    );
    await t.pump();
    await t.pump(const Duration(milliseconds: 200));
    expect(find.byKey(const Key('ai-hand')), findsOneWidget);
    await t.pumpAndSettle();
    expect(find.byKey(const Key('ai-hand')), findsNothing);
    expect(t.widget<Text>(find.byKey(const Key('chess-status'))).data, contains('bist dran'));
  });

  testWidgets('Backgammon: Hand zieht die Steine des Computers', (t) async {
    tester(t);
    final g = Backgammon.start()
      ..turn = 1
      ..setDice(3, 1);
    final before = g.pts.toList();
    Future<List<int>> ai(Map<String, dynamic> st, int level) async {
      final b = Backgammon.fromJson(st)!;
      return [for (final m in bgChoose(b, 1, Random(2))) m.code];
    }

    await t.pumpWidget(MaterialApp(home: BackgammonPage(start: g, resumeLast: false, ai: ai, rng: Random(5), aiDelay: Duration.zero)));
    await t.pump();
    await t.pump(const Duration(milliseconds: 300));
    expect(find.byKey(const Key('ai-hand')), findsOneWidget);
    for (var i = 0; i < 12; i++) {
      await t.pump(const Duration(milliseconds: 400));
    }
    await t.pumpAndSettle();
    expect(find.byKey(const Key('ai-hand')), findsNothing);
    expect(g.pts, isNot(before));
    expect(g.turn, 0);
  });
}
