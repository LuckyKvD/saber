import 'dart:math';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/data/flavor_config.dart';
import 'package:saber/data/games/backgammon.dart';
import 'package:saber/data/games/game_stats.dart';
import 'package:saber/data/games/saved_games.dart';
import 'package:saber/data/prefs.dart';
import 'package:saber/pages/games/backgammon_page.dart';
import 'package:saber/pages/games/games_page.dart';

void tester(WidgetTester t) {
  t.view.physicalSize = const Size(412 * 3, 2400);
  t.view.devicePixelRatio = 3;
  addTearDown(t.view.reset);
}

Future<List<int>> fakeAi(Map<String, dynamic> state, int level) async {
  final g = Backgammon.fromJson(state)!;
  return [for (final m in bgChoose(g, 1, Random(2))) m.code];
}

BackgammonPage page({Backgammon? start, bool resume = false}) =>
    BackgammonPage(start: start, resumeLast: resume, ai: fakeAi, rng: Random(5), aiDelay: Duration.zero, rollTime: Duration.zero);

void main() {
  setUpAll(FlavorConfig.setupFromEnvironment);
  setUp(() {
    stows.savedGames.value = '';
    stows.gameStats.value = '';
  });

  testWidgets('Backgammon: Stein antippen, Ziele mit beiden Würfeln, Zug zurück', (t) async {
    tester(t);
    final g = Backgammon.start()..setDice(3, 1);
    await t.pumpWidget(MaterialApp(home: page(start: g)));
    await t.pumpAndSettle();
    expect(find.byKey(const Key('bg-board')), findsOneWidget);
    // Punkt 13 (Feld 12) antippen, auf Punkt 10 (Feld 9) setzen: Würfel 3.
    await t.tap(find.byKey(const Key('bg-point-12')));
    await t.pump();
    await t.tap(find.byKey(const Key('bg-point-9')));
    await t.pumpAndSettle();
    expect(g.pts[12], 4);
    expect(g.pts[9], 1);
    expect(g.rem, [1]);
    await t.tap(find.byKey(const Key('bg-undo')));
    await t.pumpAndSettle();
    expect(g.pts[12], 5);
    expect(g.pts[9], 0);
    expect(g.rem.length, 2);
    // Ziel nur mit beiden Würfeln: Punkt 13 -> Punkt 9 (Feld 8) über 3 und 1.
    await t.tap(find.byKey(const Key('bg-point-12')));
    await t.pump();
    await t.tap(find.byKey(const Key('bg-point-8')));
    await t.pumpAndSettle();
    expect(g.pts[12], 4);
    // Beide Würfel gespielt: Computer (Schwarz) ist dran gewesen und Weiß würfelt wieder.
    expect(g.turn, 0);
    expect(g.rolled, isFalse);
    expect(t.widget<Text>(find.byKey(const Key('bg-status'))).data, contains('würfeln'));
  });

  testWidgets('Backgammon: Neue Partie beginnt mit Eröffnungswurf', (t) async {
    tester(t);
    await t.pumpWidget(MaterialApp(home: page()));
    await t.pumpAndSettle();
    // Je nach Eröffnungswurf beginnt der Computer; dann wartet am Ende Weiß (Du) oder ist schon am Zug.
    final s = t.widget<Text>(find.byKey(const Key('bg-status'))).data!;
    expect(s, isNotEmpty);
    expect(find.byKey(const Key('bg-roll')), findsOneWidget);
  });

  testWidgets('Backgammon: Stein auf der Bar ist gleich ausgewählt', (t) async {
    tester(t);
    final g = Backgammon()
      ..bar[0] = 1
      ..pts[10] = 1
      ..pts[0] = -2;
    g.setDice(3, 2);
    await t.pumpWidget(MaterialApp(home: page(start: g)));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('bg-point-21')));
    await t.pumpAndSettle();
    expect(g.bar[0], 0);
    expect(g.pts[21], 1);
  });

  testWidgets('Backgammon: Ausspielen über die Ablage', (t) async {
    tester(t);
    final g = Backgammon()
      ..pts[5] = 1
      ..pts[0] = 1
      ..off[0] = 13
      ..pts[15] = -2
      ..pts[18] = -13;
    g.setDice(6, 1);
    await t.pumpWidget(MaterialApp(home: page(start: g)));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('bg-point-5')));
    await t.pump();
    await t.tap(find.byKey(const Key('bg-off-tray')));
    await t.pumpAndSettle();
    expect(g.off[0], 14);
  });

  testWidgets('Backgammon: Sieg mit Gammon wird gezählt und gefeiert', (t) async {
    tester(t);
    final g = Backgammon()
      ..pts[0] = 1
      ..off[0] = 14
      ..pts[10] = -15;
    g.setDice(1, 2);
    await t.pumpWidget(MaterialApp(home: page(start: g)));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('bg-point-0')));
    await t.pump();
    await t.tap(find.byKey(const Key('bg-off-tray')));
    await t.pump();
    await t.pump(const Duration(milliseconds: 400));
    expect(g.winner, 0);
    expect(g.winPoints, 2);
    expect(find.byKey(const Key('bg-again')), findsOneWidget);
    final st = GameStats.parse(stows.gameStats.value);
    final lv = stows.duelLevel.value;
    expect(st.duel('bg$lv').won, 1);
    expect(st.duel('bgG$lv').won, 1);
  });

  testWidgets('Backgammon: Kachel auf der Spiele-Seite und Regeln im Menü', (t) async {
    tester(t);
    await t.pumpWidget(const MaterialApp(home: GamesPage()));
    await t.pumpAndSettle();
    expect(find.byKey(const Key('game-backgammon')), findsOneWidget);
    await t.pumpWidget(MaterialApp(home: page()));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('bg-menu')));
    await t.pumpAndSettle();
    await t.tap(find.text('Regeln'));
    await t.pumpAndSettle();
    expect(find.byKey(const Key('rules-sheet')), findsOneWidget);
    expect(find.text('Würfeln und Ziehen'), findsOneWidget);
  });

  testWidgets('Backgammon am Tisch: nur wer dran ist, hat Würfel', (t) async {
    tester(t);
    final g = Backgammon.start()..setDice(3, 2);
    SavedGames.upsert(
      SavedGame(id: 'x', game: 'backgammon', name: 'Tisch', mode: 'table', level: 1, p1: 'Weiß', p2: 'Schwarz')
        ..extra = {'g': g.toJson()},
    );
    await t.pumpWidget(MaterialApp(home: page(resume: true)));
    await t.pumpAndSettle();
    expect(find.byKey(const Key('bg-die-0')), findsOneWidget);
    expect(find.byKey(const Key('bg-die-top-0')), findsNothing);
    expect(find.byKey(const Key('bg-die-idle-top')), findsNothing);
  });
}
