import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/data/flavor_config.dart';
import 'package:saber/data/games/game_stats.dart';
import 'package:saber/data/games/pyrojet.dart';
import 'package:saber/data/prefs.dart';
import 'package:saber/pages/games/pyrojet_page.dart';

/// Lässt das Schiff durch den freien Raum fliegen, bis [seconds] vorbei sind oder es abstürzt.
void run(PyGame g, double seconds, {PyInput? inp}) {
  final i = inp ?? PyInput();
  for (var t = 0.0; t < seconds; t += 1 / 60) {
    g.step(1 / 60, i);
  }
}

void main() {
  setUpAll(FlavorConfig.setupFromEnvironment);

  group('Spielkern', () {
    test('Gelände: jede Spalte lässt genug Flugraum', () {
      final g = PyGame();
      for (var c = 0; c < g.totalCols; c++) {
        final room = PyConst.h - PyConst.hud - g.floorAt(c) - g.ceilAt(c);
        expect(room, greaterThanOrEqualTo(60), reason: 'Spalte $c');
      }
    });

    test('Das Bild scrollt von allein, auch ohne Eingabe', () {
      final g = PyGame()..start();
      g.shipY = 60;
      run(g, 1);
      expect(g.scroll, closeTo(PyConst.scrollSpeed, 1.5));
    });

    test('Treibstoff sinkt; ohne Treibstoff stürzt das Schiff ab und ein Leben ist weg', () {
      final g = PyGame()..start();
      g.shipY = 40;
      run(g, 2);
      expect(g.fuel, lessThan(100));
      g.fuel = 0;
      run(g, 4);
      expect(g.lives, 2);
      expect(g.phase, anyOf(PyPhase.dying, PyPhase.playing));
    });

    test('Laser: eine Taste, ein Schuss; Flanke nötig', () {
      final g = PyGame(classic: false)..start();
      g.shipY = 60;
      final i = PyInput()..fire = true;
      run(g, 0.5, inp: i);
      expect(g.takeEvents().where((e) => e == 'shoot').length, 1);
      i.fire = false;
      g.step(1 / 60, i);
      i.fire = true;
      g.step(1 / 60, i);
      expect(g.takeEvents().where((e) => e == 'shoot').length, 1);
    });

    test('Klassisch: eine Taste feuert Laser und wirft eine Bombe; höchstens zwei Bomben', () {
      final g = PyGame()..start();
      g.shipY = 40;
      final i = PyInput();
      g.step(1 / 60, i..fire = true);
      expect(g.shots.length, 1);
      expect(g.bombs.length, 1);
      for (var n = 0; n < 4; n++) {
        g.step(1 / 60, i..fire = false);
        g.step(1 / 60, i..fire = true);
      }
      expect(g.bombs.length, lessThanOrEqualTo(PyConst.maxBombs));
    });

    test('Modern: Taste B wirft nur die Bombe', () {
      final g = PyGame(classic: false)..start();
      g.shipY = 40;
      g.step(1 / 60, PyInput()..bomb = true);
      expect(g.bombs.length, 1);
      expect(g.shots, isEmpty);
    });

    test('Bomben fallen auf einer Parabel nach unten', () {
      final g = PyGame()..start();
      g.shipY = 40;
      g.step(1 / 60, PyInput()..fire = true);
      final b = g.bombs.first;
      final y0 = b.y;
      run(g, 0.3);
      final d1 = b.y - y0;
      final y1 = b.y;
      run(g, 0.3);
      expect(b.y - y1, greaterThan(d1));
    });

    test('Ein Ziel unter dem Laser fällt, gibt Punkte; Treibstofftank füllt auf', () {
      final g = PyGame()..start();
      final t = g.targets.firstWhere((t) => t.kind == PyTargetKind.fuel);
      g.scroll = t.x - 200;
      g.fuel = 10;
      g.shipX = 20;
      final c = ((g.scroll + t.x - g.scroll) / PyConst.col).floor();
      g.shipY = g.groundY(c) - t.height / 2 - 3;
      // Der Schuss fliegt flach und trifft das Ziel in Zielhöhe.
      g.shots.add(PyShot(t.x - g.scroll - 2, g.groundY(c) - t.height / 2));
      g.step(1 / 60, PyInput());
      expect(t.alive, isFalse);
      expect(g.score, 150);
      expect(g.fuel, greaterThan(30));
    });

    test('Absturz am Boden: Leben weg, nach der Pause weiter am Abschnittsanfang', () {
      final g = PyGame()..start();
      g.shipY = 190;
      g.step(1 / 60, PyInput());
      expect(g.phase, PyPhase.dying);
      expect(g.lives, 2);
      run(g, 1.5);
      expect(g.phase, PyPhase.playing);
      expect(g.fuel, closeTo(100, 3));
    });

    test('Ohne Leben: Ende, Rekord bleibt', () {
      final g = PyGame()..start();
      g.lives = 1;
      g.score = 1234;
      g.best = 1234;
      g.shipY = 190;
      g.step(1 / 60, PyInput());
      run(g, 1.5);
      expect(g.phase, PyPhase.over);
      g.reset();
      expect(g.score, 0);
      expect(g.best, 1234);
      expect(g.lives, 3);
    });

    test('Extraleben ab 10 000 Punkten', () {
      final g = PyGame()..start();
      final t = g.targets.firstWhere((t) => t.kind == PyTargetKind.base);
      g.score = 9500;
      g.scroll = t.x - 150;
      final c = (t.x / PyConst.col).floor();
      g.shots.add(PyShot(t.x - g.scroll + 2, g.groundY(c) - 5));
      g.step(1 / 60, PyInput());
      expect(g.lives, 4);
      expect(g.basesDown, 1);
    });

    test('Nach dem Ende der Karte beginnt die nächste Runde', () {
      final g = PyGame()..start();
      g.shipY = 40;
      g.scroll = g.levelLength - 0.1;
      g.step(1 / 60, PyInput());
      expect(g.round, 1);
      expect(g.burn, greaterThan(2.6));
    });
  });

  test('Bestenliste: Pyrojet-Werte bleiben im JSON erhalten', () {
    final s = GameStats()..pyroDone(score: 4200, section: 2, bases: 1);
    final back = GameStats.parse(s.toJson());
    expect(back.pyro.bestScore, 4200);
    expect(back.pyro.bestSection, 3);
    expect(back.pyro.bases, 1);
    back.pyroDone(score: 100, section: 0, bases: 0);
    expect(back.pyro.bestScore, 4200);
  });

  testWidgets('Seite: Start per Tippen, Tasten sichtbar, Pause', (tester) async {
    stows.gameStats.value = '';
    tester.view.physicalSize = const Size(412, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(const MaterialApp(home: PyrojetPage()));
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('PYROJET'), findsOneWidget);
    expect(find.byKey(const Key('pyro-fire')), findsOneWidget);
    await tester.tap(find.byKey(const Key('pyro-field')));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('PYROJET'), findsNothing);
    await tester.tap(find.byKey(const Key('pyro-pause')));
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('PAUSE'), findsOneWidget);
    expect(GameStats.parse(stows.gameStats.value).pyro.played, 1);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('Seite im Querformat baut ohne Überlauf', (tester) async {
    tester.view.physicalSize = const Size(900, 412);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(const MaterialApp(home: PyrojetPage()));
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.byKey(const Key('pyro-field')), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });
}
