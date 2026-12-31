import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/data/flavor_config.dart';
import 'package:saber/data/games/tiefenlicht/tl_config.dart';
import 'package:saber/data/games/tiefenlicht/tl_game.dart';
import 'package:saber/data/games/tiefenlicht/tl_level.dart';
import 'package:saber/data/games/tiefenlicht/tl_rumble.dart';
import 'package:saber/pages/games/tiefenlicht/tl_page.dart';

TlLevel moss() => TlLevel.parse('Moosgrotte', File('assets/tiefenlicht/level1.txt').readAsStringSync());

/// Ein leerer Raum zum Prüfen der Physik.
TlLevel room() => TlLevel.parse('Raum', [
  '#' * 30,
  for (var y = 0; y < 18; y++) y == 2 ? '#..S${'.' * 25}#' : (y == 17 ? '#${'.' * 8}K${'.' * 10}T${'.' * 6}X.#' : '#${'.' * 28}#'),
  '#' * 30,
].join('\n'));

void fly(TlGame g, double seconds, {double x = 0, double y = 0}) {
  final input = TlInput()
    ..x = x
    ..y = y;
  for (var t = 0.0; t < seconds; t += TlConfig.step) {
    g.step(input);
  }
}

void main() {
  setUpAll(FlavorConfig.setupFromEnvironment);

  test('Alle Orte der Karte sind durch breite Gänge erreichbar, Ladepunkte liegen nah', () {
    final level = moss();
    final seen = level.reachable();
    (int, int) tile(TlPoint p) => ((p.x / TlConfig.tile).floor(), (p.y / TlConfig.tile).floor());
    expect(level.towers, hasLength(3));
    expect(level.cores, hasLength(3));
    for (final p in [level.start, level.exit, ...level.towers, ...level.cores, ...level.springs, ...level.secrets]) {
      expect(seen, contains(tile(p)), reason: 'nicht erreichbar: ${tile(p)}');
    }
    for (final p in [level.start, ...level.towers, ...level.cores]) {
      expect(level.solidAt(p.x, p.y), isFalse);
    }
    expect(level.cols * TlConfig.tile, greaterThan(TlConfig.viewHeight * 3));
  });

  test('Ohne Schub sinkt die Motte sanft, mit Stick fliegt sie stufenlos', () {
    final g = TlGame(room());
    final y = g.y, x = g.x;
    fly(g, 0.5);
    expect(g.y, greaterThan(y));
    expect(g.vy, lessThan(TlConfig.softImpact));
    g.reset();
    fly(g, 0.5, x: 0.4);
    final slow = g.x - x;
    g.reset();
    fly(g, 0.5, x: 1);
    expect(g.x - x, greaterThan(slow * 1.5));
  });

  test('Weiches Aufsetzen kostet nichts, ein harter Treffer schon', () {
    final g = TlGame(room());
    fly(g, 12);
    expect(g.hull, 100);
    expect(g.wallTouches, 0);
    g.reset();
    fly(g, 3, x: 1);
    expect(g.hull, lessThan(100));
    expect(g.takeEvents(), anyOf(contains('wall'), contains('hit')));
  });

  test('Glutkern greifen, am Seil halten und am Turm abliefern', () {
    final g = TlGame(room());
    final core = g.cores.single;
    g
      ..x = core.x
      ..y = core.y - 50
      ..winch();
    expect(g.carried, same(core));
    fly(g, 1, y: -0.6);
    final d = (Offset(g.x, g.y) - Offset(core.x, core.y)).distance;
    expect(d, lessThanOrEqualTo(g.rope + 3));
    final tower = g.level.towers.single;
    core
      ..x = tower.x
      ..y = tower.y;
    g
      ..x = tower.x
      ..y = tower.y - 40;
    g.step(TlInput());
    expect(g.lit, {0});
    expect(g.carried, isNull);
    g
      ..x = g.level.exit.x
      ..y = g.level.exit.y;
    g.step(TlInput());
    expect(g.phase, TlPhase.won);
    expect(g.score, greaterThan(1000));
  });

  test('Energie sinkt beim Fliegen und lädt an der Startplatte; leer geht es langsam weiter', () {
    final g = TlGame(room())
      ..x = 500
      ..y = 300
      ..energy = 50;
    g.step(TlInput()..x = 1);
    expect(g.energy, lessThan(50));
    g
      ..x = g.level.start.x
      ..y = g.level.start.y;
    fly(g, 1);
    expect(g.energy, greaterThan(70));
    g
      ..x = 500
      ..y = 300
      ..energy = 0;
    fly(g, 0.3, x: 1);
    expect(g.vx, greaterThan(20));
  });

  test('Nach einem Absturz geht es an der Startplatte weiter, der Kern liegt wieder am Fundort', () {
    final g = TlGame(room());
    final core = g.cores.single;
    g
      ..x = core.x
      ..y = core.y - 40
      ..winch()
      ..hull = 1
      ..x = 860
      ..y = 200
      ..vx = 400;
    core
      ..x = 860
      ..y = 230;
    g.step(TlInput()..x = 1);
    for (var i = 0; i < 20 && g.phase == TlPhase.flying; i++) {
      g.step(TlInput()..x = 1);
    }
    expect(g.phase, TlPhase.crashed);
    expect(core.x, core.home.x);
    fly(g, TlConfig.respawnAfter + 0.1);
    expect(g.phase, TlPhase.flying);
    expect(g.hull, 100);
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

  testWidgets('Die Seite startet, zeichnet und pausiert', (t) async {
    await t.pumpWidget(MaterialApp(home: TiefenlichtPage(level: moss())));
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
