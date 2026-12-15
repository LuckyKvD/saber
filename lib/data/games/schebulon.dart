import 'dart:math';

/// Felder des Schebulon-Blocks (Reihenfolge = Reihenfolge im Block).
const schebulonCats = [
  'Einser',
  'Zweier',
  'Dreier',
  'Vierer',
  'Fünfer',
  'Sechser',
  'Dreierpasch',
  'Viererpasch',
  'Full House',
  'Kleine Straße',
  'Große Straße',
  'Schebulon',
  'Chance',
];

/// Kurze Erklärung je Feld (für Regelblatt und Hilfe).
const schebulonCatHelp = [
  'Alle Einser zählen.',
  'Alle Zweier zählen.',
  'Alle Dreier zählen.',
  'Alle Vierer zählen.',
  'Alle Fünfer zählen.',
  'Alle Sechser zählen.',
  'Mindestens drei gleiche Würfel: alle Augen zählen.',
  'Mindestens vier gleiche Würfel: alle Augen zählen.',
  'Drei gleiche und zwei gleiche Würfel: 25 Punkte.',
  'Vier Würfel in Folge: 30 Punkte.',
  'Fünf Würfel in Folge: 40 Punkte.',
  'Fünf gleiche Würfel: 50 Punkte.',
  'Beliebig: alle Augen zählen.',
];

/// Durchschnittliche Ausbeute je Feld bei guter Spielweise; dient dem Computer als Vergleichswert.
const _par = [2.1, 5.3, 8.6, 12.1, 15.7, 19.2, 21.7, 13.1, 22.9, 29.5, 32.7, 16.9, 22.0];

/// Schebulon: fünf Würfel, drei Würfe pro Zug, 13 frei wählbare Felder je Spieler.
class Schebulon {
  Schebulon(this.names, {int? seed, this.level = 2})
    : _rnd = Random(seed),
      scores = [for (var _ in names) List<int?>.filled(13, null)],
      dice = List.filled(5, 1),
      held = List.filled(5, false);

  static const bonusLimit = 63;
  static const bonusPoints = 35;

  final List<String> names;
  final List<List<int?>> scores;
  final Random _rnd;
  List<int> dice;
  List<bool> held;
  int turn = 0;
  int rollsLeft = 3;

  /// Mindestens einmal in diesem Zug gewürfelt.
  bool rolled = false;

  /// Computerstufe 1 bis 3 (wirkt nur auf [aiHold] und [aiChoose]).
  int level;

  /// Letzte Meldung (z. B. „Anna trägt Full House ein: 25“).
  String note = '';

  int get players => names.length;

  bool get over => scores.every((s) => s.every((v) => v != null));

  bool get canHold => rolled && rollsLeft > 0 && !over;

  bool get canRoll => rollsLeft > 0 && !over && !held.every((h) => h);

  List<int> get openCats => [
    for (var c = 0; c < 13; c++)
      if (scores[turn][c] == null) c,
  ];

  /// Punkte, die [dice] im Feld [cat] bringen würden.
  static int scoreFor(int cat, List<int> d) {
    final c = List.filled(7, 0);
    for (final v in d) {
      c[v]++;
    }
    final sum = d.fold<int>(0, (a, b) => a + b);
    bool run(int from, int len) {
      for (var i = from; i < from + len; i++) {
        if (c[i] == 0) return false;
      }
      return true;
    }

    if (cat < 6) return c[cat + 1] * (cat + 1);
    switch (cat) {
      case 6:
        return c.any((n) => n >= 3) ? sum : 0;
      case 7:
        return c.any((n) => n >= 4) ? sum : 0;
      case 8:
        return c.contains(3) && c.contains(2) ? 25 : 0;
      case 9:
        return run(1, 4) || run(2, 4) || run(3, 4) ? 30 : 0;
      case 10:
        return run(1, 5) || run(2, 5) ? 40 : 0;
      case 11:
        return c.contains(5) ? 50 : 0;
      default:
        return sum;
    }
  }

  int potential(int cat) => scoreFor(cat, dice);

  /// Wirft alle nicht gehaltenen Würfel.
  void roll() {
    if (!canRoll) return;
    for (var i = 0; i < 5; i++) {
      if (!held[i]) dice[i] = _rnd.nextInt(6) + 1;
    }
    rollsLeft--;
    rolled = true;
  }

  void toggleHold(int i) {
    if (!canHold) return;
    held[i] = !held[i];
  }

  /// Trägt den aktuellen Wurf im Feld [cat] des Spielers am Zug ein und gibt das Wort an den nächsten.
  void choose(int cat) {
    if (!rolled || cat < 0 || cat > 12 || scores[turn][cat] != null) return;
    final p = potential(cat);
    scores[turn][cat] = p;
    note = '${names[turn]} trägt ${schebulonCats[cat]} ein: $p';
    turn = (turn + 1) % players;
    rollsLeft = 3;
    rolled = false;
    held = List.filled(5, false);
  }

  int upper(int p) => [for (var c = 0; c < 6; c++) scores[p][c] ?? 0].fold(0, (a, b) => a + b);

  int bonus(int p) => upper(p) >= bonusLimit ? bonusPoints : 0;

  int lower(int p) => [for (var c = 6; c < 13; c++) scores[p][c] ?? 0].fold(0, (a, b) => a + b);

  int total(int p) => upper(p) + bonus(p) + lower(p);

  /// Sieger (bei Gleichstand mehrere); nur sinnvoll, wenn [over] gilt.
  List<int> get winners {
    final best = [for (var p = 0; p < players; p++) total(p)].fold<int>(-1, max);
    return [
      for (var p = 0; p < players; p++)
        if (total(p) == best) p,
    ];
  }

  // ------------------------------------------------------------------ Computer

  /// Wert eines Wurfs für den Spieler am Zug: bester Gewinn gegenüber dem Durchschnitt aller offenen Felder.
  double _value(List<int> d, List<int> open) {
    var best = -1e9;
    for (final c in open) {
      final v = scoreFor(c, d) - _par[c];
      if (v > best) best = v;
    }
    return best;
  }

  /// Welche Würfel der Computer behält (true = behalten). Alle behalten heißt: aufhören und eintragen.
  List<bool> aiHold() {
    final open = openCats;
    if (level <= 1) {
      // Anfänger: behält die häufigste Augenzahl (bei Gleichstand die höhere).
      final c = List.filled(7, 0);
      for (final v in dice) {
        c[v]++;
      }
      var face = 1;
      for (var v = 1; v <= 6; v++) {
        if (c[v] >= c[face]) face = v;
      }
      return [for (final v in dice) v == face];
    }
    final sims = level >= 3 ? 90 : 30;
    final rnd = Random(_rnd.nextInt(1 << 30));
    var bestMask = 31;
    var bestVal = _value(dice, open);
    for (var mask = 0; mask < 31; mask++) {
      var sum = 0.0;
      for (var s = 0; s < sims; s++) {
        final d = List<int>.of(dice);
        for (var i = 0; i < 5; i++) {
          if (mask & (1 << i) == 0) d[i] = rnd.nextInt(6) + 1;
        }
        sum += _value(d, open);
      }
      final avg = sum / sims;
      if (avg > bestVal + 1e-9) {
        bestVal = avg;
        bestMask = mask;
      }
    }
    return [for (var i = 0; i < 5; i++) bestMask & (1 << i) != 0];
  }

  /// Feld, das der Computer jetzt wählt.
  int aiChoose() {
    final open = openCats;
    var best = open.first;
    var bestV = -1e9;
    for (final c in open) {
      final p = potential(c).toDouble();
      final v = level <= 1 ? p - c * 0.001 : p - _par[c];
      if (v > bestV) {
        bestV = v;
        best = c;
      }
    }
    return best;
  }

  // ---------------------------------------------------------------- Speichern

  Map<String, dynamic> toJson() => {
    'n': names,
    's': [
      for (final p in scores) [for (final v in p) v ?? -1],
    ],
    'd': dice,
    'h': held,
    't': turn,
    'r': rollsLeft,
    'ro': rolled,
    'l': level,
    'note': note,
  };

  static Schebulon? fromJson(Map<String, dynamic> j, {int? seed}) {
    try {
      final names = [for (final n in (j['n'] as List)) n as String];
      if (names.isEmpty || names.length > 4) return null;
      final g = Schebulon(names, seed: seed, level: (j['l'] as int).clamp(1, 3));
      final s = j['s'] as List;
      if (s.length != names.length) return null;
      for (var p = 0; p < names.length; p++) {
        final row = s[p] as List;
        if (row.length != 13) return null;
        for (var c = 0; c < 13; c++) {
          final v = row[c] as int;
          g.scores[p][c] = v < 0 ? null : v;
        }
      }
      final d = [for (final v in (j['d'] as List)) v as int];
      final h = [for (final v in (j['h'] as List)) v as bool];
      if (d.length != 5 || h.length != 5 || d.any((v) => v < 1 || v > 6)) return null;
      g.dice = d;
      g.held = h;
      g.turn = (j['t'] as int).clamp(0, names.length - 1);
      g.rollsLeft = (j['r'] as int).clamp(0, 3);
      g.rolled = j['ro'] as bool;
      g.note = (j['note'] as String?) ?? '';
      return g;
    } on Object {
      return null;
    }
  }
}
