import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/data/flavor_config.dart';
import 'package:saber/data/games/ludo.dart';
import 'package:saber/data/games/saved_games.dart';
import 'package:saber/data/prefs.dart';
import 'package:saber/pages/games/games_page.dart';
import 'package:saber/pages/games/ludo_page.dart';

void tester(WidgetTester t) {
  t.view.physicalSize = const Size(412 * 3, 2400);
  t.view.devicePixelRatio = 3;
  addTearDown(t.view.reset);
}

LudoPage page() => const LudoPage(seed: 3, aiDelay: Duration.zero, rollTime: Duration.zero);

void main() {
  setUpAll(FlavorConfig.setupFromEnvironment);
  setUp(() => stows.savedGames.value = '');

  testWidgets('Ludo: Würfeln per Tippen, Computer spielt weiter, Partie wird gemerkt', (t) async {
    tester(t);
    await t.pumpWidget(MaterialApp(home: page()));
    await t.pumpAndSettle();
    expect(find.text('Spieler 1: Tippe auf den Würfel.'), findsOneWidget);
    await t.tap(find.byKey(const Key('ludo-die-0')));
    await t.pumpAndSettle();
    final status = t.widget<Text>(find.byKey(const Key('ludo-status'))).data!;
    expect(status, contains('Spieler 1'));
    expect(SavedGames.last('ludo'), isNotNull);
    expect(find.byKey(const Key('ludo-piece-3-3')), findsOneWidget);
  });

  testWidgets('Ludo: Figur antippen zieht sie und der Computer ist danach dran', (t) async {
    tester(t);
    final g = Ludo([0, 1], seed: 1, names: ['Anna', 'Computer Blau', 'Gelb', 'Grün']);
    g.pos[0][0] = 5;
    g.rollDie(force: 3);
    SavedGames.upsert(SavedGame(id: 'l1', game: 'ludo', name: 'Test', mode: 'table', extra: {'g': g.toJson(), 'h': [true, false, false, false]}));
    await t.pumpWidget(MaterialApp(home: page()));
    await t.pumpAndSettle();
    expect(find.text('Anna: Tippe eine leuchtende Figur an.'), findsOneWidget);
    await t.tap(find.byKey(const Key('ludo-piece-0-0')));
    await t.pumpAndSettle();
    final saved = SavedGames.last('ludo')!;
    final back = Ludo.fromJson(Map<String, dynamic>.from(saved.extra!['g'] as Map))!;
    expect(back.pos[0][0], 8);
    // Der Computer hat gewürfelt; jetzt wartet wieder der Mensch (oder die Partie läuft für ihn weiter).
    expect(t.widget<Text>(find.byKey(const Key('ludo-status'))).data, contains('Anna'));
  });

  testWidgets('Ludo: Neues Spiel mit drei Sitzen und Regeln im Menü', (t) async {
    tester(t);
    await t.pumpWidget(MaterialApp(home: page()));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('ludo-menu')));
    await t.pumpAndSettle();
    await t.tap(find.text('Neues Spiel …'));
    await t.pumpAndSettle();
    await t.tap(find.descendant(of: find.byKey(const Key('seat-3')), matching: find.text('Aus')));
    await t.pump();
    await t.tap(find.descendant(of: find.byKey(const Key('seat-1')), matching: find.text('Mensch')));
    await t.pump();
    await t.tap(find.byKey(const Key('new-ludo-ok')));
    await t.pumpAndSettle();
    expect(find.byKey(const Key('ludo-name-label-3')), findsNothing);
    expect(find.byKey(const Key('ludo-name-label-1')), findsOneWidget);
    await t.tap(find.byKey(const Key('ludo-menu')));
    await t.pumpAndSettle();
    await t.tap(find.text('Regeln'));
    await t.pumpAndSettle();
    expect(find.byKey(const Key('rules-sheet')), findsOneWidget);
  });

  testWidgets('Spiele-Auswahl zeigt Ludo', (t) async {
    tester(t);
    await t.pumpWidget(const MaterialApp(home: GamesPage()));
    expect(find.byKey(const Key('game-ludo')), findsOneWidget);
  });
}
