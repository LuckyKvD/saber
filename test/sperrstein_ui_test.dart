import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/data/flavor_config.dart';
import 'package:saber/data/games/saved_games.dart';
import 'package:saber/data/games/sperrstein.dart';
import 'package:saber/data/prefs.dart';
import 'package:saber/pages/games/sperrstein_page.dart';

void tester(WidgetTester t) {
  t.view.physicalSize = const Size(412 * 3, 2400);
  t.view.devicePixelRatio = 3;
  addTearDown(t.view.reset);
}

int at(int x, int y) => sperrBoard.at(x, y);

SperrsteinPage page() => const SperrsteinPage(seed: 3, aiDelay: Duration.zero, rollTime: Duration.zero);

/// Leeres Brett ohne Sperrsteine, Sitz [turn] am Zug.
Sperrstein game(List<int> seats, int turn) {
  final g = Sperrstein(seats, seed: 1, names: ['Anna', 'Ben', 'Cora', 'Dirk']);
  g.barriers.clear();
  g.turn = turn;
  return g;
}

void saveGame(Sperrstein g, List<bool> human, {String mode = 'normal'}) {
  SavedGames.upsert(SavedGame(id: 's1', game: 'sperrstein', name: 'Test', mode: mode, extra: {'g': g.toJson(), 'h': human}));
}

Map<String, dynamic> savedState() => Map<String, dynamic>.from(SavedGames.last('sperrstein')!.extra!['g'] as Map);

void main() {
  setUpAll(FlavorConfig.setupFromEnvironment);
  setUp(() => stows.savedGames.value = '');

  testWidgets('Sperrstein: ohne Spielstand fragt der Startdialog zuerst, nichts läuft von selbst', (t) async {
    tester(t);
    await t.pumpWidget(MaterialApp(home: page()));
    await t.pumpAndSettle();
    expect(find.byKey(const Key('new-sperr-dialog')), findsOneWidget);
    expect(SavedGames.last('sperrstein'), isNull, reason: 'vor dem Start wird nichts gespeichert');
    await t.tap(find.byKey(const Key('new-sperr-ok')));
    await t.pumpAndSettle();
    expect(find.byKey(const Key('new-sperr-dialog')), findsNothing);
    expect(find.byKey(const Key('sperr-status')), findsOneWidget);
    expect(find.byKey(const Key('sperr-piece-0-0')), findsOneWidget);
    expect(find.byKey(const Key('sperr-piece-3-3')), findsOneWidget);
  });

  testWidgets('Sperrstein: Abbrechen im Startdialog verlässt die Seite ohne Spielstand', (t) async {
    tester(t);
    await t.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (c) => Scaffold(body: TextButton(onPressed: () => Navigator.push(c, MaterialPageRoute<void>(builder: (_) => page())), child: const Text('auf'))),
        ),
      ),
    );
    await t.tap(find.text('auf'));
    await t.pumpAndSettle();
    expect(find.byKey(const Key('new-sperr-dialog')), findsOneWidget);
    await t.tap(find.text('Abbrechen'));
    await t.pumpAndSettle();
    expect(find.byKey(const Key('sperr-status')), findsNothing);
    expect(find.text('auf'), findsOneWidget);
    expect(SavedGames.last('sperrstein'), isNull);
  });

  testWidgets('Sperrstein: nach einer beendeten Partie wird die unterbrochene aus der Liste wieder geöffnet', (t) async {
    tester(t);
    final open = game([0, 1], 1);
    SavedGames.upsert(SavedGame(id: 'offen', game: 'sperrstein', name: 'Familie', mode: 'normal', extra: {'g': open.toJson(), 'h': [true, true, false, false]}));
    SavedGames.upsert(SavedGame(id: 'fertig', game: 'sperrstein', name: 'Allein', result: 'Anna gewinnt', extra: {'g': game([0, 1], 0).toJson(), 'h': [true, false, false, false]}));
    await t.pumpWidget(MaterialApp(home: page()));
    await t.pumpAndSettle();
    expect(find.byKey(const Key('new-sperr-dialog')), findsNothing);
    expect(find.text('Ben: Tippe auf den Würfel.'), findsOneWidget);
  });

  testWidgets('Sperrstein: Spielstand wird ohne Dialog fortgesetzt', (t) async {
    tester(t);
    saveGame(game([0, 1], 0), [true, false, false, false]);
    await t.pumpWidget(MaterialApp(home: page()));
    await t.pumpAndSettle();
    expect(find.byKey(const Key('new-sperr-dialog')), findsNothing);
    expect(find.byKey(const Key('sperr-piece-0-0')), findsOneWidget);
  });

  testWidgets('Sperrstein: neues Spiel zeigt alle vier Farben mit Figuren im Haus', (t) async {
    tester(t);
    await t.pumpWidget(MaterialApp(home: page()));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('new-sperr-ok')));
    await t.pumpAndSettle();
    expect(find.byKey(const Key('sperr-status')), findsOneWidget);
    expect(find.byKey(const Key('sperr-piece-0-0')), findsOneWidget);
    expect(find.byKey(const Key('sperr-piece-3-3')), findsOneWidget);
    expect(find.byKey(const Key('sperr-die')), findsOneWidget);
    expect(find.byKey(const Key('sperr-rotation')), findsNothing, reason: 'allein dreht sich nichts');
  });

  testWidgets('Sperrstein: Figur ziehen wird gemerkt', (t) async {
    tester(t);
    final g = game([0, 1], 0);
    g.pos[0][0] = at(4, 0);
    g.rollDie(force: 2);
    saveGame(g, [true, false, false, false]);
    await t.pumpWidget(MaterialApp(home: page()));
    await t.pumpAndSettle();
    expect(find.text('Anna: Tippe eine leuchtende Figur an.'), findsOneWidget);
    await t.tap(find.byKey(const Key('sperr-piece-0-0')));
    await t.pump();
    expect(find.text('Anna: Tippe ein Zielfeld an.'), findsOneWidget);
    await t.tap(find.byKey(Key('sperr-target-${at(2, 0)}')));
    final saved = Sperrstein.fromJson(savedState())!;
    expect(saved.pos[0][0], at(2, 0));
    await t.pumpAndSettle();
  });

  testWidgets('Sperrstein: Sperrstein nehmen und neu setzen', (t) async {
    tester(t);
    final g = game([0, 1], 0);
    g.pos[0][0] = at(4, 0);
    g.barriers.add(at(5, 0));
    g.rollDie(force: 1);
    saveGame(g, [true, false, false, false]);
    await t.pumpWidget(MaterialApp(home: page()));
    await t.pumpAndSettle();
    expect(find.byKey(Key('sperr-stone-${at(5, 0)}')), findsOneWidget);
    await t.tap(find.byKey(const Key('sperr-piece-0-0')));
    await t.pump();
    await t.tap(find.byKey(Key('sperr-target-${at(5, 0)}')));
    await t.pump();
    expect(find.text('Anna: Setze den Sperrstein auf ein freies Feld.'), findsOneWidget);
    expect(find.byKey(Key('sperr-stone-${at(5, 0)}')), findsNothing);
    expect(find.byKey(Key('sperr-spot-${at(5, 0)}')), findsNothing, reason: 'dort steht die Figur');
    await t.tap(find.byKey(Key('sperr-spot-${at(3, 2)}')));
    final saved = Sperrstein.fromJson(savedState())!;
    expect(saved.barriers, {at(3, 2)});
    expect(saved.placing, isFalse);
    await t.pumpAndSettle();
  });

  testWidgets('Sperrstein: am Tisch dreht sich das Brett zum Spieler am Zug', (t) async {
    tester(t);
    final g = game([0, 1, 2], 1);
    saveGame(g, [true, true, true, false], mode: 'table');
    await t.pumpWidget(MaterialApp(home: page()));
    await t.pumpAndSettle();
    expect(t.widget<AnimatedRotation>(find.byKey(const Key('sperr-rotation'))).turns, 0.25);
    expect(find.text('Ben: Tippe auf den Würfel.'), findsOneWidget);
    // Der Würfel lässt sich auch im gedrehten Brett antippen.
    await t.tap(find.byKey(const Key('sperr-die')));
    await t.pumpAndSettle();
    final s = savedState();
    expect(s['r'] != null || s['t'] != 1, isTrue);
  });

  testWidgets('Sperrstein: dritter Mensch sitzt auf der anderen Seite, kürzester Drehweg', (t) async {
    tester(t);
    final g = game([0, 1, 2], 2);
    saveGame(g, [true, true, true, false], mode: 'table');
    await t.pumpWidget(MaterialApp(home: page()));
    await t.pumpAndSettle();
    expect(t.widget<AnimatedRotation>(find.byKey(const Key('sperr-rotation'))).turns, -0.25);
  });

  testWidgets('Sperrstein: zu zweit am Tisch sitzen sie gegenüber', (t) async {
    tester(t);
    final g = game([0, 2], 2);
    saveGame(g, [true, false, true, false], mode: 'table');
    await t.pumpWidget(MaterialApp(home: page()));
    await t.pumpAndSettle();
    expect(t.widget<AnimatedRotation>(find.byKey(const Key('sperr-rotation'))).turns, 0.5);
  });

  testWidgets('Sperrstein: ohne Tisch-Schalter bleibt das Brett fest', (t) async {
    tester(t);
    final g = game([0, 1], 1);
    saveGame(g, [true, true, false, false]);
    await t.pumpWidget(MaterialApp(home: page()));
    await t.pumpAndSettle();
    expect(find.byKey(const Key('sperr-rotation')), findsNothing);
    expect(find.text('Ben: Tippe auf den Würfel.'), findsOneWidget);
  });

  testWidgets('Sperrstein: Neues Spiel mit drei Sitzen und Regeln im Menü', (t) async {
    tester(t);
    saveGame(game([0, 1, 2, 3], 0), [true, false, false, false]);
    await t.pumpWidget(MaterialApp(home: page()));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('sperr-menu')));
    await t.pumpAndSettle();
    await t.tap(find.text('Neues Spiel …'));
    await t.pumpAndSettle();
    await t.tap(find.descendant(of: find.byKey(const Key('sperr-seat-3')), matching: find.text('Aus')));
    await t.pump();
    await t.tap(find.descendant(of: find.byKey(const Key('sperr-seat-1')), matching: find.text('Mensch')));
    await t.pump();
    await t.tap(find.byKey(const Key('new-sperr-ok')));
    await t.pumpAndSettle();
    expect(find.byKey(const Key('sperr-name-label-3')), findsNothing);
    expect(find.byKey(const Key('sperr-name-label-1')), findsOneWidget);
    await t.tap(find.byKey(const Key('sperr-menu')));
    await t.pumpAndSettle();
    await t.tap(find.text('Regeln'));
    await t.pumpAndSettle();
    expect(find.byKey(const Key('rules-sheet')), findsOneWidget);
  });
}
