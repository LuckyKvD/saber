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

int? _int(Object? o) => o is num && o >= 0 ? o.toInt() : null;

/// Ergebnis eines gewonnenen Solitärs: welche Bestwerte neu sind.
typedef SolWin = ({bool newBestTime, bool newBestMoves});

class GameStats {
  GameStats();

  final SolRecord sol1 = SolRecord();
  final SolRecord sol3 = SolRecord();
  MauRecord mau = MauRecord();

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

  String toJson() => jsonEncode({'s1': sol1.toMap(), 's3': sol3.toMap(), 'mau': mau.toMap()});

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
