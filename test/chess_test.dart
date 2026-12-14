import 'package:flutter_test/flutter_test.dart';
import 'package:saber/data/games/chess.dart';

void main() {
  group('Schach: Zugerzeugung (Perft)', () {
    test('Grundstellung', () {
      final g = Chess.start();
      expect(g.perft(1), 20);
      expect(g.perft(2), 400);
      expect(g.perft(3), 8902);
      expect(g.perft(4), 197281);
    });
    test('Kiwipete (Rochade, en passant, Umwandlung)', () {
      final g = Chess.fromFen('r3k2r/p1ppqpb1/bn2pnp1/3PN3/1p2P3/2N2Q1p/PPPBBPPP/R3K2R w KQkq - 0 1');
      expect(g.perft(1), 48);
      expect(g.perft(2), 2039);
      expect(g.perft(3), 97862);
    });
    test('Endspiel-Stellung 3', () {
      final g = Chess.fromFen('8/2p5/3p4/KP5r/1R3p1k/8/4P1P1/8 w - - 0 1');
      expect(g.perft(1), 14);
      expect(g.perft(2), 191);
      expect(g.perft(3), 2812);
      expect(g.perft(4), 43238);
    });
    test('Stellung 4 (Umwandlungen, Schach)', () {
      final g = Chess.fromFen('r3k2r/Pppp1ppp/1b3nbN/nP6/BBP1P3/q4N2/Pp1P2PP/R2Q1RK1 w kq - 0 1');
      expect(g.perft(1), 6);
      expect(g.perft(2), 264);
      expect(g.perft(3), 9467);
    });
  });

  group('Schach: Regeln', () {
    test('FEN-Rundlauf', () {
      expect(Chess.start().toFen(), startFen);
      const f = 'r3k2r/p1ppqpb1/bn2pnp1/3PN3/1p2P3/2N2Q1p/PPPBBPPP/R3K2R w KQkq - 0 1';
      expect(Chess.fromFen(f).toFen(), f);
    });
    test('Schäfermatt', () {
      final g = Chess.start();
      for (final m in ['e2e4', 'e7e5', 'd1h5', 'b8c6', 'f1c4', 'g8f6', 'h5f7']) {
        final mv = g.moveFromUci(m);
        expect(mv, isNotNull, reason: m);
        g.makeMove(mv!);
      }
      expect(g.result(), ChessResult.checkmate);
    });
    test('Patt', () {
      final g = Chess.fromFen('7k/5Q2/6K1/8/8/8/8/8 b - - 0 1');
      expect(g.result(), ChessResult.stalemate);
    });
    test('Rochade, en passant, Umwandlung und Zug zurück', () {
      final g = Chess.fromFen('r3k2r/8/8/8/8/8/8/R3K2R w KQkq - 0 1');
      final before = g.toFen();
      final castle = g.moveFromUci('e1g1');
      expect(castle, isNotNull);
      g.makeMove(castle!);
      expect(g.b[6], 6);
      expect(g.b[5], 4);
      g.unmake();
      expect(g.toFen(), before);

      final e = Chess.fromFen('4k3/8/8/3pP3/8/8/8/4K3 w - d6 0 1');
      final ep = e.moveFromUci('e5d6');
      expect(ep, isNotNull);
      e.makeMove(ep!);
      expect(e.b[squareFromName('d5')], 0);
      e.unmake();
      expect(e.b[squareFromName('d5')], 9);

      final p = Chess.fromFen('4k3/P7/8/8/8/8/8/4K3 w - - 0 1');
      final q = p.moveFromUci('a7a8q');
      expect(q, isNotNull);
      p.makeMove(q!);
      expect(p.b[squareFromName('a8')], 5);
      p.unmake();
      expect(p.b[squareFromName('a7')], 1);
    });
    test('Zu wenig Material ist Remis', () {
      expect(Chess.fromFen('4k3/8/8/8/8/8/8/4KB2 w - - 0 1').result(), ChessResult.drawMaterial);
    });
  });

  group('Schach: Computergegner', () {
    test('liefert auf allen Stufen einen legalen Zug', () {
      for (var level = 1; level <= 3; level++) {
        final uci = chessBestMove(startFen, level, seed: 1);
        expect(uci, isNotNull);
        expect(Chess.start().moveFromUci(uci!), isNotNull, reason: 'Stufe $level');
      }
    });
    test('findet Matt in einem Zug (mittel)', () {
      final uci = chessBestMove('6k1/5ppp/8/8/8/8/8/R3K3 w - - 0 1', 2);
      expect(uci, 'a1a8');
    });
    test('schlägt eine ungedeckte Dame (mittel)', () {
      final uci = chessBestMove('4k3/8/8/3q4/8/8/8/3RK3 w - - 0 1', 2);
      expect(uci, 'd1d5');
    });
    test('kein Zug bei Matt', () {
      expect(chessBestMove('R5k1/5ppp/8/8/8/8/8/4K3 b - - 0 1', 2), isNull);
    });
  });

  test('Zugtext: Bauer, Springer, Schlagen, Rochade, Umwandlung', () {
    final g = Chess.start();
    expect(chessMoveLabel(g, g.moveFromUci('e2e4')!), 'e4');
    expect(chessMoveLabel(g, g.moveFromUci('g1f3')!), 'Sf3');
    final c = Chess.fromFen('r3k2r/8/8/3p4/4P3/8/8/R3K2R w KQkq - 0 1');
    expect(chessMoveLabel(c, c.moveFromUci('e4d5')!), 'exd5');
    expect(chessMoveLabel(c, c.moveFromUci('e1g1')!), 'O-O');
    expect(chessMoveLabel(c, c.moveFromUci('e1c1')!), 'O-O-O');
    expect(chessMoveLabel(c, c.moveFromUci('a1a8')!), 'Txa8');
    final p = Chess.fromFen('4k3/P7/8/8/8/8/8/4K3 w - - 0 1');
    expect(chessMoveLabel(p, p.moveFromUci('a7a8q')!), 'a8=D');
  });
}
