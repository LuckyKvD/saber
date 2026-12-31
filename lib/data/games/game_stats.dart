import 'dart:convert';

/// Bestwerte und Zähler der Spiele (liegen nur auf diesem Gerät).
class SolRecord {
  int played = 0;
  int won = 0;
  int? bestSeconds;
  int? bestMoves;

  Map<String, dynamic> toMap() => {'p': played, 'w': won, if (bestSeconds != null) 't': bestSeconds, if (bestMoves != null) 'm': bestMoves};

  static SolRecord fromMap(Object? o) {
    final r = SolRecord();
    if (o is Map) {
      r.played = _int(o['p']) ?? 0;
      r.won = _int(o['w']) ?? 0;
      r.bestSeconds = _int(o['t']);
      r.bestMoves = _int(o['m']);
    }
    return r;
  }
}

class MauRecord {
  int played = 0;
  int won = 0;
  int streak = 0;
  int bestStreak = 0;
  int? fewestTurns;

  Map<String, dynamic> toMap() => {'p': played, 'w': won, 's': streak, 'b': bestStreak, if (fewestTurns != null) 'f': fewestTurns};

  static MauRecord fromMap(Object? o) {
    final r = MauRecord();
    if (o is Map) {
      r.played = _int(o['p']) ?? 0;
      r.won = _int(o['w']) ?? 0;
      r.streak = _int(o['s']) ?? 0;
      r.bestStreak = _int(o['b']) ?? 0;
      r.fewestTurns = _int(o['f']);
    }
    return r;
  }
}

/// Ergebnisse gegen den Computer (Schach, Dame), je Stufe.
class WlRecord {
  int played = 0;
  int won = 0;
  int lost = 0;
  int drawn = 0;
  int streak = 0;
  int bestStreak = 0;

  Map<String, dynamic> toMap() => {'p': played, 'w': won, 'l': lost, 'd': drawn, 's': streak, 'b': bestStreak};

  static WlRecord fromMap(Object? o) {
    final r = WlRecord();
    if (o is Map) {
      r.played = _int(o['p']) ?? 0;
      r.won = _int(o['w']) ?? 0;
      r.lost = _int(o['l']) ?? 0;
      r.drawn = _int(o['d']) ?? 0;
      r.streak = _int(o['s']) ?? 0;
      r.bestStreak = _int(o['b']) ?? 0;
    }
    return r;
  }
}

/// Ein Skatspiel aus Sicht des Menschen (für die Spielliste der Bestenliste).
class SkatEntry {
  SkatEntry({required this.kind, required this.value, required this.role, required this.won, required this.points});

  /// Spielart (Index in `SkatKind`), -1 = eingepasst.
  final int kind;
  final int value;

  /// 0 = Alleinspieler, 1 = Gegenspieler, 2 = eingepasst, 3 = Ramsch.
  final int role;

  /// Ob der Mensch das Spiel gewonnen hat (als Gegenspieler: Alleinspieler verloren).
  final bool won;
  final int points;

  Map<String, dynamic> toMap() => {'k': kind, 'v': value, 'r': role, 'w': won, 'p': points};

  static SkatEntry? fromMap(Object? o) {
    if (o is! Map) return null;
    final k = o['k'], v = o['v'], r = o['r'], w = o['w'], p = o['p'];
    if (k is! int || v is! int || r is! int || w is! bool || p is! int) return null;
    return SkatEntry(kind: k, value: v, role: r, won: w, points: p);
  }
}

/// Pyrojet: Flüge, beste Punktzahl, weitester Abschnitt (1 bis 6) und gefallene Basen.
class PyRecord {
  int played = 0;
  int bestScore = 0;
  int bestSection = 0;
  int bases = 0;

  Map<String, dynamic> toMap() => {'p': played, 'b': bestScore, 's': bestSection, 'c': bases};

  static PyRecord fromMap(Object? o) {
    final r = PyRecord();
    if (o is Map) {
      r.played = _int(o['p']) ?? 0;
      r.bestScore = _int(o['b']) ?? 0;
      r.bestSection = _int(o['s']) ?? 0;
      r.bases = _int(o['c']) ?? 0;
    }
    return r;
  }
}

/// Tiefenlicht: gezählte Flüge und Bestwerte je Level.
class TlRecord {
  int played = 0;

  /// Wie viele Level schon geschafft sind (höchstes geschafftes, ab 1).
  int bestLevel = 0;
  int bestScore = 0;
  int rescued = 0;
  int ghosts = 0;

  /// Besondere Leistungen: `noloss`, `bombs`, `lastdrop`, `boss`, `hard`.
  final Set<String> feats = {};

  /// Je Level (ab 1): höchste Punkte und kürzeste Zeit in Sekunden.
  final Map<int, (int, int)> levels = {};

  Map<String, dynamic> toMap() => {
    'p': played,
    'l': bestLevel,
    'b': bestScore,
    'r': rescued,
    'g': ghosts,
    'f': [...feats],
    'v': {for (final e in levels.entries) '${e.key}': [e.value.$1, e.value.$2]},
  };

  static TlRecord fromMap(Object? o) {
    final r = TlRecord();
    if (o is! Map) return r;
    r.played = _int(o['p']) ?? 0;
    r.bestLevel = _int(o['l']) ?? 0;
    r.bestScore = _int(o['b']) ?? 0;
    r.rescued = _int(o['r']) ?? 0;
    r.ghosts = _int(o['g']) ?? 0;
    if (o['f'] is List) r.feats.addAll((o['f'] as List).whereType<String>());
    if (o['v'] is Map) {
      for (final e in (o['v'] as Map).entries) {
        final k = int.tryParse('${e.key}'), v = e.value;
        if (k != null && v is List && v.length == 2 && v.every((n) => n is int)) r.levels[k] = (v[0] as int, v[1] as int);
      }
    }
    return r;
  }
}

/// Skat aus Sicht des Menschen am Dreiertisch.
class SkatRecord {
  int declared = 0;
  int declaredWon = 0;
  int defended = 0;
  int defendedWon = 0;
  int passedOut = 0;
  int ramsch = 0;
  int points = 0;
  int? bestValue;
  int? bestSeries;
  final List<SkatEntry> history = [];

  int get games => declared + defended + passedOut + ramsch;

  Map<String, dynamic> toMap() => {
    'd': declared,
    'dw': declaredWon,
    'g': defended,
    'gw': defendedWon,
    'x': passedOut,
    'rm': ramsch,
    'p': points,
    if (bestValue != null) 'bv': bestValue,
    if (bestSeries != null) 'bs': bestSeries,
    'h': [for (final e in history) e.toMap()],
  };

  static SkatRecord fromMap(Object? o) {
    final r = SkatRecord();
    if (o is Map) {
      r.declared = _int(o['d']) ?? 0;
      r.declaredWon = _int(o['dw']) ?? 0;
      r.defended = _int(o['g']) ?? 0;
      r.defendedWon = _int(o['gw']) ?? 0;
      r.passedOut = _int(o['x']) ?? 0;
      r.ramsch = _int(o['rm']) ?? 0;
      r.points = o['p'] is int ? o['p'] as int : 0;
      r.bestValue = _int(o['bv']);
      r.bestSeries = o['bs'] is int ? o['bs'] as int : null;
      final h = o['h'];
      if (h is List) {
        for (final e in h) {
          final x = SkatEntry.fromMap(e);
          if (x != null) r.history.add(x);
        }
      }
    }
    return r;
  }
}

int? _int(Object? o) => o is num && o >= 0 ? o.toInt() : null;

/// Ergebnis eines gewonnenen Solitärs: welche Bestwerte neu sind.
typedef SolWin = ({bool newBestTime, bool newBestMoves});

class GameStats {
  GameStats();

  final SolRecord sol1 = SolRecord();
  final SolRecord sol3 = SolRecord();
  MauRecord mau = MauRecord();
  SkatRecord skat = SkatRecord();
  PyRecord pyro = PyRecord();
  TlRecord tl = TlRecord();
  final Map<String, WlRecord> duels = {};

  WlRecord duel(String key) => duels.putIfAbsent(key, WlRecord.new);

  /// Eine Partie gegen den Computer ist zu Ende: [won] true = Sieg, false = Niederlage, null = Remis.
  void duelDone(String key, bool? won) {
    final r = duel(key);
    r.played++;
    if (won == true) {
      r.won++;
      r.streak++;
      if (r.streak > r.bestStreak) r.bestStreak = r.streak;
    } else {
      r.streak = 0;
      if (won == false) {
        r.lost++;
      } else {
        r.drawn++;
      }
    }
  }

  /// Eine Ludo-Partie ist zu Ende. [humans] = Namen der menschlichen Spieler, [winner] = Name des Siegers (oder null, wenn der Computer gewann),
  /// [level] = Computerstufe, falls Computer mitspielten.
  void ludoDone({required List<String> humans, required String? winner, int? level}) {
    for (final n in humans) {
      duelDone('ludoP:$n', n == winner);
    }
    if (level != null) duelDone('ludo$level', winner != null);
    // Nur die 30 aktivsten Spielernamen behalten.
    final names = duels.keys.where((k) => k.startsWith('ludoP:')).toList()..sort((a, b) => duels[b]!.played.compareTo(duels[a]!.played));
    for (final k in names.skip(30)) {
      duels.remove(k);
    }
  }

  /// Eine Sperrstein-Partie ist zu Ende. [humans] = Namen der menschlichen Spieler, [winner] = Name des Siegers (oder null, wenn der Computer gewann),
  /// [level] = Computerstufe, falls Computer mitspielten.
  void sperrDone({required List<String> humans, required String? winner, int? level}) {
    for (final n in humans) {
      duelDone('sperrP:$n', n == winner);
    }
    if (level != null) duelDone('sperr$level', winner != null);
    final names = duels.keys.where((k) => k.startsWith('sperrP:')).toList()..sort((a, b) => duels[b]!.played.compareTo(duels[a]!.played));
    for (final k in names.skip(30)) {
      duels.remove(k);
    }
  }

  /// Menschliche Sperrstein-Spieler, beste zuerst (Siege, dann Quote).
  List<MapEntry<String, WlRecord>> sperrPlayers() {
    final l = [for (final e in duels.entries) if (e.key.startsWith('sperrP:')) MapEntry(e.key.substring(7), e.value)];
    l.sort((a, b) {
      final c = b.value.won.compareTo(a.value.won);
      return c != 0 ? c : a.value.played.compareTo(b.value.played);
    });
    return l;
  }

  /// Eine Schebulon-Partie ist zu Ende. [humans] = Namen der menschlichen Spieler, [winners] = Namen der Sieger,
  /// [level] = Computerstufe, falls Computer mitspielten (dann zählt ein Sieg eines Menschen als Sieg gegen den Computer).
  void schebulonDone({required List<String> humans, required List<String> winners, int? level}) {
    for (final n in humans) {
      duelDone('schebulonP:$n', winners.contains(n));
    }
    if (level != null) duelDone('schebulon$level', humans.any(winners.contains));
    final names = duels.keys.where((k) => k.startsWith('schebulonP:')).toList()..sort((a, b) => duels[b]!.played.compareTo(duels[a]!.played));
    for (final k in names.skip(30)) {
      duels.remove(k);
    }
  }

  /// Menschliche Schebulon-Spieler, beste zuerst (Siege, dann Quote).
  List<MapEntry<String, WlRecord>> schebulonPlayers() {
    final l = [for (final e in duels.entries) if (e.key.startsWith('schebulonP:')) MapEntry(e.key.substring(11), e.value)];
    l.sort((a, b) {
      final c = b.value.won.compareTo(a.value.won);
      return c != 0 ? c : a.value.played.compareTo(b.value.played);
    });
    return l;
  }

  /// Menschliche Ludo-Spieler, beste zuerst (Siege, dann Quote).
  List<MapEntry<String, WlRecord>> ludoPlayers() {
    final l = [for (final e in duels.entries) if (e.key.startsWith('ludoP:')) MapEntry(e.key.substring(6), e.value)];
    l.sort((a, b) {
      final c = b.value.won.compareTo(a.value.won);
      return c != 0 ? c : a.value.played.compareTo(b.value.played);
    });
    return l;
  }

  SolRecord solFor(int draw) => draw == 3 ? sol3 : sol1;

  /// Liest gespeicherten Text; kaputte oder leere Eingaben ergeben leere Werte.
  factory GameStats.parse(String? s) {
    final g = GameStats();
    if (s == null || s.trim().isEmpty) return g;
    try {
      final m = jsonDecode(s);
      if (m is Map) {
        _copy(SolRecord.fromMap(m['s1']), g.sol1);
        _copy(SolRecord.fromMap(m['s3']), g.sol3);
        g.mau = MauRecord.fromMap(m['mau']);
        g.skat = SkatRecord.fromMap(m['sk']);
        g.pyro = PyRecord.fromMap(m['py']);
        g.tl = TlRecord.fromMap(m['tl']);
        final d = m['d'];
        if (d is Map) {
          for (final e in d.entries) {
            g.duels[e.key.toString()] = WlRecord.fromMap(e.value);
          }
        }
      }
    } catch (_) {
      // leere Werte
    }
    return g;
  }

  static void _copy(SolRecord from, SolRecord to) {
    to.played = from.played;
    to.won = from.won;
    to.bestSeconds = from.bestSeconds;
    to.bestMoves = from.bestMoves;
  }

  String toJson() => jsonEncode({'s1': sol1.toMap(), 's3': sol3.toMap(), 'mau': mau.toMap(), 'sk': skat.toMap(), 'py': pyro.toMap(), 'tl': tl.toMap(), 'd': {for (final e in duels.entries) e.key: e.value.toMap()}});

  /// Ein Tiefenlicht-Level ist geschafft ([level] ab 1).
  void tlDone({required int level, required int score, required int seconds, required int rescued, required int ghosts, Set<String> feats = const {}}) {
    if (level > tl.bestLevel) tl.bestLevel = level;
    if (score > tl.bestScore) tl.bestScore = score;
    tl.rescued += rescued;
    tl.ghosts += ghosts;
    tl.feats.addAll(feats);
    final old = tl.levels[level];
    tl.levels[level] = old == null ? (score, seconds) : (score > old.$1 ? score : old.$1, seconds < old.$2 ? seconds : old.$2);
  }

  /// Ein Pyrojet-Flug ist zu Ende.
  void pyroDone({required int score, required int section, required int bases}) {
    if (score > pyro.bestScore) pyro.bestScore = score;
    if (section + 1 > pyro.bestSection) pyro.bestSection = section + 1;
    pyro.bases += bases;
  }

  /// Ein Solitär wurde begonnen (erster Zug).
  void solStarted(int draw) => solFor(draw).played++;

  SolWin solWon(int draw, {required int seconds, required int moves}) {
    final r = solFor(draw);
    r.won++;
    final t = r.bestSeconds == null || seconds < r.bestSeconds!;
    final m = r.bestMoves == null || moves < r.bestMoves!;
    if (t) r.bestSeconds = seconds;
    if (m) r.bestMoves = moves;
    return (newBestTime: t, newBestMoves: m);
  }

  /// Ein Skatspiel ist zu Ende. [role] 0 = Alleinspieler, 1 = Gegenspieler, 2 = eingepasst, 3 = Ramsch.
  void skatDone({required int kind, required int value, required int role, required bool won, required int points}) {
    final r = skat;
    switch (role) {
      case 0:
        r.declared++;
        if (won) r.declaredWon++;
        if (won && (r.bestValue == null || value > r.bestValue!)) r.bestValue = value;
      case 1:
        r.defended++;
        if (won) r.defendedWon++;
      case 3:
        r.ramsch++;
      default:
        r.passedOut++;
    }
    r.points += points;
    r.history.add(SkatEntry(kind: kind, value: value, role: role, won: won, points: points));
    while (r.history.length > 40) {
      r.history.removeAt(0);
    }
  }

  /// Merkt den Punktestand einer abgeschlossenen Serie als Bestwert.
  void skatSeriesDone(int points) {
    if (skat.bestSeries == null || points > skat.bestSeries!) skat.bestSeries = points;
  }

  void mauStarted() => mau.played++;

  /// Liefert, ob die Anzahl der Züge ein neuer Bestwert ist.
  bool mauWon(int turns) {
    mau.won++;
    mau.streak++;
    if (mau.streak > mau.bestStreak) mau.bestStreak = mau.streak;
    final best = mau.fewestTurns == null || turns < mau.fewestTurns!;
    if (best) mau.fewestTurns = turns;
    return best;
  }

  void mauLost() => mau.streak = 0;

  static String formatSeconds(int s) {
    final m = s ~/ 60;
    final r = s % 60;
    return '$m:${r.toString().padLeft(2, '0')} min';
  }
}
