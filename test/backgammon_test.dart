import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:saber/data/games/backgammon.dart';

Backgammon _empty({int turn = 0}) => Backgammon(turn: turn);

int _total(Backgammon g, int s) {
  var n = g.bar[s] + g.off[s];
  for (var i = 0; i < 24; i++) {
    n += g.count(s, i);
  }
  return n;
}

void main() {
  test('Startstellung: 15 Steine je Seite, gleiche Augenzahl', () {
    final g = Backgammon.start();
    expect(_total(g, 0), 15);
    expect(_total(g, 1), 15);
    expect(g.pip(0), 167);
    expect(g.pip(1), 167);
  });

  test('Eröffnungswurf: zwei verschiedene Würfel, der Höhere beginnt', () {
    final g = Backgammon.start();
    final r = g.opening(Random(3));
    expect(r.$1, isNot(r.$2));
    expect(g.turn, r.$1 > r.$2 ? 0 : 1);
    expect(g.rem.length, 2);
    expect(g.legalMoves(), isNotEmpty);
  });

  test('Schlagen schickt den Einzelstein auf die Bar', () {
    final g = _empty();
    g.pts[5] = 1; // Weiß auf Punkt 6
    g.pts[3] = -1; // Schwarzer Einzelstein auf Punkt 4
    g.pts[20] = 1;
    g.setDice(2, 6);
    final m = g.legalMoves().firstWhere((m) => m.from == 5 && m.to == 3);
    final hit = g.step(m);
    expect(hit, isTrue);
    expect(g.bar[1], 1);
    expect(g.pts[3], 1);
  });

  test('Zwei Steine bilden eine Sperre', () {
    final g = _empty();
    g.pts[5] = 1;
    g.pts[3] = -2;
    g.pts[20] = 1;
    g.setDice(2, 2);
    expect(g.legalMoves().any((m) => m.from == 5 && m.to == 3), isFalse);
  });

  test('Von der Bar muss zuerst eingewürfelt werden', () {
    final g = _empty();
    g.bar[0] = 1;
    g.pts[10] = 1;
    g.pts[22] = -2; // Einwurfpunkt für 2 blockiert (24-2 = 22)
    g.setDice(2, 3);
    final mv = g.legalMoves();
    expect(mv.every((m) => m.from == bgBar), isTrue);
    expect(mv.length, 1);
    expect(mv.first.to, 21);
    expect(mv.first.die, 3);
  });

  test('Pasch ergibt vier Züge', () {
    final g = Backgammon.start();
    g.turn = 0;
    g.setDice(1, 1);
    final turns = g.fullTurns();
    expect(turns.first.moves.length, 4);
  });

  test('Wenn nur ein Würfel spielbar ist, muss der größere gespielt werden', () {
    final g = _empty();
    g.pts[8] = 1;
    g.off[0] = 14;
    g.pts[1] = -2;
    g.setDice(1, 6);
    final mv = g.legalMoves();
    expect(mv, isNotEmpty);
    expect(mv.every((m) => m.die == 6), isTrue);
  });

  test('Ausspielen erst, wenn alle Steine im Heimfeld sind; größerer Würfel nur vom hintersten Stein', () {
    final g = _empty();
    g.pts[8] = 1;
    g.pts[2] = 1;
    g.setDice(3, 5);
    expect(g.legalMoves().any((m) => m.to == bgOff), isFalse);
    final h = _empty();
    h.pts[3] = 1; // Punkt 4
    h.pts[1] = 1; // Punkt 2
    h.setDice(6, 6);
    final mv = h.legalMoves();
    expect(mv.length, 1);
    expect(mv.first.from, 3);
    expect(mv.first.to, bgOff);
  });

  test('Kein Zug möglich: leere Zugliste', () {
    final g = _empty();
    g.pts[5] = 1;
    g.pts[20] = 1;
    // alle Ziele für 4 und 4 blockiert
    g.pts[1] = -2;
    g.pts[16] = -2;
    g.setDice(4, 4);
    expect(g.legalMoves(), isEmpty);
    expect(g.fullTurns().single.moves, isEmpty);
  });

  test('Sieg: einfach, Gammon und Backgammon', () {
    Backgammon last({required int loserOff, int? loserAt, bool loserBar = false}) {
      final g = _empty();
      g.off[0] = 14;
      g.pts[0] = 1;
      g.off[1] = loserOff;
      if (loserAt != null) g.pts[loserAt] = -1;
      if (loserBar) g.bar[1] = 1;
      g.pts[10] = -(15 - loserOff - (loserAt != null ? 1 : 0) - (loserBar ? 1 : 0));
      g.setDice(1, 2);
      g.play(g.legalMoves().firstWhere((m) => m.to == bgOff));
      return g;
    }

    expect(last(loserOff: 3).winPoints, 1);
    expect(last(loserOff: 0).winPoints, 2);
    expect(last(loserOff: 0, loserAt: 2).winPoints, 3);
    expect(last(loserOff: 0, loserBar: true).winPoints, 3);
    expect(last(loserOff: 3).winner, 0);
  });

  test('Zug zurücknehmen und Speichern als Text', () {
    final g = Backgammon.start();
    g.turn = 0;
    g.setDice(3, 1);
    final before = g.pts.toList();
    g.play(g.legalMoves().first);
    expect(g.canUndo, isTrue);
    expect(g.undo(), isTrue);
    expect(g.pts, before);
    expect(g.rem.length, 2);
    final back = Backgammon.fromJson(g.toJson());
    expect(back, isNotNull);
    expect(back!.pts, g.pts);
    expect(back.rem, g.rem);
    expect(Backgammon.fromJson({'p': [1]}), isNull);
  });

  test('Computer spielt in allen Stufen nur erlaubte Züge', () {
    for (var level = 1; level <= 3; level++) {
      final g = Backgammon.start();
      g.opening(Random(level));
      final mv = bgChoose(g, level, Random(level));
      expect(mv, isNotEmpty);
      final c = g.clone();
      for (final m in mv) {
        expect(c.legalMoves().contains(m), isTrue, reason: 'Stufe $level: $m');
        c.play(m);
      }
    }
  });

  test('Ganze Partie zwischen zwei Computern endet mit 15 Steinen je Seite', () {
    final rng = Random(7);
    final g = Backgammon.start();
    g.opening(rng);
    var guard = 0;
    while (g.winner == null && guard++ < 1500) {
      if (!g.rolled) g.roll(rng);
      final mv = bgChoose(g, g.turn == 0 ? 2 : 1, rng);
      if (mv.isEmpty) {
        g.endTurn();
        continue;
      }
      for (final m in mv) {
        if (g.winner != null) break;
        g.play(m);
      }
      if (g.winner == null && g.rolled) g.endTurn();
      expect(_total(g, 0), 15);
      expect(_total(g, 1), 15);
    }
    expect(g.winner, isNotNull);
    expect(g.off[g.winner!], 15);
  });

  test('Bewertung: Schlagen wird besser bewertet als Einzelstein im Feuer', () {
    final safe = _empty()
      ..pts[5] = 2
      ..pts[0] = -2;
    final blot = _empty()
      ..pts[5] = 1
      ..pts[0] = -2;
    expect(bgEval(safe, 0), greaterThan(bgEval(blot, 0)));
    final withHit = _empty()..pts[5] = 2;
    withHit.bar[1] = 1;
    final without = _empty()..pts[5] = 2;
    expect(bgEval(withHit, 0), greaterThan(bgEval(without, 0)));
  });

  test('Würfel dürfen in beliebiger Reihenfolge gespielt werden (5 und 2 mit demselben Stein)', () {
    final g = _empty();
    g.pts[12] = 1; // Weiß auf Punkt 13
    g.pts[20] = 1;
    g.setDice(5, 2);
    final first = g.legalMoves();
    expect(first.any((m) => m.from == 12 && m.to == 7 && m.die == 5), isTrue);
    expect(first.any((m) => m.from == 12 && m.to == 10 && m.die == 2), isTrue);
    // Mit 2 zuerst: danach muss die 5 noch mit demselben Stein gehen.
    g.play(first.firstWhere((m) => m.from == 12 && m.die == 2));
    expect(g.legalMoves().any((m) => m.from == 10 && m.to == 5 && m.die == 5), isTrue);
  });

  test('Ist ein Zwischenpunkt gesperrt, bleibt nur die andere Reihenfolge', () {
    final g = _empty();
    g.pts[12] = 1;
    g.pts[7] = -2; // Punkt nach der 5 ist gesperrt
    g.setDice(5, 2);
    final first = g.legalMoves();
    expect(first.any((m) => m.to == 7), isFalse);
    expect(first.any((m) => m.from == 12 && m.to == 10), isTrue);
  });
}
