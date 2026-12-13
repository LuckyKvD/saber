import 'package:flutter_test/flutter_test.dart';
import 'package:saber/data/games/checkers.dart';

int sq(String s) => 'abcdefgh'.indexOf(s[0]) + (int.parse(s[1]) - 1) * 8;

Checkers pos(Map<String, int> pieces, {int side = 0}) {
  final b = List.filled(64, 0);
  pieces.forEach((k, v) => b[sq(k)] = v);
  return Checkers.from(b, side);
}

void main() {
  test('Grundstellung: 12 Steine je Seite und 7 Züge', () {
    final g = Checkers.start();
    expect(g.whiteCount, 12);
    expect(g.blackCount, 12);
    expect(g.legalMoves().length, 7);
  });

  test('Schlagzwang: nur Schlagzüge erlaubt', () {
    final g = pos({'c3': 1, 'd4': 3, 'a1': 1});
    final moves = g.legalMoves();
    expect(moves.every((m) => m.isCapture), isTrue);
    expect(moves.single.path, [sq('c3'), sq('e5')]);
  });

  test('Mann schlägt auch rückwärts', () {
    final g = pos({'d4': 1, 'c3': 3});
    final m = g.legalMoves();
    expect(m.length, 1);
    expect(m.single.to, sq('b2'));
  });

  test('Mehrfachsprung wird vollständig gespielt', () {
    final g = pos({'a1': 1, 'b2': 3, 'd4': 3});
    final m = g.legalMoves();
    expect(m.single.path, [sq('a1'), sq('c3'), sq('e5')]);
    expect(m.single.taken.length, 2);
    g.apply(m.single);
    expect(g.b[sq('b2')], 0);
    expect(g.b[sq('d4')], 0);
    expect(g.b[sq('e5')], 1);
  });

  test('Fliegende Dame schlägt aus der Ferne und zieht weit', () {
    final g = pos({'a1': 2, 'd4': 3});
    final m = g.legalMoves();
    expect(m.every((x) => x.isCapture), isTrue);
    expect(m.map((x) => x.to).toSet(), {sq('e5'), sq('f6'), sq('g7'), sq('h8')});
    final q = pos({'a1': 2, 'h8': 3});
    expect(q.legalMoves().any((x) => x.to == sq('g7')), isTrue);
  });

  test('Umwandlung nur bei Zugende auf der letzten Reihe', () {
    final g = pos({'a7': 1, 'h2': 3});
    g.apply(g.legalMoves().firstWhere((m) => m.to == sq('b8')));
    expect(g.b[sq('b8')], 2);
  });

  test('Ohne Zug verloren', () {
    final g = pos({'a1': 1, 'b2': 3, 'c3': 3}, side: 0);
    expect(g.legalMoves(), isEmpty);
    expect(g.result(), CheckersResult.blackWins);
  });

  test('Computergegner liefert auf allen Stufen einen legalen Zug', () {
    for (var level = 1; level <= 3; level++) {
      final g = Checkers.start();
      final path = checkersBestMove(g.b, 0, level, seed: 2);
      expect(path, isNotNull);
      expect(g.legalMoves().any((m) => m.path.toString() == path.toString()), isTrue, reason: 'Stufe $level');
    }
  });

  test('Computergegner nimmt den Schlag (mittel)', () {
    final g = pos({'c3': 1, 'd4': 3, 'h2': 1});
    final path = checkersBestMove(g.b, 0, 2);
    expect(path, [sq('c3'), sq('e5')]);
  });
}
