import 'dart:math';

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

/// Setzt das Bild an eine Stelle und das Schiff in die Mitte des freien Raums.
void place(PyGame g, double scroll) {
  g.scroll = scroll;
  var top = 0.0;
  var bottom = PyConst.h;
  final c0 = (scroll / PyConst.col).floor();
  for (var c = c0; c < c0 + 14; c++) {
    if (g.ceilingY(c) > top) top = g.ceilingY(c);
    if (g.groundY(c) < bottom) bottom = g.groundY(c);
  }
  g.shipX = 40;
  g.shipY = (top + bottom) / 2 - PyConst.shipH / 2;
}

void main() {
  setUpAll(FlavorConfig.setupFromEnvironment);

  group('Spielkern', () {
    test('Gelände: jede Spalte lässt genug Flugraum', () {
      final g = PyGame();
      for (var c = 0; c < g.totalCols; c++) {
        final room = PyConst.h - PyConst.hud - g.floorAt(c) - g.ceilAt(c);
        expect(room, greaterThanOrEqualTo(PyConst.minRoom[c ~/ PyConst.sectionCols]), reason: 'Spalte $c');
      }
    });

    test('Tanks stehen auf jeder Stufe dicht genug, damit der Treibstoff reicht', () {
      for (final d in PyDifficulty.values) {
        final g = PyGame(difficulty: d);
        final xs = [for (final t in g.targets) if (t.kind == PyTargetKind.fuel) t.x]..sort();
        expect(xs.length, greaterThan(20), reason: d.label);
        var prev = 0.0;
        for (final x in xs) {
          // Verbrauch auf der Strecke zum nächsten Tank, mit Tempo und Verbrauch an dieser Stelle.
          g.scroll = prev;
          final used = (x - prev) / g.speed * g.burn;
          expect(used, lessThan(60), reason: '${d.label}: Tank bei $x');
          prev = x;
        }
      }
    });

    test('Höhere Stufen: mehr Gegner, weniger Tanks, schneller', () {
      final games = [for (final d in PyDifficulty.values) PyGame(difficulty: d)];
      int tanks(PyGame g) => g.targets.where((t) => t.kind == PyTargetKind.fuel).length;
      for (var i = 1; i < games.length; i++) {
        expect(games[i].plannedEnemies, greaterThan(games[i - 1].plannedEnemies));
        expect(games[i].speed, greaterThan(games[i - 1].speed));
      }
      expect(tanks(games.last), lessThan(tanks(games.first)));
    });

    test('Das Spiel wird von Abschnitt zu Abschnitt schneller', () {
      final g = PyGame();
      var last = 0.0;
      for (var s = 0; s < PyConst.sections; s++) {
        g.scroll = s * PyConst.sectionCols * PyConst.col + 10.0;
        expect(g.section, s);
        expect(g.speed, greaterThan(last));
        last = g.speed;
      }
      expect(last, greaterThan(PyConst.scrollSpeed * 1.4));
    });

    test('Zwölf Abschnitte mit Namen', () {
      expect(PyConst.sections, 12);
      expect(PyConst.sectionNames.length, 12);
      expect(PyConst.minRoom.length, 12);
      final g = PyGame();
      g.scroll = 3 * PyConst.sectionCols * PyConst.col + 10.0;
      expect(g.sectionName, 'Hochhäuser');
    });

    test('Hochhaus-Abschnitt: oben wird es eng, in den Lücken stehen Ziele', () {
      final g = PyGame();
      var tight = 0;
      final start = 3 * PyConst.sectionCols;
      for (var c = start; c < start + PyConst.sectionCols; c++) {
        if (PyConst.h - PyConst.hud - g.floorAt(c) - g.ceilAt(c) < 60) tight++;
      }
      expect(tight, greaterThan(30));
      final inCity = g.targets.where((t) => t.x ~/ PyConst.col >= start && t.x ~/ PyConst.col < start + PyConst.sectionCols);
      expect(inCity, isNotEmpty);
      for (final t in inCity) {
        // Ziele stehen in den niedrigen Lücken, nicht auf den Türmen.
        expect(g.floorAt(t.x ~/ PyConst.col), lessThan(60));
      }
    });

    test('Jedes Ziel steht auf ebenem Boden', () {
      final g = PyGame();
      for (final t in g.targets) {
        final c = (t.x / PyConst.col).floor();
        final w = (t.width / PyConst.col).ceil();
        for (var k = 1; k < w; k++) {
          expect(g.floorAt(c + k), g.floorAt(c), reason: 'Ziel bei Spalte $c');
        }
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

    test('UFO-Welle erscheint am rechten Rand, UFOs lassen sich abschießen', () {
      final g = PyGame()..start();
      place(g, 1500);
      g.fuel = 100;
      g.step(1 / 60, PyInput());
      expect(g.takeEvents(), contains('ufo'));
      expect(g.enemies.where((e) => e.kind == PyEnemyKind.ufo), isNotEmpty);
      final e = PyEnemy(PyEnemyKind.ufo, 200, 100, 0);
      g.enemies.add(e);
      final before = g.score;
      // Das UFO schwingt; die Höhe nach dem nächsten Schritt ist berechenbar.
      final y = (100 + 26 * sin(2.6 / 60 + 200 / 40)).clamp(PyConst.hud + 8, PyConst.h - 40);
      g.shots.add(PyShot(205, y + 4));
      g.step(1 / 60, PyInput());
      expect(e.alive, isFalse);
      expect(g.score, before + 100);
    });

    test('Feuerball lässt sich abschießen und tötet bei Berührung', () {
      final g = PyGame()..start();
      place(g, 1000);
      final f = PyEnemy(PyEnemyKind.fireball, 200, g.shipY, 0);
      g.enemies.add(f);
      final before = g.score;
      g.shots.add(PyShot(205, g.shipY + 3));
      g.step(1 / 60, PyInput());
      expect(f.alive, isFalse);
      expect(g.score, before + 50);
      expect(g.takeEvents(), contains('bang'));
      g.enemies.add(PyEnemy(PyEnemyKind.fireball, g.shipX + 5, g.shipY, 0));
      g.step(1 / 60, PyInput());
      expect(g.phase, PyPhase.dying);
    });

    test('Meteor hält drei Treffer aus', () {
      final g = PyGame()..start();
      place(g, 1000);
      final m = PyEnemy(PyEnemyKind.meteor, 200, g.shipY - 6, 0);
      g.enemies.add(m);
      for (var i = 0; i < 3; i++) {
        expect(m.alive, isTrue, reason: 'Treffer $i');
        g.shots.add(PyShot(205, m.y + 12));
        g.step(1 / 60, PyInput());
      }
      expect(m.alive, isFalse);
      expect(g.score, 200);
    });

    test('Jäger verfolgt das Schiff in der Höhe', () {
      final g = PyGame()..start();
      place(g, 1000);
      g.shipY = 120;
      final h = PyEnemy(PyEnemyKind.hunter, 300, 40, -20);
      g.enemies.add(h);
      final y0 = h.y;
      g.fuel = 100;
      for (var i = 0; i < 30; i++) {
        g.shipY = 120;
        g.step(1 / 60, PyInput());
      }
      expect(h.y, greaterThan(y0 + 10));
    });

    test('Räuber schießt gezielt auf das Schiff', () {
      final g = PyGame()..start();
      place(g, 1000);
      final r = PyEnemy(PyEnemyKind.raider, 280, 60, 0);
      g.enemies.add(r);
      var shot = false;
      for (var i = 0; i < 150 && !shot; i++) {
        g.phase = PyPhase.playing;
        g.fuel = 100;
        g.shipY = 100;
        g.enemies.removeWhere((e) => e != r);
        g.step(1 / 60, PyInput());
        shot = g.enemyShots.isNotEmpty || g.events.contains('eshot');
      }
      expect(shot, isTrue);
    });

    test('Geschütz schießt, ist abschießbar und gibt 200 Punkte', () {
      final g = PyGame()..start();
      final t = g.targets.firstWhere((t) => t.kind == PyTargetKind.turret);
      g.scroll = t.x - 200;
      g.shipX = 20;
      g.shipY = 60;
      final c = (t.x / PyConst.col).floor();
      var fired = false;
      for (var i = 0; i < 200 && !fired; i++) {
        g.phase = PyPhase.playing;
        g.fuel = 100;
        g.shipY = 60;
        g.scroll = t.x - 200;
        g.step(1 / 60, PyInput());
        fired = g.events.contains('eshot');
      }
      expect(fired, isTrue);
      g.takeEvents();
      g.phase = PyPhase.playing;
      g.scroll = t.x - 200;
      g.enemyShots.clear();
      g.enemies.clear();
      g.shots.add(PyShot(t.x - g.scroll + 3, g.groundY(c) - 5));
      final before = g.score;
      g.step(1 / 60, PyInput());
      expect(t.alive, isFalse);
      expect(g.score, before + 200);
    });

    test('Flammenauslass brennt zeitweise und ist unzerstörbar', () {
      final g = PyGame()..start();
      final t = g.targets.firstWhere((t) => t.kind == PyTargetKind.vent);
      expect(t.shootable, isFalse);
      final c = (t.x / PyConst.col).floor();
      g.scroll = t.x - 55;
      g.shipX = 50;
      g.shots.add(PyShot(t.x - g.scroll + 3, g.groundY(c) - 3));
      g.step(1 / 60, PyInput());
      expect(t.alive, isTrue);
      var died = false;
      for (var i = 0; i < 260 && !died; i++) {
        g.fuel = 100;
        g.shipY = g.groundY(c) - 22;
        g.scroll = t.x - 55;
        g.enemies.clear();
        g.enemyShots.clear();
        g.step(1 / 60, PyInput());
        died = g.phase == PyPhase.dying;
      }
      expect(died, isTrue);
    });

    test('Sieg über die Festung-Basis, Weiterspielen mit Punktestand in schnellerer Runde', () {
      final g = PyGame()..start();
      final t = g.targets.firstWhere((t) => t.kind == PyTargetKind.base);
      g.scroll = t.x - 150;
      g.score = 1000;
      final c = (t.x / PyConst.col).floor();
      g.shots.add(PyShot(t.x - g.scroll + 2, g.groundY(c) - 5));
      final speed0 = g.speed;
      g.step(1 / 60, PyInput());
      expect(g.phase, PyPhase.won);
      expect(g.takeEvents(), contains('won'));
      expect(g.score, 1000 + 800 + 500 * 3);
      final score = g.score;
      g.continueRun();
      expect(g.phase, PyPhase.playing);
      expect(g.round, 1);
      expect(g.score, score);
      expect(g.lives, 3);
      expect(g.scroll, 0);
      expect(g.targets.every((t) => t.alive), isTrue);
      expect(g.speed, greaterThan(speed0));
    });

    test('Nach dem Sieg ist weiterspielen nur dann möglich, wenn gewonnen wurde', () {
      final g = PyGame()..start();
      g.continueRun();
      expect(g.round, 0);
    });

    test('Feuerbälle erscheinen im Meteorfeld und melden sich', () {
      final g = PyGame()..start();
      place(g, 2 * PyConst.sectionCols * PyConst.col + 100.0);
      g.step(1 / 60, PyInput());
      expect(g.takeEvents(), contains('fireball'));
    });

    test('Manche Raketen starten, wenn das Schiff nah kommt', () {
      final g = PyGame()..start();
      final t = g.targets.firstWhere((t) => t.kind == PyTargetKind.rocket && t.mobile);
      place(g, t.x - g.shipX - 90);
      g.step(1 / 60, PyInput());
      expect(t.launched, isTrue);
      final before = t.rise;
      run(g, 0.5);
      expect(t.rise, greaterThan(before));
    });

    test('Treibstofftank meldet eigene Explosion, Warnton bei wenig Treibstoff', () {
      final g = PyGame()..start();
      place(g, 800);
      g.fuel = 20;
      g.step(1 / 60, PyInput());
      expect(g.takeEvents(), contains('low'));
      final t = g.targets.firstWhere((t) => t.kind == PyTargetKind.fuel);
      g.scroll = t.x - 200;
      final c = (t.x / PyConst.col).floor();
      g.shots.add(PyShot(t.x - g.scroll + 3, g.groundY(c) - 5));
      g.step(1 / 60, PyInput());
      final ev = g.takeEvents();
      expect(ev, contains('fuelbang'));
      expect(ev, isNot(contains('bang')));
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

  test('Alle Pixelbilder haben in jeder Zeile gleich viele Zeichen', () {
    const all = {
      'ship': pyShip,
      'rocket': pyRocket,
      'fuel': pyFuel,
      'secret': pySecret,
      'base': pyBase,
      'turret': pyTurret,
      'vent': pyVent,
      'ufo': pyUfo,
      'raider': pyRaider,
      'hunter': pyHunter,
      'fire': pyFire,
      'meteor': pyMeteor,
      'mine': pyMine,
    };
    all.forEach((name, s) {
      final w = s.rows.first.length;
      for (final r in s.rows) {
        expect(r.length, w, reason: name);
        for (final ch in r.split('')) {
          if (ch != ' ') expect(s.colors.containsKey(ch), isTrue, reason: '$name: Farbe für "$ch"');
        }
      }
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

  testWidgets('Seite: Schwierigkeit wählen und HD-Darstellung zeichnet ohne Fehler', (tester) async {
    stows.gameStats.value = '';
    stows.pyroDiff.value = 1;
    stows.pyroHd.value = true;
    addTearDown(() {
      stows.pyroHd.value = false;
      stows.pyroDiff.value = 1;
    });
    tester.view.physicalSize = const Size(412, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(const MaterialApp(home: PyrojetPage()));
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.byKey(const Key('pyro-diff')), findsOneWidget);
    await tester.tap(find.byKey(const Key('pyro-diff-3')));
    await tester.pump(const Duration(milliseconds: 100));
    expect(stows.pyroDiff.value, 3);
    await tester.tap(find.byKey(const Key('pyro-field')));
    await tester.pump(const Duration(milliseconds: 600));
    await tester.pump(const Duration(milliseconds: 600));
    expect(find.byKey(const Key('pyro-diff')), findsNothing);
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
