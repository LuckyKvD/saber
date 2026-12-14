import 'dart:isolate';
import 'dart:math';

/// Schach-Engine: Regeln (Rochade, en passant, Umwandlung, Matt, Patt, Remis) und ein einfacher Computergegner.
///
/// Felder: Index = Reihe * 8 + Linie, a1 = 0, h1 = 7, a8 = 56, h8 = 63.
/// Figuren: 1 Bauer, 2 Springer, 3 Läufer, 4 Turm, 5 Dame, 6 König; Schwarz = +8.
const startFen = 'rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR w KQkq - 0 1';

const _fEp = 1, _fCastleK = 2, _fCastleQ = 3, _fDouble = 4;

int chessMove(int from, int to, {int promo = 0, int flag = 0}) => from | (to << 6) | (promo << 12) | (flag << 16);
int moveFrom(int m) => m & 63;
int moveTo(int m) => (m >> 6) & 63;
int movePromo(int m) => (m >> 12) & 15;
int _moveFlag(int m) => (m >> 16) & 15;

String squareName(int sq) => '${'abcdefgh'[sq & 7]}${(sq >> 3) + 1}';
int squareFromName(String s) => ('abcdefgh'.indexOf(s[0])) + (int.parse(s[1]) - 1) * 8;

String moveToUci(int m) => '${squareName(moveFrom(m))}${squareName(moveTo(m))}${movePromo(m) == 0 ? '' : ' pnbrqk'[movePromo(m)]}';

enum ChessResult { ongoing, checkmate, stalemate, drawFifty, drawMaterial, drawRepetition }

const _knightOffs = [
  [1, 2], [2, 1], [2, -1], [1, -2], [-1, -2], [-2, -1], [-2, 1], [-1, 2], //
];
const _kingOffs = [
  [1, 0], [1, 1], [0, 1], [-1, 1], [-1, 0], [-1, -1], [0, -1], [1, -1], //
];
const _bishopDirs = [
  [1, 1], [1, -1], [-1, 1], [-1, -1], //
];
const _rookDirs = [
  [1, 0], [-1, 0], [0, 1], [0, -1], //
];

final List<int> _castleMask = () {
  final m = List.filled(64, 15);
  m[0] = 13;
  m[7] = 14;
  m[4] = 12;
  m[56] = 7;
  m[63] = 11;
  m[60] = 3;
  return m;
}();

class Chess {
  Chess._();

  factory Chess.start() => Chess.fromFen(startFen);

  factory Chess.fromFen(String fen) {
    final g = Chess._();
    final parts = fen.trim().split(RegExp(r'\s+'));
    final rows = parts[0].split('/');
    const map = {'P': 1, 'N': 2, 'B': 3, 'R': 4, 'Q': 5, 'K': 6};
    for (var i = 0; i < 8; i++) {
      final r = 7 - i;
      var f = 0;
      for (final ch in rows[i].split('')) {
        final d = int.tryParse(ch);
        if (d != null) {
          f += d;
        } else {
          final upper = ch.toUpperCase();
          final p = map[upper]! + (ch == upper ? 0 : 8);
          g.b[r * 8 + f] = p;
          if ((p & 7) == 6) g.kingPos[p >> 3] = r * 8 + f;
          f++;
        }
      }
    }
    g.side = parts.length > 1 && parts[1] == 'b' ? 1 : 0;
    final c = parts.length > 2 ? parts[2] : '-';
    g.castle = (c.contains('K') ? 1 : 0) | (c.contains('Q') ? 2 : 0) | (c.contains('k') ? 4 : 0) | (c.contains('q') ? 8 : 0);
    g.ep = parts.length > 3 && parts[3] != '-' ? squareFromName(parts[3]) : -1;
    g.half = parts.length > 4 ? int.tryParse(parts[4]) ?? 0 : 0;
    g.full = parts.length > 5 ? int.tryParse(parts[5]) ?? 1 : 1;
    return g;
  }

  final List<int> b = List.filled(64, 0);
  int side = 0;
  int castle = 0;
  int ep = -1;
  int half = 0;
  int full = 1;
  final List<int> kingPos = [4, 60];
  final List<int> _undo = [];
  final List<int> _moves = [];
  final List<String> _keys = [];

  /// Nur für echte Partien: merkt Stellungen für die dreifache Wiederholung.
  bool trackHistory = false;

  int get moveCount => _moves.length;
  int? get lastMove => _moves.isEmpty ? null : _moves.last;

  String toFen() {
    const letters = ' PNBRQK';
    final rows = <String>[];
    for (var r = 7; r >= 0; r--) {
      var s = '';
      var empty = 0;
      for (var f = 0; f < 8; f++) {
        final p = b[r * 8 + f];
        if (p == 0) {
          empty++;
        } else {
          if (empty > 0) s += '$empty';
          empty = 0;
          final l = letters[p & 7];
          s += (p >> 3) == 0 ? l : l.toLowerCase();
        }
      }
      if (empty > 0) s += '$empty';
      rows.add(s);
    }
    final c = '${castle & 1 != 0 ? 'K' : ''}${castle & 2 != 0 ? 'Q' : ''}${castle & 4 != 0 ? 'k' : ''}${castle & 8 != 0 ? 'q' : ''}';
    return '${rows.join('/')} ${side == 0 ? 'w' : 'b'} ${c.isEmpty ? '-' : c} ${ep < 0 ? '-' : squareName(ep)} $half $full';
  }

  String _key() => '${b.join(',')}|$side|$castle|$ep';

  bool attacked(int sq, int by) {
    final f = sq & 7, r = sq >> 3;
    final pr = by == 0 ? r - 1 : r + 1;
    if (pr >= 0 && pr < 8) {
      for (final df in const [-1, 1]) {
        final nf = f + df;
        if (nf >= 0 && nf < 8 && b[pr * 8 + nf] == by * 8 + 1) return true;
      }
    }
    for (final o in _knightOffs) {
      final nf = f + o[0], nr = r + o[1];
      if (nf >= 0 && nf < 8 && nr >= 0 && nr < 8 && b[nr * 8 + nf] == by * 8 + 2) return true;
    }
    for (final o in _kingOffs) {
      final nf = f + o[0], nr = r + o[1];
      if (nf >= 0 && nf < 8 && nr >= 0 && nr < 8 && b[nr * 8 + nf] == by * 8 + 6) return true;
    }
    for (final d in _bishopDirs) {
      var nf = f + d[0], nr = r + d[1];
      while (nf >= 0 && nf < 8 && nr >= 0 && nr < 8) {
        final p = b[nr * 8 + nf];
        if (p != 0) {
          if (p == by * 8 + 3 || p == by * 8 + 5) return true;
          break;
        }
        nf += d[0];
        nr += d[1];
      }
    }
    for (final d in _rookDirs) {
      var nf = f + d[0], nr = r + d[1];
      while (nf >= 0 && nf < 8 && nr >= 0 && nr < 8) {
        final p = b[nr * 8 + nf];
        if (p != 0) {
          if (p == by * 8 + 4 || p == by * 8 + 5) return true;
          break;
        }
        nf += d[0];
        nr += d[1];
      }
    }
    return false;
  }

  bool get inCheck => attacked(kingPos[side], 1 - side);

  List<int> _pseudo() {
    final out = <int>[];
    final us = side;
    void addPawn(int from, int to, bool promo) {
      if (promo) {
        for (final pt in const [5, 4, 3, 2]) {
          out.add(chessMove(from, to, promo: pt));
        }
      } else {
        out.add(chessMove(from, to));
      }
    }

    void step(int from, int nf, int nr) {
      if (nf < 0 || nf > 7 || nr < 0 || nr > 7) return;
      final to = nr * 8 + nf;
      final t = b[to];
      if (t == 0 || (t >> 3) != us) out.add(chessMove(from, to));
    }

    void slide(int from, List<List<int>> dirs) {
      final f = from & 7, r = from >> 3;
      for (final d in dirs) {
        var nf = f + d[0], nr = r + d[1];
        while (nf >= 0 && nf < 8 && nr >= 0 && nr < 8) {
          final to = nr * 8 + nf;
          final t = b[to];
          if (t == 0) {
            out.add(chessMove(from, to));
          } else {
            if ((t >> 3) != us) out.add(chessMove(from, to));
            break;
          }
          nf += d[0];
          nr += d[1];
        }
      }
    }

    for (var sq = 0; sq < 64; sq++) {
      final p = b[sq];
      if (p == 0 || (p >> 3) != us) continue;
      final t = p & 7;
      final f = sq & 7, r = sq >> 3;
      switch (t) {
        case 1:
          final dir = us == 0 ? 1 : -1;
          final startR = us == 0 ? 1 : 6;
          final promoR = us == 0 ? 7 : 0;
          final nr = r + dir;
          if (nr < 0 || nr > 7) break;
          final to = nr * 8 + f;
          if (b[to] == 0) {
            addPawn(sq, to, nr == promoR);
            if (r == startR && b[to + dir * 8] == 0) out.add(chessMove(sq, to + dir * 8, flag: _fDouble));
          }
          for (final df in const [-1, 1]) {
            final nf = f + df;
            if (nf < 0 || nf > 7) continue;
            final cto = nr * 8 + nf;
            final target = b[cto];
            if (target != 0 && (target >> 3) != us) {
              addPawn(sq, cto, nr == promoR);
            } else if (target == 0 && cto == ep) {
              out.add(chessMove(sq, cto, flag: _fEp));
            }
          }
        case 2:
          for (final o in _knightOffs) {
            step(sq, f + o[0], r + o[1]);
          }
        case 3:
          slide(sq, _bishopDirs);
        case 4:
          slide(sq, _rookDirs);
        case 5:
          slide(sq, _bishopDirs);
          slide(sq, _rookDirs);
        case 6:
          for (final o in _kingOffs) {
            step(sq, f + o[0], r + o[1]);
          }
          if (us == 0 && sq == 4) {
            if (castle & 1 != 0 && b[5] == 0 && b[6] == 0 && b[7] == 4 && !attacked(4, 1) && !attacked(5, 1)) {
              out.add(chessMove(4, 6, flag: _fCastleK));
            }
            if (castle & 2 != 0 && b[3] == 0 && b[2] == 0 && b[1] == 0 && b[0] == 4 && !attacked(4, 1) && !attacked(3, 1)) {
              out.add(chessMove(4, 2, flag: _fCastleQ));
            }
          } else if (us == 1 && sq == 60) {
            if (castle & 4 != 0 && b[61] == 0 && b[62] == 0 && b[63] == 12 && !attacked(60, 0) && !attacked(61, 0)) {
              out.add(chessMove(60, 62, flag: _fCastleK));
            }
            if (castle & 8 != 0 && b[59] == 0 && b[58] == 0 && b[57] == 0 && b[56] == 12 && !attacked(60, 0) && !attacked(59, 0)) {
              out.add(chessMove(60, 58, flag: _fCastleQ));
            }
          }
      }
    }
    return out;
  }

  void makeMove(int m) {
    final from = moveFrom(m), to = moveTo(m), flag = _moveFlag(m), promo = movePromo(m);
    final p = b[from];
    var captured = b[to];
    if (flag == _fEp) {
      final cs = side == 0 ? to - 8 : to + 8;
      captured = b[cs];
      b[cs] = 0;
    }
    _undo.add(captured | (castle << 4) | ((ep + 1) << 8) | (half << 15));
    _moves.add(m);
    b[to] = promo != 0 ? side * 8 + promo : p;
    b[from] = 0;
    if (flag == _fCastleK) {
      b[from + 1] = b[from + 3];
      b[from + 3] = 0;
    } else if (flag == _fCastleQ) {
      b[from - 1] = b[from - 4];
      b[from - 4] = 0;
    }
    if ((p & 7) == 6) kingPos[side] = to;
    castle &= _castleMask[from] & _castleMask[to];
    ep = flag == _fDouble ? (from + to) >> 1 : -1;
    half = ((p & 7) == 1 || captured != 0) ? 0 : half + 1;
    if (side == 1) full++;
    side ^= 1;
    if (trackHistory) _keys.add(_key());
  }

  void unmake() {
    final m = _moves.removeLast();
    final u = _undo.removeLast();
    if (trackHistory) _keys.removeLast();
    side ^= 1;
    if (side == 1) full--;
    final captured = u & 15;
    castle = (u >> 4) & 15;
    ep = ((u >> 8) & 127) - 1;
    half = u >> 15;
    final from = moveFrom(m), to = moveTo(m), flag = _moveFlag(m), promo = movePromo(m);
    final moved = promo != 0 ? side * 8 + 1 : b[to];
    b[from] = moved;
    if (flag == _fEp) {
      b[to] = 0;
      b[side == 0 ? to - 8 : to + 8] = captured;
    } else {
      b[to] = captured;
    }
    if (flag == _fCastleK) {
      b[from + 3] = b[from + 1];
      b[from + 1] = 0;
    } else if (flag == _fCastleQ) {
      b[from - 4] = b[from - 1];
      b[from - 1] = 0;
    }
    if ((moved & 7) == 6) kingPos[side] = from;
  }

  List<int> legalMoves() {
    final us = side;
    final out = <int>[];
    for (final m in _pseudo()) {
      makeMove(m);
      if (!attacked(kingPos[us], 1 - us)) out.add(m);
      unmake();
    }
    return out;
  }

  int perft(int depth) {
    if (depth == 0) return 1;
    final moves = legalMoves();
    if (depth == 1) return moves.length;
    var n = 0;
    for (final m in moves) {
      makeMove(m);
      n += perft(depth - 1);
      unmake();
    }
    return n;
  }

  /// Sucht den legalen Zug passend zu Text wie „e2e4“ oder „e7e8q“.
  int? moveFromUci(String s) {
    for (final m in legalMoves()) {
      if (moveToUci(m) == s) return m;
    }
    return null;
  }

  ChessResult result() {
    if (legalMoves().isEmpty) return inCheck ? ChessResult.checkmate : ChessResult.stalemate;
    if (half >= 100) return ChessResult.drawFifty;
    var minors = 0;
    var other = false;
    for (final p in b) {
      final t = p & 7;
      if (p == 0 || t == 6) continue;
      if (t == 2 || t == 3) {
        minors++;
      } else {
        other = true;
      }
    }
    if (!other && minors <= 1) return ChessResult.drawMaterial;
    if (trackHistory && _keys.isNotEmpty) {
      final k = _keys.last;
      if (_keys.where((e) => e == k).length >= 3) return ChessResult.drawRepetition;
    }
    return ChessResult.ongoing;
  }
}

// ---------------------------------------------------------------- Computergegner

const _value = [0, 100, 320, 330, 500, 900, 20000];

const _pst = <List<int>>[
  [],
  // Bauer
  [0, 0, 0, 0, 0, 0, 0, 0, 50, 50, 50, 50, 50, 50, 50, 50, 10, 10, 20, 30, 30, 20, 10, 10, 5, 5, 10, 25, 25, 10, 5, 5, 0, 0, 0, 20, 20, 0, 0, 0, 5, -5, -10, 0, 0, -10, -5, 5, 5, 10, 10, -20, -20, 10, 10, 5, 0, 0, 0, 0, 0, 0, 0, 0],
  // Springer
  [-50, -40, -30, -30, -30, -30, -40, -50, -40, -20, 0, 0, 0, 0, -20, -40, -30, 0, 10, 15, 15, 10, 0, -30, -30, 5, 15, 20, 20, 15, 5, -30, -30, 0, 15, 20, 20, 15, 0, -30, -30, 5, 10, 15, 15, 10, 5, -30, -40, -20, 0, 5, 5, 0, -20, -40, -50, -40, -30, -30, -30, -30, -40, -50],
  // Läufer
  [-20, -10, -10, -10, -10, -10, -10, -20, -10, 0, 0, 0, 0, 0, 0, -10, -10, 0, 5, 10, 10, 5, 0, -10, -10, 5, 5, 10, 10, 5, 5, -10, -10, 0, 10, 10, 10, 10, 0, -10, -10, 10, 10, 10, 10, 10, 10, -10, -10, 5, 0, 0, 0, 0, 5, -10, -20, -10, -10, -10, -10, -10, -10, -20],
  // Turm
  [0, 0, 0, 0, 0, 0, 0, 0, 5, 10, 10, 10, 10, 10, 10, 5, -5, 0, 0, 0, 0, 0, 0, -5, -5, 0, 0, 0, 0, 0, 0, -5, -5, 0, 0, 0, 0, 0, 0, -5, -5, 0, 0, 0, 0, 0, 0, -5, -5, 0, 0, 0, 0, 0, 0, -5, 0, 0, 0, 5, 5, 0, 0, 0],
  // Dame
  [-20, -10, -10, -5, -5, -10, -10, -20, -10, 0, 0, 0, 0, 0, 0, -10, -10, 0, 5, 5, 5, 5, 0, -10, -5, 0, 5, 5, 5, 5, 0, -5, 0, 0, 5, 5, 5, 5, 0, -5, -10, 5, 5, 5, 5, 5, 0, -10, -10, 0, 5, 0, 0, 0, 0, -10, -20, -10, -10, -5, -5, -10, -10, -20],
  // König
  [-30, -40, -40, -50, -50, -40, -40, -30, -30, -40, -40, -50, -50, -40, -40, -30, -30, -40, -40, -50, -50, -40, -40, -30, -30, -40, -40, -50, -50, -40, -40, -30, -20, -30, -30, -40, -40, -30, -30, -20, -10, -20, -20, -20, -20, -20, -20, -10, 20, 20, 0, 0, 0, 0, 20, 20, 20, 30, 10, 0, 0, 10, 30, 20],
];

class _Timeout implements Exception {}

class _Search {
  _Search(this.g, this.limitMs) {
    sw.start();
  }

  final Chess g;
  final int limitMs;
  final sw = Stopwatch();
  var nodes = 0;

  int eval() {
    var s = 0;
    for (var sq = 0; sq < 64; sq++) {
      final p = g.b[sq];
      if (p == 0) continue;
      final t = p & 7;
      if ((p >> 3) == 0) {
        s += _value[t] + _pst[t][(7 - (sq >> 3)) * 8 + (sq & 7)];
      } else {
        s -= _value[t] + _pst[t][(sq >> 3) * 8 + (sq & 7)];
      }
    }
    return g.side == 0 ? s : -s;
  }

  int _score(int m) {
    final victim = g.b[moveTo(m)] & 7;
    var s = 0;
    if (victim != 0) {
      s += 10 * _value[victim] - _value[g.b[moveFrom(m)] & 7] ~/ 10;
    } else if (_moveFlag(m) == _fEp) {
      s += 1000;
    }
    if (movePromo(m) != 0) s += 8000;
    return s;
  }

  List<int> ordered(List<int> moves, [int? first]) {
    final l = List<int>.of(moves)..sort((a, b) => _score(b).compareTo(_score(a)));
    if (first != null && l.remove(first)) l.insert(0, first);
    return l;
  }

  void _tick() {
    if ((++nodes & 1023) == 0 && sw.elapsedMilliseconds > limitMs) throw _Timeout();
  }

  int quiesce(int alpha, int beta, int depth) {
    _tick();
    final stand = eval();
    if (depth <= 0) return stand;
    if (stand >= beta) return beta;
    if (stand > alpha) alpha = stand;
    final moves = g.legalMoves().where((m) => g.b[moveTo(m)] != 0 || _moveFlag(m) == _fEp || movePromo(m) != 0).toList();
    for (final m in ordered(moves)) {
      g.makeMove(m);
      final s = -quiesce(-beta, -alpha, depth - 1);
      g.unmake();
      if (s >= beta) return beta;
      if (s > alpha) alpha = s;
    }
    return alpha;
  }

  int negamax(int depth, int alpha, int beta, int ply) {
    _tick();
    final moves = g.legalMoves();
    if (moves.isEmpty) return g.inCheck ? -30000 + ply : 0;
    if (g.half >= 100) return 0;
    if (depth <= 0) return quiesce(alpha, beta, 4);
    for (final m in ordered(moves)) {
      g.makeMove(m);
      final s = -negamax(depth - 1, -beta, -alpha, ply + 1);
      g.unmake();
      if (s >= beta) return beta;
      if (s > alpha) alpha = s;
    }
    return alpha;
  }
}

/// Bester Zug als Text („e2e4“), oder null, wenn es keinen gibt.
/// [level]: 1 leicht (oberflächlich, macht Fehler), 2 mittel, 3 schwer.
String? chessBestMove(String fen, int level, {int? seed}) {
  final g = Chess.fromFen(fen);
  final moves = g.legalMoves();
  if (moves.isEmpty) return null;
  if (moves.length == 1) return moveToUci(moves.first);
  final rnd = Random(seed);
  if (level <= 1) {
    final s = _Search(g, 800);
    final scored = <(int, int)>[];
    for (final m in s.ordered(moves)) {
      g.makeMove(m);
      int v;
      try {
        v = -s.negamax(1, -100000, 100000, 1);
      } on _Timeout {
        v = -100000;
      }
      g.unmake();
      scored.add((v, m));
    }
    final best = scored.map((e) => e.$1).reduce(max);
    final near = scored.where((e) => e.$1 >= best - 120).toList();
    return moveToUci(near[rnd.nextInt(near.length)].$2);
  }
  final maxDepth = level == 2 ? 4 : 6;
  final s = _Search(g, level == 2 ? 1500 : 3500);
  int? bestMove = s.ordered(moves).first;
  try {
    for (var d = 1; d <= maxDepth; d++) {
      var alpha = -100000;
      int? depthBest;
      for (final m in s.ordered(moves, bestMove)) {
        g.makeMove(m);
        final v = -s.negamax(d - 1, -100000, -alpha, 1);
        g.unmake();
        if (v > alpha || depthBest == null) {
          alpha = v;
          depthBest = m;
        }
      }
      bestMove = depthBest;
      if (alpha > 29000) break;
    }
  } on _Timeout {
    // bester Zug der letzten fertigen Tiefe
  }
  return moveToUci(bestMove!);
}

/// Wie [chessBestMove], aber in einem eigenen Isolate (die Oberfläche bleibt flüssig).
Future<String?> chessBestMoveAsync(String fen, int level) => Isolate.run(() => chessBestMove(fen, level));

/// Zugtext in deutscher Schreibweise (K König, D Dame, T Turm, L Läufer, S Springer), VOR dem Ziehen berechnen.
/// Schach (+) und Matt (#) hängt die Oberfläche nach dem Ziehen an.
String chessMoveLabel(Chess g, int m) {
  final from = moveFrom(m), to = moveTo(m);
  final piece = g.b[from] & 7;
  final flag = _moveFlag(m);
  if (flag == _fCastleK) return 'O-O';
  if (flag == _fCastleQ) return 'O-O-O';
  final capture = g.b[to] != 0 || flag == _fEp;
  // Reihenfolge der Figuren-Codes: 1 Bauer, 2 Springer, 3 Läufer, 4 Turm, 5 Dame, 6 König.
  const byType = ['', '', 'S', 'L', 'T', 'D', 'K'];
  final prefix = piece == 1 ? (capture ? 'abcdefgh'[from & 7] : '') : byType[piece];
  final promo = movePromo(m) == 0 ? '' : '=${byType[movePromo(m)]}';
  return '$prefix${capture ? 'x' : ''}${squareName(to)}$promo';
}
