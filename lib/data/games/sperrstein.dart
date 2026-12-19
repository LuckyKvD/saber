import 'dart:math';

/// Brett von Sperrstein: ein Wegenetz aus sechs Bahnen mit Querwegen, oben das Ziel.
///
/// Koordinaten: `x` 0..10 von links, `y` 0..12 von unten (Reihe 0 = unterste Bahn, Reihe 12 = Ziel).
/// Bahnen liegen in den geraden Reihen 0 bis 10, die Querwege in den ungeraden Reihen 1 bis 9.
/// Reihe 11 ist das Tor, Reihe 12 das Ziel.
class SperrBoard {
  SperrBoard._(this.xy, this.adj, this._index, this.goal, this.gate, this.start, this.dist, this.maxDist);

  factory SperrBoard() {
    final xy = <(int, int)>[];
    final index = <int, int>{};
    void add(int x, int y) {
      index[y * 16 + x] = xy.length;
      xy.add((x, y));
    }

    for (var y = 0; y <= 12; y++) {
      if (y <= 10 && y.isEven) {
        for (var x = 0; x < cols; x++) {
          add(x, y);
        }
      } else if (y <= 9) {
        // Querwege: Reihen 1, 5, 9 auf geraden Spalten, Reihen 3 und 7 auf ungeraden.
        final first = y % 4 == 1 ? 0 : 1;
        for (var x = first; x < cols; x += 2) {
          add(x, y);
        }
      } else {
        add(5, y); // Tor (11) und Ziel (12)
      }
    }
    final adj = List.generate(xy.length, (_) => <int>[]);
    for (var i = 0; i < xy.length; i++) {
      final (x, y) = xy[i];
      final right = index[y * 16 + x + 1];
      final up = index[(y + 1) * 16 + x];
      if (right != null) {
        adj[i].add(right);
        adj[right].add(i);
      }
      if (up != null) {
        adj[i].add(up);
        adj[up].add(i);
      }
    }
    final goal = index[12 * 16 + 5]!;
    final gate = index[11 * 16 + 5]!;
    final start = [for (final x in const [0, 2, 8, 10]) index[x]!];
    final dist = <List<int>>[];
    for (var s = 0; s < xy.length; s++) {
      final d = List.filled(xy.length, -1);
      d[s] = 0;
      final queue = <int>[s];
      for (var q = 0; q < queue.length; q++) {
        final n = queue[q];
        for (final m in adj[n]) {
          if (d[m] < 0) {
            d[m] = d[n] + 1;
            queue.add(m);
          }
        }
      }
      dist.add(d);
    }
    var maxDist = 0;
    for (final s in start) {
      maxDist = max(maxDist, dist[s][goal] + 1);
    }
    return SperrBoard._(xy, adj, index, goal, gate, start, dist, maxDist);
  }

  static const cols = 11;
  static const rows = 13;

  /// Lage (x, y) je Feld.
  final List<(int, int)> xy;

  /// Nachbarfelder je Feld.
  final List<List<int>> adj;
  final Map<int, int> _index;

  final int goal;

  /// Das Feld direkt vor dem Ziel.
  final int gate;

  /// Startfeld je Sitz (unterste Reihe: ganz links, zweites, vorletztes und ganz rechts).
  final List<int> start;

  /// Kürzeste Wege zwischen allen Feldern (Anzahl Schritte).
  final List<List<int>> dist;

  /// Größte Entfernung vom Haus bis ins Ziel (Haus zählt als ein Schritt).
  final int maxDist;

  /// Feld an der Stelle (x, y) oder -1.
  int at(int x, int y) => _index[y * 16 + x] ?? -1;
}

/// Das Brett (wird beim ersten Zugriff gebaut).
final SperrBoard sperrBoard = SperrBoard();

/// Ausgangsstellung der Sperrsteine.
const _startBarriers = <(int, int)>[(5, 2), (2, 4), (8, 4), (0, 6), (5, 6), (10, 6), (3, 8), (7, 8), (5, 10)];

/// Sperrstein: Brettspiel für 2 bis 4, vier Figuren je Farbe. Wer als Erster mit einer Figur das Ziel erreicht, gewinnt.
///
/// Figurenstand: -1 = im Haus, sonst die Nummer des Feldes auf dem Brett.
class Sperrstein {
  Sperrstein(this.seats, {int? seed, List<String>? names}) : _rnd = Random(seed), names = names ?? ['Rot', 'Blau', 'Gelb', 'Grün'] {
    assert(seats.length >= 2 && seats.length <= 4);
    // Zufälliger Startspieler: wer anfängt, hat sonst einen kleinen Vorteil.
    turn = seats[_rnd.nextInt(seats.length)];
    for (final c in _startBarriers) {
      barriers.add(sperrBoard.at(c.$1, c.$2));
    }
  }

  Sperrstein._restore(this.seats, this.names, int? seed) : _rnd = Random(seed);

  /// Sitze, die mitspielen, in Zugreihenfolge (0 Rot, 1 Blau, 2 Gelb, 3 Grün).
  final List<int> seats;
  final List<String> names;
  final Random _rnd;

  /// pos[sitz][figur]
  final List<List<int>> pos = List.generate(4, (_) => List.filled(4, -1));

  /// Felder mit einem Sperrstein.
  final Set<int> barriers = {};

  late int turn;

  /// Gewürfelte Zahl, solange der Spieler noch ziehen muss (sonst null).
  int? roll;

  /// Figuren, die mit der gewürfelten Zahl ziehen dürfen.
  List<int> options = [];

  /// Der Spieler am Zug hat einen Sperrstein genommen und muss ihn jetzt setzen.
  bool placing = false;

  int? winner;

  /// Stärke des Computers: 1 leicht, 2 mittel, 3 schwer.
  int level = 2;

  String note = '';

  /// Letzter Zug: Sitz, Figur, von, nach.
  List<int>? lastMove;

  /// Feld, auf das zuletzt ein Sperrstein gesetzt wurde.
  int? lastPlaced;

  bool get over => winner != null;

  int _nextSeat(int s) => seats[(seats.indexOf(s) + 1) % seats.length];

  /// Entfernung einer Figur bis ins Ziel (im Haus: Weg zum Startfeld mitgezählt).
  int distToGoal(int seat, int p) => p == -1 ? sperrBoard.dist[sperrBoard.start[seat]][sperrBoard.goal] + 1 : sperrBoard.dist[p][sperrBoard.goal];

  bool _ownAt(int seat, int node, int except) {
    for (var i = 0; i < 4; i++) {
      if (i != except && pos[seat][i] == node) return true;
    }
    return false;
  }

  /// Felder, auf die Figur [piece] mit [r] Schritten ziehen darf (Standard: Spieler am Zug, gewürfelte Zahl).
  /// Man zieht genau [r] Felder weit, ohne ein Feld zweimal zu betreten, darf Figuren überspringen,
  /// aber keinen Sperrstein; auf einem Sperrstein darf man nur genau landen. Auf eigenen Figuren darf man nicht landen.
  List<int> targets(int piece, [int? r, int? seat]) {
    final s = seat ?? turn;
    final steps = r ?? roll;
    if (steps == null || steps < 1) return [];
    final b = sperrBoard;
    final from = pos[s][piece];
    final out = <int>{};
    final visited = <int>{};
    void dfs(int node, int left) {
      if (left == 0) {
        if (!_ownAt(s, node, piece)) out.add(node);
        return;
      }
      for (final n in b.adj[node]) {
        if (visited.contains(n)) continue;
        if (left > 1 && barriers.contains(n)) continue;
        visited.add(n);
        dfs(n, left - 1);
        visited.remove(n);
      }
    }

    if (from == -1) {
      final st = b.start[s];
      if (steps > 1 && barriers.contains(st)) return [];
      visited.add(st);
      dfs(st, steps - 1);
    } else {
      visited.add(from);
      dfs(from, steps);
    }
    return out.toList()..sort();
  }

  List<int> _optionsFor(int seat, int r) => [for (var i = 0; i < 4; i++) if (targets(i, r, seat).isNotEmpty) i];

  /// Würfeln. Ist [options] danach leer, muss [skip] aufgerufen werden.
  int rollDie({int? force}) {
    assert(!over && roll == null && !placing);
    final r = force ?? _rnd.nextInt(6) + 1;
    roll = r;
    options = _optionsFor(turn, r);
    note = '${names[turn]} würfelt $r.';
    return r;
  }

  /// Kein Zug möglich: der Nächste ist dran.
  void skip() {
    assert(roll != null && options.isEmpty);
    final r = roll!;
    roll = null;
    options = [];
    lastMove = null;
    note = '${names[turn]} würfelt $r und kann nicht ziehen.';
    turn = _nextSeat(turn);
  }

  /// Figur [piece] des Spielers am Zug auf das Feld [to] ziehen.
  void move(int piece, int to) {
    assert(roll != null && targets(piece).contains(to));
    final seat = turn;
    final from = pos[seat][piece];
    pos[seat][piece] = to;
    lastMove = [seat, piece, from, to];
    lastPlaced = null;
    var msg = from == -1 ? '${names[seat]} setzt eine Figur ein.' : '${names[seat]} zieht.';
    for (final other in seats) {
      if (other == seat) continue;
      for (var j = 0; j < 4; j++) {
        if (pos[other][j] == to) {
          pos[other][j] = -1;
          msg = '${names[seat]} schlägt eine Figur von ${names[other]}!';
        }
      }
    }
    roll = null;
    options = [];
    if (to == sperrBoard.goal) {
      winner = seat;
      note = '${names[seat]} hat gewonnen!';
      return;
    }
    if (barriers.remove(to)) {
      if (freeSpots().isNotEmpty) {
        placing = true;
        note = '$msg ${names[seat]} nimmt einen Sperrstein und setzt ihn neu.';
        return;
      }
    }
    note = msg;
    turn = _nextSeat(seat);
  }

  /// Felder, auf die ein genommener Sperrstein gesetzt werden darf: frei, nicht in der untersten Reihe, nicht das Ziel.
  List<int> freeSpots() {
    final b = sperrBoard;
    final occupied = <int>{
      for (final s in seats)
        for (final p in pos[s])
          if (p >= 0) p,
    };
    return [
      for (var n = 0; n < b.xy.length; n++)
        if (b.xy[n].$2 > 0 && n != b.goal && !barriers.contains(n) && !occupied.contains(n)) n,
    ];
  }

  /// Genommenen Sperrstein auf [node] setzen; danach ist der Nächste dran.
  void place(int node) {
    assert(placing && freeSpots().contains(node));
    barriers.add(node);
    placing = false;
    lastPlaced = node;
    note = '${names[turn]} setzt einen Sperrstein.';
    turn = _nextSeat(turn);
  }

  /// Zug des Computers: (Figur, Zielfeld) aus [options].
  (int, int) aiMove() {
    final seat = turn;
    final b = sperrBoard;
    final all = <(int, int)>[];
    for (final i in options) {
      // Figuren im Haus sind gleichwertig: nur die erste zählt.
      if (pos[seat][i] == -1 && pos[seat].indexOf(-1) != i) continue;
      for (final t in targets(i)) {
        all.add((i, t));
      }
    }
    for (final m in all) {
      if (m.$2 == b.goal) return m;
    }
    if (level <= 1 && _rnd.nextDouble() < 0.6) return all[_rnd.nextInt(all.length)];
    var best = all.first;
    var bestScore = -1e9;
    for (final m in all) {
      final i = m.$1, to = m.$2;
      final from = pos[seat][i];
      var score = _rnd.nextDouble() * (level >= 3 ? 0.5 : 3.0);
      score += (distToGoal(seat, from) - b.dist[to][b.goal]) * 2.0;
      score += (b.maxDist - distToGoal(seat, from)) * 0.3;
      for (final o in seats) {
        if (o == seat) continue;
        for (var j = 0; j < 4; j++) {
          if (pos[o][j] == to) score += (level >= 3 ? 60 : 40) + (b.maxDist - b.dist[to][b.goal]) * 3;
        }
      }
      if (barriers.contains(to)) score += 10;
      if (level >= 3) {
        var threats = 0;
        for (final o in seats) {
          if (o == seat) continue;
          for (var j = 0; j < 4; j++) {
            final p = pos[o][j];
            if (p < 0) continue;
            final d = b.dist[p][to];
            if (d >= 1 && d <= 6) threats++;
          }
        }
        score -= 8 * min(threats, 2);
      }
      if (score > bestScore) {
        bestScore = score;
        best = m;
      }
    }
    return best;
  }

  /// Feld, auf das der Computer den genommenen Sperrstein setzt: möglichst vor die vorderste gegnerische Figur.
  int aiPlace() {
    final spots = freeSpots();
    if (level <= 1) return spots[_rnd.nextInt(spots.length)];
    final b = sperrBoard;
    var best = spots.first;
    var bestScore = -1e9;
    for (final v in spots) {
      var score = _rnd.nextDouble() * 0.5;
      for (final o in seats) {
        for (var j = 0; j < 4; j++) {
          final p = pos[o][j];
          final node = p == -1 ? b.start[o] : p;
          final d = b.dist[node][v];
          if (d < 1) continue;
          if (d + b.dist[v][b.goal] != b.dist[node][b.goal]) continue;
          var w = (b.maxDist - b.dist[node][b.goal] + 1).toDouble();
          if (p == -1) w *= 0.3;
          final f = (d <= 6 ? 1.6 : 0.8) / (1 + 0.08 * d);
          if (o == turn) {
            score -= w * f * (level >= 3 ? 0.9 : 0.25);
          } else {
            score += w * f;
          }
        }
      }
      if (score > bestScore) {
        bestScore = score;
        best = v;
      }
    }
    return best;
  }

  Map<String, dynamic> toJson() => {
    's': seats,
    'n': names,
    'p': [for (final p in pos) p],
    'b': barriers.toList()..sort(),
    't': turn,
    if (roll != null) 'r': roll,
    if (placing) 'pl': true,
    if (winner != null) 'w': winner,
    'no': note,
    'lv': level,
    if (lastMove != null) 'lm': lastMove,
    if (lastPlaced != null) 'lp': lastPlaced,
  };

  static Sperrstein? fromJson(Map<String, dynamic> j, {int? seed}) {
    try {
      final count = sperrBoard.xy.length;
      final seats = [for (final e in j['s'] as List) e as int];
      final names = [for (final e in j['n'] as List) e.toString()];
      if (seats.length < 2 || seats.length > 4 || names.length != 4) return null;
      if (seats.any((s) => s < 0 || s > 3)) return null;
      final g = Sperrstein._restore(seats, names, seed);
      final p = j['p'] as List;
      for (var s = 0; s < 4; s++) {
        for (var i = 0; i < 4; i++) {
          final v = (p[s] as List)[i] as int;
          if (v < -1 || v >= count) return null;
          g.pos[s][i] = v;
        }
      }
      for (final e in j['b'] as List) {
        final v = e as int;
        if (v < 0 || v >= count) return null;
        g.barriers.add(v);
      }
      g.turn = j['t'] as int;
      if (!seats.contains(g.turn)) return null;
      g.roll = j['r'] as int?;
      g.placing = j['pl'] == true;
      g.winner = j['w'] as int?;
      g.note = (j['no'] as String?) ?? '';
      g.level = ((j['lv'] as int?) ?? 2).clamp(1, 3).toInt();
      g.lastMove = j['lm'] == null ? null : [for (final e in j['lm'] as List) e as int];
      g.lastPlaced = j['lp'] as int?;
      if (g.roll != null && !g.placing) g.options = g._optionsFor(g.turn, g.roll!);
      if (g.placing && g.freeSpots().isEmpty) g.placing = false;
      return g;
    } on Object {
      return null;
    }
  }
}
