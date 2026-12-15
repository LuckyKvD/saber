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

int? _int(Object? o) => o is num && o >= 0 ? o.toInt() : null;

/// Ergebnis eines gewonnenen Solitärs: welche Bestwerte neu sind.
typedef SolWin = ({bool newBestTime, bool newBestMoves});

class GameStats {
  GameStats();

  final SolRecord sol1 = SolRecord();
  final SolRecord sol3 = SolRecord();
  MauRecord mau = MauRecord();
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

  String toJson() => jsonEncode({'s1': sol1.toMap(), 's3': sol3.toMap(), 'mau': mau.toMap(), 'd': {for (final e in duels.entries) e.key: e.value.toMap()}});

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
