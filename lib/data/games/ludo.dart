import 'dart:math';

/// Ludo (Würfelspiel für 2–4 Spieler, 4 Figuren je Spieler) mit den üblichen Regeln:
/// Raus nur mit einer 6, nach einer 6 nochmal würfeln, ohne Figur auf dem Brett dreimal würfeln,
/// Startfeld freimachen, Schlagen schickt die Figur ins Haus, ins Ziel nur mit genauer Zahl.
///
/// Brett: 11 × 11 Felder, Umlauf mit 40 Feldern. Jeder Sitz (0 oben links, 1 oben rechts, 2 unten rechts,
/// 3 unten links) startet bei Umlauffeld `sitz * 10`.
/// Figurenstand: -1 = im Haus, 0..39 = Schritte ab dem eigenen Startfeld, 40..43 = Zielfeld (Zielgerade).
class Ludo {
  Ludo(this.seats, {int? seed, List<String>? names}) : _rnd = Random(seed), names = names ?? ['Rot', 'Blau', 'Gelb', 'Grün'] {
    assert(seats.length >= 2 && seats.length <= 4);
    turn = seats.first;
  }

  Ludo._restore(this.seats, this.names, int? seed) : _rnd = Random(seed);

  /// Sitze, die mitspielen, in Zugreihenfolge.
  final List<int> seats;
  final List<String> names;
  final Random _rnd;

  /// pos[sitz][figur]
  final List<List<int>> pos = List.generate(4, (_) => List.filled(4, -1));

  late int turn;

  /// Gewürfelte Zahl, solange der Spieler noch ziehen muss (sonst null).
  int? roll;

  /// Mögliche Figuren (Nummern) für die gewürfelte Zahl.
  List<int> options = [];

  /// Fehlversuche beim Würfeln ohne Figur auf dem Brett (max. 3 Würfe).
  int tries = 0;

  int? winner;

  /// Stärke des Computers: 1 leicht (oft planlos), 2 mittel, 3 schwer.
  int level = 2;

  /// Letzte Meldung (z. B. „Anna schlägt eine Figur von Ben.“).
  String note = '';

  /// Zug, der gerade ausgeführt wurde (für die Anzeige): Sitz, Figur, von, nach.
  List<int>? lastMove;

  bool get over => winner != null;

  /// Umlauffeld (0..39) einer Figur oder null im Haus / im Ziel.
  int? loopCell(int seat, int piece) {
    final p = pos[seat][piece];
    if (p < 0 || p > 39) return null;
    return (seat * 10 + p) % 40;
  }

  bool _allHome(int seat) => pos[seat].every((p) => p == -1);

  /// Alle Figuren, die nicht im Haus sind, liegen schon fest im Ziel (dann gelten auch 3 Würfe).
  bool _canOnlyWaitForSix(int seat) {
    for (var i = 0; i < 4; i++) {
      final p = pos[seat][i];
      if (p == -1) continue;
      // Ziel-Figuren, die vorn ganz durchgerückt sind, können nicht mehr ziehen.
      var packed = p >= 40;
      if (packed) {
        for (var q = p + 1; q <= 43; q++) {
          if (!pos[seat].contains(q)) {
            packed = false;
            break;
          }
        }
      }
      if (!packed) return false;
    }
    return true;
  }

  bool _ownAt(int seat, int p, {int except = -1}) {
    for (var i = 0; i < 4; i++) {
      if (i != except && pos[seat][i] == p) return true;
    }
    return false;
  }

  /// Figuren, die mit [r] ziehen dürfen (mit Pflicht zum Rausstellen und Startfeld-Freimachen).
  List<int> movesFor(int seat, int r) {
    final out = <int>[];
    for (var i = 0; i < 4; i++) {
      final p = pos[seat][i];
      if (p == -1) {
        if (r == 6 && !_ownAt(seat, 0)) out.add(i);
        continue;
      }
      final t = p + r;
      if (t > 43) continue;
      if (_ownAt(seat, t, except: i)) continue;
      var blocked = false;
      for (var q = max(p + 1, 40); q < t; q++) {
        if (_ownAt(seat, q, except: i)) blocked = true;
      }
      if (!blocked) out.add(i);
    }
    if (r == 6) {
      // Startfeld besetzt: diese Figur muss weg, wenn sie kann.
      for (var i = 0; i < 4; i++) {
        if (pos[seat][i] == 0 && out.contains(i) && pos[seat].contains(-1)) return [i];
      }
      final bringOut = [for (final i in out) if (pos[seat][i] == -1) i];
      if (bringOut.isNotEmpty) return bringOut;
    }
    return out;
  }

  /// Würfeln. Der Spieler am Zug muss danach, wenn [options] nicht leer ist, eine Figur ziehen, sonst [skip] aufrufen.
  int rollDie({int? force}) {
    assert(!over && roll == null);
    final r = force ?? _rnd.nextInt(6) + 1;
    roll = r;
    options = movesFor(turn, r);
    note = '${names[turn]} würfelt $r.';
    return r;
  }

  int _nextSeat(int s) {
    final i = seats.indexOf(s);
    return seats[(i + 1) % seats.length];
  }

  /// Kein Zug möglich: bei „nur Haus“ weiterwürfeln (bis zu dreimal), sonst ist der Nächste dran.
  void skip() {
    assert(roll != null && options.isEmpty);
    final r = roll!;
    roll = null;
    options = [];
    lastMove = null;
    if ((_allHome(turn) || _canOnlyWaitForSix(turn)) && tries < 2 && r != 6) {
      tries++;
      note = '${names[turn]} würfelt $r und darf nochmal (${tries + 1}. Versuch).';
      return;
    }
    tries = 0;
    turn = _nextSeat(turn);
  }

  /// Figur [piece] des Spielers am Zug ziehen.
  void move(int piece) {
    assert(roll != null && options.contains(piece));
    final r = roll!;
    final seat = turn;
    final from = pos[seat][piece];
    final to = from == -1 ? 0 : from + r;
    pos[seat][piece] = to;
    lastMove = [seat, piece, from, to];
    var msg = '${names[seat]} zieht.';
    if (from == -1) msg = '${names[seat]} setzt eine Figur ein.';
    final cell = loopCell(seat, piece);
    if (cell != null) {
      for (final other in seats) {
        if (other == seat) continue;
        for (var j = 0; j < 4; j++) {
          if (loopCell(other, j) == cell) {
            pos[other][j] = -1;
            msg = '${names[seat]} schlägt eine Figur von ${names[other]}!';
          }
        }
      }
    }
    if (to >= 40 && pos[seat].every((p) => p >= 40)) {
      winner = seat;
      msg = '${names[seat]} hat gewonnen!';
    }
    note = msg;
    roll = null;
    options = [];
    if (over) return;
    if (r == 6) {
      tries = 0; // nochmal würfeln
      return;
    }
    tries = 0;
    turn = _nextSeat(seat);
  }

  /// Wahl des Computers: Schlagen, Rausstellen und Ziel zuerst, gefährdete Figuren retten, Gefahren meiden.
  int aiChoose(List<int> opts) {
    final seat = turn;
    final r = roll!;
    // Leicht: in 6 von 10 Zügen eine zufällige erlaubte Figur.
    if (level <= 1 && opts.length > 1 && _rnd.nextDouble() < 0.6) return opts[_rnd.nextInt(opts.length)];
    final noise = level >= 3 ? 0.5 : 4.0;
    final hit = level >= 3 ? 140 : 100;
    final fear = level >= 3 ? 45 : 30;
    final rescue = level >= 3 ? 40 : 25;
    var best = opts.first;
    var bestScore = -1e9;
    for (final i in opts) {
      final from = pos[seat][i];
      final to = from == -1 ? 0 : from + r;
      var score = _rnd.nextDouble() * noise;
      if (from == -1) score += 60;
      score += to * 1.5;
      if (to >= 40) score += 35;
      if (to <= 39) {
        final cell = (seat * 10 + to) % 40;
        for (final other in seats) {
          if (other == seat) continue;
          for (var j = 0; j < 4; j++) {
            final oc = loopCell(other, j);
            if (oc != null && oc == cell) score += hit + to;
          }
        }
        score -= fear * _threat(seat, cell);
      }
      if (from >= 0 && from <= 39) {
        score += rescue * _threat(seat, (seat * 10 + from) % 40);
      }
      if (score > bestScore) {
        bestScore = score;
        best = i;
      }
    }
    return best;
  }

  /// Wie viele gegnerische Figuren stehen 1–6 Felder hinter [cell] (können dort schlagen)?
  int _threat(int seat, int cell) {
    var n = 0;
    for (final other in seats) {
      if (other == seat) continue;
      for (var j = 0; j < 4; j++) {
        final oc = loopCell(other, j);
        if (oc == null) continue;
        final d = (cell - oc + 40) % 40;
        if (d >= 1 && d <= 6) n++;
      }
    }
    return n > 0 ? 1 : 0;
  }

  Map<String, dynamic> toJson() => {
    's': seats,
    'n': names,
    'p': [for (final p in pos) p],
    't': turn,
    if (roll != null) 'r': roll,
    'tr': tries,
    if (winner != null) 'w': winner,
    'no': note,
    'lv': level,
    if (lastMove != null) 'lm': lastMove,
  };

  static Ludo? fromJson(Map<String, dynamic> j, {int? seed}) {
    try {
      final seats = [for (final e in j['s'] as List) e as int];
      final names = [for (final e in j['n'] as List) e.toString()];
      if (seats.length < 2 || seats.length > 4 || names.length != 4) return null;
      final g = Ludo._restore(seats, names, seed);
      final p = j['p'] as List;
      for (var s = 0; s < 4; s++) {
        for (var i = 0; i < 4; i++) {
          final v = (p[s] as List)[i] as int;
          if (v < -1 || v > 43) return null;
          g.pos[s][i] = v;
        }
      }
      g.turn = j['t'] as int;
      if (!seats.contains(g.turn)) return null;
      g.roll = j['r'] as int?;
      g.tries = (j['tr'] as int?) ?? 0;
      g.winner = j['w'] as int?;
      g.note = (j['no'] as String?) ?? '';
      g.level = ((j['lv'] as int?) ?? 2).clamp(1, 3).toInt();
      g.lastMove = j['lm'] == null ? null : [for (final e in j['lm'] as List) e as int];
      if (g.roll != null) g.options = g.movesFor(g.turn, g.roll!);
      return g;
    } on Object {
      return null;
    }
  }
}

/// Felder (x, y) des Umlaufs auf dem 11 × 11-Brett, im Uhrzeigersinn ab dem Startfeld von Sitz 0.
const ludoLoop = <(int, int)>[
  (0, 4), (1, 4), (2, 4), (3, 4), (4, 4), (4, 3), (4, 2), (4, 1), (4, 0), (5, 0), //
  (6, 0), (6, 1), (6, 2), (6, 3), (6, 4), (7, 4), (8, 4), (9, 4), (10, 4), (10, 5),
  (10, 6), (9, 6), (8, 6), (7, 6), (6, 6), (6, 7), (6, 8), (6, 9), (6, 10), (5, 10),
  (4, 10), (4, 9), (4, 8), (4, 7), (4, 6), (3, 6), (2, 6), (1, 6), (0, 6), (0, 5),
];

/// Zielgeraden je Sitz (Position 40..43).
const ludoLane = <List<(int, int)>>[
  [(1, 5), (2, 5), (3, 5), (4, 5)],
  [(5, 1), (5, 2), (5, 3), (5, 4)],
  [(9, 5), (8, 5), (7, 5), (6, 5)],
  [(5, 9), (5, 8), (5, 7), (5, 6)],
];

/// Hausfelder je Sitz.
const ludoHouse = <List<(int, int)>>[
  [(0, 0), (1, 0), (0, 1), (1, 1)],
  [(9, 0), (10, 0), (9, 1), (10, 1)],
  [(9, 9), (10, 9), (9, 10), (10, 10)],
  [(0, 9), (1, 9), (0, 10), (1, 10)],
];

/// Rasterfeld einer Figur.
(int, int) ludoCellOf(int seat, int pos, int piece) {
  if (pos == -1) return ludoHouse[seat][piece];
  if (pos >= 40) return ludoLane[seat][pos - 40];
  return ludoLoop[(seat * 10 + pos) % 40];
}
