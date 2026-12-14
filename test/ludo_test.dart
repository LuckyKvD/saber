import 'package:flutter_test/flutter_test.dart';
import 'package:saber/data/games/ludo.dart';

void main() {
  test('Umlauf: 40 verschiedene Felder, Nachbarn grenzen aneinander', () {
    expect(ludoLoop.toSet().length, 40);
    for (var i = 0; i < 40; i++) {
      final a = ludoLoop[i], b = ludoLoop[(i + 1) % 40];
      expect((a.$1 - b.$1).abs() + (a.$2 - b.$2).abs(), 1, reason: 'Feld $i');
    }
    // Zielgeraden und Häuser überschneiden sich nicht mit dem Umlauf.
    final used = <(int, int)>{...ludoLoop};
    for (var s = 0; s < 4; s++) {
      for (final c in [...ludoLane[s], ...ludoHouse[s]]) {
        expect(used.add(c), isTrue, reason: 'doppelt: $c');
      }
    }
    // Der Anfang jeder Zielgeraden grenzt an das Feld vor dem Start.
    for (var s = 0; s < 4; s++) {
      final before = ludoLoop[(s * 10 + 39) % 40];
      final first = ludoLane[s].first;
      expect((before.$1 - first.$1).abs() + (before.$2 - first.$2).abs(), 1, reason: 'Sitz $s');
    }
  });

  test('Raus nur mit einer 6; ohne Figur auf dem Brett dreimal würfeln', () {
    final g = Ludo([0, 1], seed: 1);
    g.rollDie(force: 3);
    expect(g.options, isEmpty);
    g.skip();
    expect(g.turn, 0);
    g.rollDie(force: 2);
    g.skip();
    expect(g.turn, 0);
    g.rollDie(force: 5);
    g.skip();
    expect(g.turn, 1, reason: 'nach dem dritten Fehlwurf ist der Nächste dran');
    g.rollDie(force: 6);
    expect(g.options.length, 4);
    g.move(2);
    expect(g.pos[1][2], 0);
    expect(g.turn, 1, reason: 'nach einer 6 nochmal würfeln');
  });

  test('Schlagen schickt die gegnerische Figur ins Haus', () {
    final g = Ludo([0, 1], seed: 1);
    g.pos[0][0] = 3; // Umlauffeld 3
    g.pos[1][0] = 33; // Sitz 1: (10 + 33) % 40 = 3
    g.pos[1][0] = 33;
    g.turn = 0;
    // Sitz 0 zieht von 0 nach 3? Figur 1 auf 0 setzen und 3 würfeln.
    g.pos[0][0] = -1;
    g.pos[0][1] = 0;
    g.rollDie(force: 3);
    expect(g.options, contains(1));
    g.move(1);
    expect(g.pos[0][1], 3);
    expect(g.pos[1][0], -1);
    expect(g.note, contains('schlägt'));
    expect(g.turn, 1);
  });

  test('Startfeld besetzt: Figur muss herunter; ins Ziel nur mit genauer Zahl', () {
    final g = Ludo([0, 1], seed: 1);
    g.pos[0][0] = 0;
    g.pos[0][1] = 10;
    g.rollDie(force: 6);
    expect(g.options, [0]);
    g.move(0);
    expect(g.pos[0][0], 6);
    expect(g.turn, 0);
    // Zielgerade: Figur bei 39 würfelt 5 -> 44 verboten, 4 -> 43 erlaubt.
    final h = Ludo([0, 1], seed: 1);
    h.pos[0][0] = 39;
    h.rollDie(force: 5);
    expect(h.options, isEmpty);
    h.skip();
    h.turn = 0;
    h.rollDie(force: 4);
    expect(h.options, [0]);
    h.move(0);
    expect(h.pos[0][0], 43);
  });

  test('Sieg, wenn alle vier Figuren im Ziel stehen; Figuren überspringen sich in der Zielgeraden nicht', () {
    final g = Ludo([0, 1], seed: 1);
    g.pos[0] = [40, 41, 42, 39];
    g.rollDie(force: 4);
    expect(g.options, [3]);
    g.move(3);
    expect(g.winner, 0);
    expect(g.over, isTrue);
    final h = Ludo([0, 1], seed: 1);
    h.pos[0] = [41, 39, -1, -1];
    h.rollDie(force: 3);
    // 39 + 3 = 42 würde Figur 0 (41) überspringen: gesperrt
    expect(h.options, isNot(contains(1)));
  });

  test('Speichern und Wiederherstellen', () {
    final g = Ludo([0, 2, 3], seed: 5, names: ['Anna', 'x', 'Ben', 'Cleo']);
    g.pos[2][1] = 17;
    g.rollDie(force: 6);
    final copy = Ludo.fromJson(g.toJson())!;
    expect(copy.seats, [0, 2, 3]);
    expect(copy.pos[2][1], 17);
    expect(copy.roll, 6);
    expect(copy.options, g.options);
    expect(copy.names[0], 'Anna');
    expect(Ludo.fromJson({'s': [0]}), isNull);
  });

  test('Computer spielt Partien zu Ende', () {
    for (var seed = 1; seed <= 20; seed++) {
      final g = Ludo([0, 1, 2, 3], seed: seed);
      var steps = 0;
      while (!g.over && steps++ < 20000) {
        g.rollDie();
        if (g.options.isEmpty) {
          g.skip();
        } else {
          g.move(g.aiChoose(g.options));
        }
        // keine zwei Figuren auf einem Feld
        final cells = <(int, int)>{};
        var count = 0;
        for (var s = 0; s < 4; s++) {
          for (var i = 0; i < 4; i++) {
            if (g.pos[s][i] >= 0) {
              count++;
              cells.add(ludoCellOf(s, g.pos[s][i], i));
            }
          }
        }
        expect(cells.length, count);
      }
      expect(g.over, isTrue, reason: 'Partie $seed endet');
    }
  });
}
