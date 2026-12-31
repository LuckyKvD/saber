import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/data/flavor_config.dart';
import 'package:saber/data/games/game_awards.dart';
import 'package:saber/data/games/game_stats.dart';
import 'package:saber/data/games/tiefenlicht/tl_campaign.dart';
import 'package:saber/data/games/tiefenlicht/tl_config.dart';
import 'package:saber/data/games/tiefenlicht/tl_game.dart';
import 'package:saber/data/games/tiefenlicht/tl_level.dart';
import 'package:saber/data/games/tiefenlicht/tl_music.dart';
import 'package:saber/data/games/tiefenlicht/tl_rumble.dart';
import 'package:saber/data/prefs.dart';
import 'package:saber/pages/games/tiefenlicht/tl_page.dart';

TlLevel cave() => TlLevel.parse('Höhlenwerk', File('assets/tiefenlicht/level1.txt').readAsStringSync());

TlLevel map(List<String> rows) => TlLevel.parse('Test', rows.join('\n'));

/// Ein leerer Raum mit Basis links oben.
TlLevel room() => map(['#' * 30, for (var y = 0; y < 16; y++) y == 2 ? '#..S${'.' * 25}#' : '#${'.' * 28}#', '#' * 30]);

void fly(TlGame g, double seconds, {double x = 0, double y = 0, bool fire = false, bool bomb = false}) {
  final input = TlInput()
    ..x = x
    ..y = y
    ..fire = fire
    ..bomb = bomb;
  for (var t = 0.0; t < seconds; t += TlConfig.step) {
    g.step(input);
  }
}

void main() {
  setUpAll(FlavorConfig.setupFromEnvironment);

  test('Alle Orte der Karte sind durch mindestens vier Kacheln breite Gänge erreichbar', () {
    final level = cave();
    final seen = level.reachable();
    (int, int) tile(TlPoint p) => ((p.x / TlConfig.tile).floor(), ((p.y - 1) / TlConfig.tile).floor());
    expect(level.people, hasLength(6));
    expect(level.pads.length, greaterThanOrEqualTo(5));
    expect(level.tanks, isNotEmpty);
    expect(level.mines, isNotEmpty);
    for (final p in [level.plant!, ...level.people, ...level.pads]) {
      expect(seen, contains(tile(p)), reason: 'nicht erreichbar: ${tile(p)}');
    }
    // Kein Geschütz in Reichweite einer Tankstation beim Wiedereinstieg.
    for (final pad in level.pads) {
      for (final t in [...level.turrets, ...level.tanks]) {
        expect((Offset(t.x, t.y) - Offset(pad.x, pad.y)).distance, greaterThan(TlConfig.turretRange));
      }
    }
  });

  test('Ohne Stick schwebt der Hubschrauber; die Flugrichtung bestimmt die Schussrichtung', () {
    final g = TlGame(room())
      ..x = 400
      ..y = 300;
    fly(g, 2);
    expect(g.y, closeTo(300, 0.1));
    fly(g, 0.3, x: -1);
    expect(g.facing, -1);
    fly(g, 0.01, fire: true);
    expect(g.shots.single.vx, lessThan(0));
    fly(g, 0.3, x: 1);
    expect(g.facing, 1);
  });

  test('Fels ist tödlich, auf der Tankstation wird gelandet und getankt', () {
    final g = TlGame(room())
      ..x = 400
      ..y = 300;
    fly(g, 3, y: 1);
    expect(g.phase, isNot(TlPhase.flying));
    expect(g.lives, TlDifficulty.normal.lives - 1);
    final pads = TlGame(map(['#' * 20, '#${'.' * 18}#', '#${'.' * 18}#', '#..S.......P.......#', '#' * 20]));
    final pad = pads.level.pads.last;
    pads
      ..x = pad.x
      ..y = pad.y - 50
      ..fuel = 40;
    for (var i = 0; i < 240 && !pads.landed; i++) {
      pads.step(TlInput()..y = 0.5);
    }
    expect(pads.landed, isTrue);
    fly(pads, 1, y: 0.3);
    expect(pads.phase, TlPhase.flying);
    expect(pads.fuel, greaterThan(60));
    expect(pads.lastPad, pad);
  });

  test('Bomben öffnen Sperren; ein neues Spiel schließt sie wieder', () {
    final level = map(['#' * 12, '#..S.......#', '#..........#', '####====####', '#..........#', '#' * 12]);
    final g = TlGame(level);
    expect(level.solidTile(5, 3), isTrue);
    g
      ..x = 6 * TlConfig.tile
      ..y = 2 * TlConfig.tile;
    fly(g, 1.5, bomb: true);
    expect(level.solidTile(5, 3), isFalse);
    g.reset();
    expect(level.solidTile(5, 3), isTrue);
  });

  test('Langsam darüber rettet, an der Basis abgesetzt; danach Anlage und Flucht', () {
    final g = TlGame(map(['#' * 24, '#${'.' * 22}#', '#${'.' * 22}#', '#..S......M......R.....#', '#' * 24]));
    expect(g.shielded, isTrue);
    final person = g.people.single;
    g
      ..x = person.at.x
      ..y = person.at.y - 30
      ..vx = 400;
    g.step(TlInput());
    expect(g.aboard, 0, reason: 'zu schnell');
    g
      ..x = person.at.x
      ..vx = 0;
    g.step(TlInput());
    expect(g.aboard, 1);
    expect(g.shielded, isFalse);
    final plant = g.level.plant!;
    for (var i = 0; i < 40 && !g.plantDestroyed; i++) {
      g
        ..x = plant.x - 90
        ..y = plant.y
        ..vx = 0
        ..vy = 0
        ..facing = 1;
      fly(g, 0.2, fire: true);
    }
    expect(g.plantDestroyed, isTrue);
    g
      ..x = g.level.start.x
      ..y = g.level.start.y - 20;
    g.step(TlInput());
    expect(g.saved, 1);
    expect(g.phase, TlPhase.won);
  });

  test('Geschütze warnen vor dem Schuss, Minen kosten die halbe Hülle', () {
    final g = TlGame(map(['#' * 20, '#..S${'.' * 15}#', '#${'.' * 9}N${'.' * 8}#', '#${'.' * 18}#', '#........B.........#', '#' * 20]));
    final turret = g.foes.firstWhere((f) => f.kind == TlFoeKind.turret);
    final mine = g.foes.firstWhere((f) => f.kind == TlFoeKind.mine);
    g
      ..x = mine.x
      ..y = mine.y;
    g.step(TlInput());
    expect(g.hull, 100 - TlConfig.mineDamage);
    expect(mine.alive, isFalse);
    var warned = false;
    for (var i = 0; i < 600 && g.enemyShots.isEmpty; i++) {
      g
        ..x = turret.x - 60
        ..y = turret.y - 60
        ..vx = 0
        ..vy = 0;
      g.step(TlInput());
      warned = warned || turret.warn > 0;
    }
    expect(warned, isTrue);
    expect(g.enemyShots, isNotEmpty);
  });

  test('Ohne Treibstoff sackt er ab; ohne Leben ist Schluss', () {
    final g = TlGame(room())
      ..x = 400
      ..y = 200
      ..fuel = 0
      ..lives = 1;
    fly(g, 3);
    expect(g.phase, TlPhase.over);
  });

  test('Power-Ups fallen zufällig, auf Leicht häufiger; Streuschuss schießt dreifach', () {
    int drops(TlDifficulty d) {
      final g = TlGame(map(['#' * 30, '#..S${'.' * 25}#', '#${'.' * 28}#', '#${'N.' * 14}#', '#${'.' * 28}#', '#${'N.' * 14}#', '#${'.' * 28}#', '#' * 30]), difficulty: d, seed: 3);
      for (final mine in [...g.foes]) {
        g
          ..x = mine.x
          ..y = mine.y - 30
          ..vx = 0
          ..vy = 0
          ..shield = 9
          ..shots.clear()
          ..shots.add(TlShot(mine.x, mine.y, 0, 0, 1));
        g.step(TlInput());
      }
      return g.powers.length;
    }

    expect(drops(TlDifficulty.easy), greaterThan(drops(TlDifficulty.hard)));
    final g = TlGame(room())
      ..x = 400
      ..y = 300
      ..spread = 5;
    fly(g, 0.01, fire: true);
    expect(g.shots, hasLength(3));
  });

  test('Freie Kapseln tauchen auf; Schwer hat mehr Gegner und einen stärkeren Endgegner', () {
    final g = TlGame(room(), seed: 1)
      ..x = 300
      ..y = 300;
    fly(g, TlDifficulty.normal.powerEvery * 1.6);
    expect(g.powers, isNotEmpty);
    final easy = TlGame(cave(), difficulty: TlDifficulty.easy), hard = TlGame(cave(), difficulty: TlDifficulty.hard);
    expect(hard.foes.length, greaterThan(easy.foes.length));
    expect(TlDifficulty.hard.bossHits, greaterThan(TlDifficulty.normal.bossHits));
  });

  test('Geisterhubschrauber erscheinen nur tief unten; Schwierigkeit ändert die Leben', () {
    final deep = map(['#' * 20, '#..S${'.' * 15}#', for (var i = 0; i < 30; i++) '#${'.' * 18}#', '#' * 20]);
    final g = TlGame(deep, difficulty: TlDifficulty.hard);
    expect(g.lives, 3);
    fly(g, TlDifficulty.hard.ghostEvery + 1);
    expect(g.foes, isEmpty);
    g
      ..x = 300
      ..y = TlConfig.ghostDepth + 100;
    fly(g, TlDifficulty.hard.ghostEvery + 0.1);
    expect(g.foes.single.kind, TlFoeKind.ghost);
  });

  test('Jedes Spielereignis mit Rüttler hat ein gültiges Muster', () {
    for (final pattern in TlRumble.patterns.values) {
      for (final (ms, low, high, gap) in pattern) {
        expect(ms, inInclusiveRange(10, 2000));
        expect(low, inInclusiveRange(0, 255));
        expect(high, inInclusiveRange(0, 255));
        expect(gap, greaterThanOrEqualTo(0));
      }
    }
  });

  test('Alle acht Karten sind erreichbar, haben ein Ziel und sichere Tankstationen', () {
    (int, int) tile(TlPoint p) => ((p.x / TlConfig.tile).floor(), ((p.y - 1) / TlConfig.tile).floor());
    for (var stage = 0; stage < tlStages.length; stage++) {
      final level = TlLevel.parse(tlStages[stage].name, File(tlAsset(stage)).readAsStringSync());
      final seen = level.reachable();
      expect(level.plant, isNotNull, reason: 'Level ${stage + 1}');
      expect(level.boss, stage == tlStages.length - 1);
      expect(level.people.length, greaterThanOrEqualTo(3));
      expect(level.pads.length, greaterThanOrEqualTo(3));
      for (final p in [level.plant!, ...level.people, ...level.pads]) {
        expect(seen, contains(tile(p)), reason: 'Level ${stage + 1}: ${tile(p)}');
      }
      for (final pad in level.pads) {
        for (final t in [...level.turrets, ...level.tanks]) {
          expect((Offset(t.x, t.y) - Offset(pad.x, pad.y)).distance, greaterThan(TlConfig.turretRange), reason: 'Level ${stage + 1}');
        }
      }
    }
  });

  test('Tropfstein fällt und trifft, Wind trägt, Tore schließen im Takt', () {
    final g = TlGame(map(['#' * 20, '#..S.....T.........#', '#${'.' * 18}#', '#${'.' * 18}#', '#${'.' * 7}.....^..G..#', '#${'.' * 18}#', '#' * 20]));
    final drip = g.drips.single;
    g
      ..x = drip.x
      ..y = drip.y + 70;
    fly(g, 1);
    expect(drip.gone, isTrue);
    expect(g.hull, lessThan(100));
    final wind = TlGame(map(['#' * 12, '#..S.......#', '#.....^....#', '#.....^....#', '#.....^....#', '#..........#', '#' * 12]))
      ..x = 6.5 * TlConfig.tile
      ..y = 4.5 * TlConfig.tile;
    fly(wind, 0.3);
    expect(wind.y, lessThan(4.5 * TlConfig.tile));
    final gate = map(['#' * 12, '#..S.......#', '#.....G....#', '#' * 12]);
    final lift = TlGame(gate);
    expect(gate.solidTile(6, 2), isFalse);
    fly(lift, TlConfig.gateCycle - 1);
    expect(gate.solidTile(6, 2), isTrue);
  });

  test('Der Schlund spuckt erst einzeln, später fünffach', () {
    final level = map(['#' * 24, '#..S${'.' * 19}#', for (var i = 0; i < 6; i++) '#${'.' * 22}#', '#${'.' * 14}K${'.' * 7}#', '#' * 24]);
    expect(level.boss, isTrue);
    final g = TlGame(level);
    expect(g.plantHp, TlDifficulty.normal.bossHits);
    int volley() {
      for (var i = 0; i < 1200; i++) {
        g
          ..x = level.plant!.x - 150
          ..y = level.plant!.y - 90
          ..vx = 0
          ..vy = 0;
        g.step(TlInput());
        if (g.enemyShots.isNotEmpty) break;
      }
      final n = g.enemyShots.length;
      g.enemyShots.clear();
      return n;
    }

    expect(volley(), 1);
    g.plantHp = 5;
    expect(volley(), 5);
  });

  test('Spielstände: vier Plätze, der neueste wird fortgesetzt, Level werden frei', () {
    stows.savedGames.value = '';
    expect(TlSave.latest(), isNull);
    expect(TlSave.unlocked(0), 0);
    const TlSave(stage: 3, score: 1200, diff: 2).write(2);
    final s = TlSave.read(2)!;
    expect((s.stage, s.score, s.diff), (3, 1200, 2));
    expect(TlSave.read(1), isNull);
    expect(TlSave.latest()!.stage, 3);
    expect(TlSave.unlocked(1), 3);
    const TlSave(stage: 0, round: 1).write(0);
    expect(TlSave.unlocked(0), tlStages.length - 1);
    stows.savedGames.value = '';
  });

  test('Die Bestenliste behält je Level das Beste', () {
    final s = GameStats()
      ..tlDone(level: 2, score: 900, seconds: 200, rescued: 3, ghosts: 1, feats: {'noloss'})
      ..tlDone(level: 2, score: 700, seconds: 150, rescued: 3, ghosts: 0);
    final back = GameStats.parse(s.toJson()).tl;
    expect(back.levels[2], (900, 150));
    expect((back.bestLevel, back.rescued, back.ghosts), (2, 6, 1));
    expect(back.feats, {'noloss'});
    expect(GameAwards.fresh(s, {}).map((t) => t.trophy.id), containsAll(['g_tl_first', 'g_tl_clean']));
  });

  test('Die Kanone schießt in Neigungsrichtung und braucht Munition; Depots füllen auf', () {
    final g = TlGame(room())
      ..x = 400
      ..y = 300;
    fly(g, 0.3, x: 1);
    fly(g, 0.01, fire: true);
    expect(g.shots.single.vy, greaterThan(0));
    expect(g.ammo, TlDifficulty.normal.maxAmmo - 1);
    g
      ..ammo = 0
      ..shots.clear();
    fly(g, 0.5, fire: true);
    expect(g.shots, isEmpty);
    final d = TlGame(map(['#' * 20, '#..S${'.' * 15}#', '#${'.' * 18}#', '#${'.' * 18}#', '#${'.' * 18}#', '#${'.' * 18}#', '#${'.' * 18}#', '#${'.' * 18}#', '#${'.' * 12}A${'.' * 5}#', '#' * 20]))..ammo = 3;
    final depot = d.level.depots.single;
    d
      ..x = depot.x
      ..y = depot.y - 20
      ..step(TlInput());
    expect(d.ammo, TlDifficulty.normal.maxAmmo);
  });

  test('Godmode: Fels stößt nur weg, nichts verletzt', () {
    final g = TlGame(room())
      ..god = true
      ..x = 400
      ..y = 300;
    fly(g, 3, x: 1, y: 1);
    fly(g, 3, x: -1);
    expect(g.phase, TlPhase.flying);
    expect(g.hull, 100);
    expect(g.lives, TlDifficulty.normal.lives);
  });

  test('Jede der acht Karten hat Munitionsdepots', () {
    for (var i = 0; i < tlStages.length; i++) {
      expect(TlLevel.parse('k', File(tlAsset(i)).readAsStringSync()).depots, isNotEmpty, reason: 'Level ${i + 1}');
    }
  });

  test('Musik: Titelnummer aus dem Namen, fehlende Plätze werden ersetzt', () {
    expect(TlMusic.numberFrom('Titel 1 Tiefenlicht.mp3'), 1);
    expect(TlMusic.numberFrom('titel_11.m4a'), 11);
    expect(TlMusic.numberFrom('Titel 12.mp3'), isNull);
    expect(TlMusic.numberFrom('Lied 3.mp3'), isNull);
    expect(TlMusic.pick({1, 2, 3}, 2), 2);
    expect(TlMusic.pick({1, 2, 3}, TlMusic.boss), isNotNull);
    expect(TlMusic.pick({}, TlMusic.menu), isNull);
    expect(TlMusic.level(7), 9);
  });

  testWidgets('Die Seite startet, zeichnet und pausiert', (t) async {
    await t.pumpWidget(MaterialApp(home: TiefenlichtPage(level: cave())));
    await t.pump();
    await t.pump(const Duration(milliseconds: 50));
    await t.tap(find.byKey(const Key('tl-start')));
    await t.pump(const Duration(milliseconds: 50));
    await t.pump(const Duration(milliseconds: 50));
    expect(find.byKey(const Key('tl-field')), findsOneWidget);
    await t.tap(find.byKey(const Key('tl-pause')));
    await t.pump(const Duration(milliseconds: 50));
    expect(find.byKey(const Key('tl-resume')), findsOneWidget);
    expect(t.takeException(), isNull);
    await t.pumpWidget(const SizedBox());
  });
}
