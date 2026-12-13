import 'dart:isolate';
import 'dart:math';

/// Deutsche Dame: Männer ziehen vorwärts, schlagen aber auch rückwärts; die Dame („fliegende Dame“) zieht und
/// schlägt über beliebig viele freie Felder; es gilt Schlagzwang (freie Wahl unter den Schlagzügen), eine
/// Schlagfolge muss zu Ende gespielt werden; ein Mann wird nur Dame, wenn der Zug auf der letzten Reihe endet.
///
/// Felder: Index = Reihe * 8 + Linie, a1 = 0 (dunkel). Figuren: 1 weißer Mann, 2 weiße Dame, 3 schwarzer Mann,
/// 4 schwarze Dame. Weiß beginnt unten und zieht nach oben.
class CMove {
  const CMove(this.path, this.taken);

  /// Felder von Start bis Ziel (bei Schlagfolgen mit allen Zwischenlandungen).
  final List<int> path;

  /// Geschlagene Felder.
  final List<int> taken;

  int get from => path.first;
  int get to => path.last;
  bool get isCapture => taken.isNotEmpty;
}

enum CheckersResult { ongoing, whiteWins, blackWins, draw }

const _dirs = [
  [1, 1], [1, -1], [-1, 1], [-1, -1], //
];

class Checkers {
  Checkers.start() : b = List.filled(64, 0) {
    for (var r = 0; r < 8; r++) {
      for (var f = 0; f < 8; f++) {
        if ((f + r).isOdd) continue;
        if (r <= 2) b[r * 8 + f] = 1;
        if (r >= 5) b[r * 8 + f] = 3;
      }
    }
  }

  Checkers.from(List<int> board, this.side, {this.quiet = 0}) : b = List.of(board);

  final List<int> b;
  int side = 0;

  /// Halbzüge ohne Schlagen oder Männerzug.
  int quiet = 0;

  final List<String> _keys = [];

  /// Nur für echte Partien: merkt Stellungen für die dreifache Wiederholung.
  bool trackHistory = false;

  Checkers clone() => Checkers.from(b, side, quiet: quiet);

  static bool _inRange(int f, int r) => f >= 0 && f < 8 && r >= 0 && r < 8;
  static bool _isKing(int p) => p == 2 || p == 4;
  bool _own(int p) => p != 0 && ((p - 1) >> 1) == side;
  bool _enemy(int p) => p != 0 && ((p - 1) >> 1) != side;

  List<CMove> legalMoves() {
    final caps = <CMove>[];
    for (var sq = 0; sq < 64; sq++) {
      final p = b[sq];
      if (!_own(p)) continue;
      b[sq] = 0;
      _jumps(sq, _isKing(p), [sq], [], caps);
      b[sq] = p;
    }
    if (caps.isNotEmpty) return caps;
    final out = <CMove>[];
    for (var sq = 0; sq < 64; sq++) {
      final p = b[sq];
      if (!_own(p)) continue;
      final f = sq & 7, r = sq >> 3;
      if (_isKing(p)) {
        for (final d in _dirs) {
          var nf = f + d[0], nr = r + d[1];
          while (_inRange(nf, nr) && b[nr * 8 + nf] == 0) {
            out.add(CMove([sq, nr * 8 + nf], const []));
            nf += d[0];
            nr += d[1];
          }
        }
      } else {
        final nr = r + (side == 0 ? 1 : -1);
        for (final df in const [-1, 1]) {
          final nf = f + df;
          if (_inRange(nf, nr) && b[nr * 8 + nf] == 0) out.add(CMove([sq, nr * 8 + nf], const []));
        }
      }
    }
    return out;
  }

  void _jumps(int cur, bool king, List<int> path, List<int> taken, List<CMove> out) {
    var found = false;
    final f0 = cur & 7, r0 = cur >> 3;
    for (final d in _dirs) {
      var f = f0 + d[0], r = r0 + d[1];
      if (king) {
        while (_inRange(f, r) && b[r * 8 + f] == 0) {
          f += d[0];
          r += d[1];
        }
      }
      if (!_inRange(f, r)) continue;
      final s1 = r * 8 + f;
      if (!_enemy(b[s1]) || taken.contains(s1)) continue;
      var lf = f + d[0], lr = r + d[1];
      while (_inRange(lf, lr) && b[lr * 8 + lf] == 0) {
        found = true;
        _jumps(lr * 8 + lf, king, [...path, lr * 8 + lf], [...taken, s1], out);
        if (!king) break;
        lf += d[0];
        lr += d[1];
      }
    }
    if (!found && taken.isNotEmpty) out.add(CMove(path, taken));
  }

  void apply(CMove m) {
    final p = b[m.from];
    b[m.from] = 0;
    for (final t in m.taken) {
      b[t] = 0;
    }
    var np = p;
    if (p == 1 && (m.to >> 3) == 7) np = 2;
    if (p == 3 && (m.to >> 3) == 0) np = 4;
    b[m.to] = np;
    quiet = (m.isCapture || !_isKing(p)) ? 0 : quiet + 1;
    side ^= 1;
    if (trackHistory) _keys.add('${b.join()}$side');
  }

  int get repeats => _keys.isEmpty ? 0 : _keys.where((k) => k == _keys.last).length;

  CheckersResult result() {
    if (legalMoves().isEmpty) return side == 0 ? CheckersResult.blackWins : CheckersResult.whiteWins;
    if (quiet >= 80 || repeats >= 3) return CheckersResult.draw;
    return CheckersResult.ongoing;
  }

  int get whiteCount => b.where((p) => p == 1 || p == 2).length;
  int get blackCount => b.where((p) => p == 3 || p == 4).length;
}

// ---------------------------------------------------------------- Computergegner

class _Timeout implements Exception {}

class _Ai {
  _Ai(this.limitMs) {
    sw.start();
  }

  final int limitMs;
  final sw = Stopwatch();
  var nodes = 0;

  int eval(Checkers g) {
    var s = 0;
    for (var sq = 0; sq < 64; sq++) {
      final p = g.b[sq];
      if (p == 0) continue;
      final f = sq & 7, r = sq >> 3;
      final centre = 3 - ((f - 3.5).abs().floor());
      switch (p) {
        case 1:
          s += 100 + r * 6 + centre * 2 + (r == 0 ? 8 : 0);
        case 2:
          s += 340 + centre * 3;
        case 3:
          s -= 100 + (7 - r) * 6 + centre * 2 + (r == 7 ? 8 : 0);
        case 4:
          s -= 340 + centre * 3;
      }
    }
    return g.side == 0 ? s : -s;
  }

  int search(Checkers g, int depth, int alpha, int beta, int ply) {
    if ((++nodes & 511) == 0 && sw.elapsedMilliseconds > limitMs) throw _Timeout();
    final moves = g.legalMoves();
    if (moves.isEmpty) return -10000 + ply;
    if (depth <= 0 && (!moves.first.isCapture || ply > 20)) return eval(g);
    // Schlagzüge zuerst, längere zuerst.
    if (moves.length > 1) moves.sort((a, b) => b.taken.length.compareTo(a.taken.length));
    for (final m in moves) {
      final c = g.clone()..apply(m);
      final s = -search(c, depth - 1, -beta, -alpha, ply + 1);
      if (s >= beta) return beta;
      if (s > alpha) alpha = s;
    }
    return alpha;
  }
}

/// Bester Zug als Feldliste (Start … Ziel), oder null ohne Zug. [level]: 1 leicht, 2 mittel, 3 schwer.
List<int>? checkersBestMove(List<int> board, int side, int level, {int? seed}) {
  final g = Checkers.from(board, side);
  final moves = g.legalMoves();
  if (moves.isEmpty) return null;
  if (moves.length == 1) return moves.first.path;
  final rnd = Random(seed);
  final ai = _Ai(level <= 1 ? 600 : (level == 2 ? 1200 : 3000));
  if (level <= 1) {
    final scored = <(int, CMove)>[];
    for (final m in moves) {
      final c = g.clone()..apply(m);
      int v;
      try {
        v = -ai.search(c, 1, -100000, 100000, 1);
      } on _Timeout {
        v = -100000;
      }
      scored.add((v, m));
    }
    final best = scored.map((e) => e.$1).reduce(max);
    final near = scored.where((e) => e.$1 >= best - 60).toList();
    return near[rnd.nextInt(near.length)].$2.path;
  }
  final maxDepth = level == 2 ? 6 : 10;
  CMove best = moves.first;
  try {
    for (var d = 1; d <= maxDepth; d++) {
      var alpha = -100000;
      CMove? depthBest;
      final ordered = [best, ...moves.where((m) => m != best)];
      for (final m in ordered) {
        final c = g.clone()..apply(m);
        final v = -ai.search(c, d - 1, -100000, -alpha, 1);
        if (v > alpha || depthBest == null) {
          alpha = v;
          depthBest = m;
        }
      }
      best = depthBest!;
      if (alpha > 9000) break;
    }
  } on _Timeout {
    // bester Zug der letzten fertigen Tiefe
  }
  return best.path;
}

Future<List<int>?> checkersBestMoveAsync(List<int> board, int side, int level) => Isolate.run(() => checkersBestMove(board, side, level));
