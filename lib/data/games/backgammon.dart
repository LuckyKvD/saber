import 'dart:isolate';
import 'dart:math';

/// Backgammon ohne Doppelwürfel. Seite 0 = Weiß, 1 = Schwarz.
/// Feld 0..23 entspricht Punkt 1..24. Weiß zieht von 24 nach 1 (Heimfeld 1–6), Schwarz von 1 nach 24 (Heimfeld 19–24).
const bgBar = 24;
const bgOff = 25;

class BgMove {
  const BgMove(this.from, this.to, this.die);

  /// Quellfeld 0..23 oder [bgBar].
  final int from;

  /// Zielfeld 0..23 oder [bgOff].
  final int to;
  final int die;

  int get code => from * 1000 + to * 10 + die;

  static BgMove decode(int c) => BgMove(c ~/ 1000, (c % 1000) ~/ 10, c % 10);

  @override
  bool operator ==(Object other) => other is BgMove && other.from == from && other.to == to && other.die == die;

  @override
  int get hashCode => code;

  @override
  String toString() => '$from>$to($die)';
}

/// Ein vollständiger Zug (alle Würfel gespielt) und die Stellung danach.
class BgSeq {
  BgSeq(this.moves, this.after);

  final List<BgMove> moves;
  final Backgammon after;
}

class _Snap {
  _Snap(this.pts, this.bar, this.off, this.rem);

  final List<int> pts;
  final List<int> bar;
  final List<int> off;
  final List<int> rem;
}

class Backgammon {
  Backgammon({List<int>? pts, List<int>? bar, List<int>? off, this.turn = 0, List<int>? dice, List<int>? rem, this.rolled = false})
    : pts = pts ?? List<int>.filled(24, 0),
      bar = bar ?? [0, 0],
      off = off ?? [0, 0],
      dice = dice ?? [],
      rem = rem ?? [];

  factory Backgammon.start() {
    final p = List<int>.filled(24, 0);
    // Weiß: 24-Punkt 2, 13-Punkt 5, 8-Punkt 3, 6-Punkt 5. Schwarz spiegelbildlich.
    p[23] = 2;
    p[12] = 5;
    p[7] = 3;
    p[5] = 5;
    p[0] = -2;
    p[11] = -5;
    p[16] = -3;
    p[18] = -5;
    return Backgammon(pts: p);
  }

  final List<int> pts;
  final List<int> bar;
  final List<int> off;
  int turn;

  /// Gewürfelte Augen (bei Pasch viermal derselbe Wert) und die noch nicht gespielten.
  List<int> dice;
  List<int> rem;
  bool rolled;

  /// Sieger (0/1) oder null; [winPoints] 1 einfach, 2 Gammon, 3 Backgammon.
  int? winner;
  int winPoints = 1;

  final List<_Snap> _hist = [];

  bool get canUndo => _hist.isNotEmpty;

  Backgammon clone() {
    final c = Backgammon(pts: List.of(pts), bar: List.of(bar), off: List.of(off), turn: turn, dice: List.of(dice), rem: List.of(rem), rolled: rolled);
    c.winner = winner;
    c.winPoints = winPoints;
    return c;
  }

  int _sg(int s) => s == 0 ? 1 : -1;

  /// Anzahl eigener Steine auf Feld [i].
  int count(int s, int i) {
    final v = pts[i] * _sg(s);
    return v > 0 ? v : 0;
  }

  bool _open(int s, int t) => pts[t] * _sg(s) > -2;

  bool allHome(int s) {
    if (bar[s] > 0) return false;
    for (var i = 0; i < 24; i++) {
      if (count(s, i) > 0 && !(s == 0 ? i <= 5 : i >= 18)) return false;
    }
    return true;
  }

  /// Augenzahl, die [s] noch bis zum Ausspielen braucht.
  int pip(int s) {
    var p = bar[s] * 25;
    for (var i = 0; i < 24; i++) {
      p += count(s, i) * (s == 0 ? i + 1 : 24 - i);
    }
    return p;
  }

  /// Alle einzelnen Steine, die mit einem Würfelwert gezogen werden dürfen (ohne Regel „möglichst alle Würfel“).
  List<BgMove> _steps() {
    final s = turn;
    final dir = s == 0 ? -1 : 1;
    final out = <BgMove>[];
    for (final d in rem.toSet()) {
      if (bar[s] > 0) {
        final e = s == 0 ? 24 - d : d - 1;
        if (_open(s, e)) out.add(BgMove(bgBar, e, d));
        continue;
      }
      final home = allHome(s);
      for (var f = 0; f < 24; f++) {
        if (count(s, f) == 0) continue;
        final t = f + dir * d;
        if (t >= 0 && t <= 23) {
          if (_open(s, t)) out.add(BgMove(f, t, d));
        } else if (home) {
          final pipF = s == 0 ? f + 1 : 24 - f;
          var ok = d == pipF;
          if (!ok && d > pipF) {
            ok = true;
            for (var g = 0; g < 24; g++) {
              if (count(s, g) > 0 && (s == 0 ? g > f : g < f)) {
                ok = false;
                break;
              }
            }
          }
          if (ok) out.add(BgMove(f, bgOff, d));
        }
      }
    }
    return out;
  }

  /// Zug ausführen (ohne Regelprüfung, ohne Zugwechsel). Gibt true zurück, wenn ein Stein geschlagen wurde.
  bool step(BgMove m) {
    final s = turn;
    final sg = _sg(s);
    var hit = false;
    if (m.from == bgBar) {
      bar[s]--;
    } else {
      pts[m.from] -= sg;
    }
    if (m.to == bgOff) {
      off[s]++;
    } else {
      if (pts[m.to] == -sg) {
        pts[m.to] = 0;
        bar[1 - s]++;
        hit = true;
      }
      pts[m.to] += sg;
    }
    rem.remove(m.die);
    return hit;
  }

  String _key() => '${pts.join(',')}|$bar|$off|${(List.of(rem)..sort()).join()}';

  /// Alle erlaubten vollständigen Züge (Regeln: möglichst viele Würfel, sonst der größere).
  List<BgSeq> fullTurns() {
    final leaves = <BgSeq>[];
    final seen = <String>{};
    void go(Backgammon st, List<BgMove> path) {
      if (!seen.add(st._key())) return;
      final mv = st._steps();
      if (mv.isEmpty) {
        leaves.add(BgSeq(path, st));
        return;
      }
      for (final m in mv) {
        final c = st.clone();
        c.step(m);
        go(c, [...path, m]);
      }
    }

    go(clone(), const []);
    var best = 0;
    for (final l in leaves) {
      best = max(best, l.moves.length);
    }
    var res = [for (final l in leaves) if (l.moves.length == best) l];
    if (best == 1 && rem.toSet().length == 2) {
      final big = rem.reduce(max);
      final withBig = [for (final l in res) if (l.moves.first.die == big) l];
      if (withBig.isNotEmpty) res = withBig;
    }
    return res;
  }

  /// Erlaubte nächste Einzelzüge in der aktuellen Lage (Regeln: möglichst viele Würfel, sonst der größere).
  /// Die Würfel dürfen in beliebiger Reihenfolge gespielt werden. Deshalb wird für jeden ersten Zug einzeln
  /// geprüft, ob danach noch die größtmögliche Zahl an Würfeln spielbar ist (und nicht über fullTurns, das
  /// gleiche Endstellungen nur einmal und damit nur mit einer Reihenfolge führt).
  List<BgMove> legalMoves() {
    if (!rolled || rem.isEmpty || winner != null) return [];
    final memo = <String, int>{};
    int depth(Backgammon st) {
      final k = st._key();
      final known = memo[k];
      if (known != null) return known;
      var d = 0;
      for (final m in st._steps()) {
        final c = st.clone();
        c.step(m);
        d = max(d, 1 + depth(c));
      }
      return memo[k] = d;
    }

    final firsts = _steps();
    if (firsts.isEmpty) return [];
    final scored = <(BgMove, int)>[];
    var best = 0;
    for (final m in firsts) {
      final c = clone();
      c.step(m);
      final d = 1 + depth(c);
      scored.add((m, d));
      best = max(best, d);
    }
    var out = [for (final e in scored) if (e.$2 == best) e.$1];
    if (best == 1 && rem.toSet().length == 2) {
      final big = rem.reduce(max);
      final withBig = [for (final m in out) if (m.die == big) m];
      if (withBig.isNotEmpty) out = withBig;
    }
    return out;
  }

  void setDice(int a, int b) {
    dice = a == b ? [a, a, a, a] : [a, b];
    rem = List.of(dice);
    rolled = true;
    _hist.clear();
  }

  void roll(Random r) => setDice(r.nextInt(6) + 1, r.nextInt(6) + 1);

  /// Eröffnungswurf: jeder würfelt einen Würfel, der Höhere beginnt mit beiden Augen. Gibt (Weiß, Schwarz) zurück.
  (int, int) opening(Random r) {
    var a = 0;
    var b = 0;
    while (a == b) {
      a = r.nextInt(6) + 1;
      b = r.nextInt(6) + 1;
    }
    turn = a > b ? 0 : 1;
    setDice(a, b);
    return (a, b);
  }

  /// Zug ausführen und, wenn nichts mehr zu ziehen ist, den Zug beenden. Gibt zurück, ob geschlagen wurde.
  bool play(BgMove m) {
    _hist.add(_Snap(List.of(pts), List.of(bar), List.of(off), List.of(rem)));
    final hit = step(m);
    if (off[turn] == 15) {
      _finishGame();
      return hit;
    }
    if (rem.isEmpty || legalMoves().isEmpty) endTurn();
    return hit;
  }

  void _finishGame() {
    final w = turn;
    final l = 1 - w;
    winner = w;
    winPoints = 1;
    if (off[l] == 0) {
      winPoints = 2;
      var back = bar[l] > 0;
      for (var i = 0; i < 24 && !back; i++) {
        if (count(l, i) > 0 && (w == 0 ? i <= 5 : i >= 18)) back = true;
      }
      if (back) winPoints = 3;
    }
    rem = [];
    rolled = false;
  }

  void endTurn() {
    turn = 1 - turn;
    rem = [];
    rolled = false;
    _hist.clear();
  }

  /// Letzten Einzelzug des laufenden Zugs zurücknehmen.
  bool undo() {
    if (_hist.isEmpty || winner != null) return false;
    final h = _hist.removeLast();
    for (var i = 0; i < 24; i++) {
      pts[i] = h.pts[i];
    }
    bar
      ..[0] = h.bar[0]
      ..[1] = h.bar[1];
    off
      ..[0] = h.off[0]
      ..[1] = h.off[1];
    rem = List.of(h.rem);
    return true;
  }

  Map<String, dynamic> toJson() => {'p': pts, 'b': bar, 'o': off, 't': turn, 'd': dice, 'r': rem, 'ro': rolled, if (winner != null) 'w': winner, 'wp': winPoints};

  static Backgammon? fromJson(Object? o) {
    if (o is! Map) return null;
    try {
      List<int> ints(Object? v, int n) {
        final l = [for (final e in v as List) (e as num).toInt()];
        if (n > 0 && l.length != n) throw const FormatException();
        return l;
      }

      final g = Backgammon(
        pts: ints(o['p'], 24),
        bar: ints(o['b'], 2),
        off: ints(o['o'], 2),
        turn: (o['t'] as num).toInt() == 1 ? 1 : 0,
        dice: ints(o['d'], 0),
        rem: ints(o['r'], 0),
        rolled: o['ro'] == true,
      );
      if (o['w'] is num) g.winner = (o['w'] as num).toInt();
      if (o['wp'] is num) g.winPoints = (o['wp'] as num).toInt().clamp(1, 3).toInt();
      return g;
    } on Object {
      return null;
    }
  }

  /// Punktbezeichnung aus Sicht des ziehenden Spielers (für die Zugliste).
  String pointName(int side, int idx) {
    if (idx == bgBar) return 'Bar';
    if (idx == bgOff) return 'Aus';
    return '${side == 0 ? idx + 1 : 24 - idx}';
  }

  String label(int side, List<BgMove> moves, List<int> dice) {
    final d = dice.length == 4 ? '${dice[0]}${dice[0]} (Pasch)' : dice.join('-');
    if (moves.isEmpty) return '$d: kein Zug';
    return '$d: ${[for (final m in moves) '${pointName(side, m.from)}/${pointName(side, m.to)}'].join(' ')}';
  }
}

/// Bewertung einer Stellung aus Sicht von [s] (größer = besser für [s]).
double bgEval(Backgammon b, int s) {
  final o = 1 - s;
  var v = (b.pip(o) - b.pip(s)).toDouble();
  v += (b.off[s] - b.off[o]) * 4;
  v += (b.bar[o] - b.bar[s]) * 14;
  // Kontakt: Gibt es noch Steine, die aneinander vorbei müssen?
  var maxW = b.bar[0] > 0 ? 24 : -1;
  var minB = b.bar[1] > 0 ? -1 : 24;
  for (var i = 0; i < 24; i++) {
    if (b.pts[i] > 0) maxW = max(maxW, i);
    if (b.pts[i] < 0) minB = min(minB, i);
  }
  final contact = minB < maxW;
  var run = 0;
  var bestRun = 0;
  for (var k = 0; k < 24; k++) {
    final i = s == 0 ? k : 23 - k; // aus Sicht von s von Punkt 1 (Heim) aufwärts
    final c = b.count(s, i);
    final rp = k + 1;
    if (c >= 2) {
      v += 3;
      if (rp <= 6) v += 2;
      if (rp == 4 || rp == 5 || rp == 7) v += 2;
      if (c > 5) v -= (c - 5) * 2;
      run++;
      bestRun = max(bestRun, run);
    } else {
      run = 0;
    }
    if (c == 1 && contact) {
      // Wie viele gegnerische Steine können den Einzelstein treffen?
      var direct = 0;
      var indirect = 0;
      void check(int d) {
        if (d >= 1 && d <= 6) {
          direct++;
        } else if (d > 6 && d <= 12) {
          indirect++;
        }
      }

      if (b.bar[o] > 0) check(o == 0 ? 24 - i : i + 1);
      for (var j = 0; j < 24; j++) {
        if (b.count(o, j) == 0) continue;
        check(o == 0 ? j - i : i - j);
      }
      final prob = direct > 0 ? min(0.6, 0.15 + 0.07 * direct) : (indirect > 0 ? 0.08 : 0.0);
      v -= prob * (25 - rp + 6);
    }
  }
  if (contact && bestRun >= 3) v += bestRun * bestRun * 1.5;
  // Wer schon sicher vorbei ist, soll keine Steine im eigenen Anfangsfeld horten.
  if (!contact) v += (b.off[s] - b.off[o]) * 2;
  return v;
}

/// Computerzug: Stufe 1 überwiegend zufällig, 2 gierig nach Bewertung, 3 mit Vorausschau auf die Antworten des Gegners.
List<BgMove> bgChoose(Backgammon b, int level, Random rng) {
  final seqs = b.fullTurns();
  if (seqs.isEmpty) return const [];
  if (seqs.length == 1) return seqs.first.moves;
  final s = b.turn;
  if (level <= 1 && rng.nextDouble() < 0.7) return seqs[rng.nextInt(seqs.length)].moves;
  final scored = [for (final q in seqs) (q, bgEval(q.after, s) + (level == 2 ? (rng.nextDouble() - 0.5) * 3 : 0.0))];
  scored.sort((x, y) => y.$2.compareTo(x.$2));
  if (level < 3) return scored.first.$1.moves;
  final top = scored.take(6).toList();
  var bestV = double.negativeInfinity;
  var best = top.first.$1;
  for (final c in top) {
    final after = c.$1.after;
    var total = 0.0;
    var weight = 0;
    for (var x = 1; x <= 6; x++) {
      for (var y = x; y <= 6; y++) {
        final w = x == y ? 1 : 2;
        final opp = after.clone()
          ..turn = 1 - s
          ..winner = null;
        if (after.off[s] == 15) {
          total += w * 1000.0;
          weight += w;
          continue;
        }
        opp.setDice(x, y);
        var bestOpp = double.negativeInfinity;
        Backgammon? pos;
        for (final q in opp.fullTurns()) {
          final e = bgEval(q.after, 1 - s);
          if (e > bestOpp) {
            bestOpp = e;
            pos = q.after;
          }
        }
        total += w * bgEval(pos ?? after, s);
        weight += w;
      }
    }
    final v = total / weight;
    if (v > bestV) {
      bestV = v;
      best = c.$1;
    }
  }
  return best.moves;
}

/// Wie [bgChoose], rechnet in einem eigenen Isolate. Zustand und Ergebnis als einfache Daten.
Future<List<int>> bgChooseAsync(Map<String, dynamic> state, int level) => Isolate.run(() {
  final g = Backgammon.fromJson(state);
  if (g == null) return <int>[];
  return [for (final m in bgChoose(g, level, Random())) m.code];
});
