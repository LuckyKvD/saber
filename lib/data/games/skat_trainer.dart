import 'dart:math';

import 'package:saber/data/games/cards.dart';
import 'package:saber/data/games/skat.dart';
import 'package:saber/data/games/skat_ai.dart';

/// Bewertung einer eigenen Karte im Trainer.
enum TrainerGrade {
  /// Nur eine Karte war erlaubt.
  forced('Zwangszug'),
  best('Beste Karte'),
  good('Gut'),
  inaccurate('Ungenau'),
  mistake('Fehler');

  const TrainerGrade(this.label);
  final String label;
}

class TrainerMove {
  TrainerMove({required this.player, required this.card});

  final int player;
  final PlayingCard card;

  /// Nur bei Karten des Menschen.
  TrainerGrade? grade;
  PlayingCard? best;
  double? chosenValue;
  double? bestValue;
  String text = '';
}

class TrainerTrick {
  TrainerTrick({required this.number, required this.moves, required this.winner, required this.augen});

  final int number;
  final List<TrainerMove> moves;
  final int winner;
  final int augen;
}

class TrainerReport {
  TrainerReport({required this.tricks, required this.notes, required this.summary, required this.counts});

  final List<TrainerTrick> tricks;

  /// Hinweise zu Reizen, Drücken und Spielwert.
  final List<String> notes;
  final String summary;

  /// Anzahl je Bewertung (nur Karten, bei denen es eine Wahl gab).
  final Map<TrainerGrade, int> counts;
}

/// Manöverkritik: spielt das beendete Spiel Stich für Stich nach und rechnet bei jeder eigenen Karte
/// mit Probespielen durch, welche erlaubte Karte im Schnitt am meisten Punkte bringt.
/// Das ist eine Schätzung des Computers, kein Beweis: bei knappen Unterschieden schwankt sie.
class SkatTrainer {
  SkatTrainer._();

  /// Bewertung nach dem Punktabstand zur besten Karte.
  static TrainerGrade gradeFor(double delta) {
    if (delta < 3) return TrainerGrade.best;
    if (delta < 10) return TrainerGrade.good;
    if (delta < 25) return TrainerGrade.inaccurate;
    return TrainerGrade.mistake;
  }

  static int _augen(Iterable<PlayingCard> l) => l.fold(0, (a, c) => a + Skat.augen(c));

  /// null, wenn das Spiel keinen Stand für die Nachspielung hat (z. B. eingepasst).
  static Future<TrainerReport?> analyse(
    SkatGame fin, {
    int human = 0,
    int samples = 48,
    Random? rnd,
    void Function(double progress)? onProgress,
  }) async {
    final start = fin.playStart;
    if (start == null || fin.moves.isEmpty) return null;
    final g = SkatGame.fromJson(start, check: false);
    if (g == null || g.kind == null) return null;
    final r = rnd ?? Random();
    final k = g.kind!;
    final tricks = <TrainerTrick>[];
    var cur = <TrainerMove>[];
    final total = max(1, fin.moves.where((m) => m[0] == human).length);
    var done = 0;
    // Zustand zum Zeitpunkt der eigenen Karte, für die Erklärung nach dem Stich.
    final winAtMove = <TrainerMove, PlayingCard?>{};
    final leadAtMove = <TrainerMove, bool>{};

    for (final m in fin.moves) {
      final p = m[0];
      final card = PlayingCard(Suit.values[m[1]], m[2]);
      final move = TrainerMove(player: p, card: card);
      if (p == human) {
        final legal = g.legalCards(p);
        leadAtMove[move] = g.trick.isEmpty;
        winAtMove[move] = g.trick.isEmpty ? null : g.trick[Skat.trickWinner(g.trick, k)];
        if (legal.length <= 1) {
          move.grade = TrainerGrade.forced;
        } else {
          final ev = SkatAi.evaluate(g, p, r, samples: samples);
          PlayingCard? best;
          var bestV = -1e18;
          for (final e in ev.entries) {
            if (e.value > bestV) {
              bestV = e.value;
              best = e.key;
            }
          }
          final mine = ev[card] ?? bestV;
          move
            ..best = best
            ..bestValue = bestV
            ..chosenValue = mine
            ..grade = gradeFor(bestV - mine);
        }
        done++;
        onProgress?.call(done / total);
        // Der Oberfläche Luft lassen.
        await Future<void>.delayed(Duration.zero);
      }
      cur.add(move);
      if (!g.play(p, card)) return null;
      if (g.trick.isEmpty) {
        final t = TrainerTrick(number: tricks.length + 1, moves: cur, winner: g.lastTrickWinner, augen: _augen(g.lastTrick));
        for (final mv in cur) {
          if (mv.player == human && mv.grade != null) {
            mv.text = _explain(g, mv, t, winAtMove[mv], leadAtMove[mv] ?? false, samples);
          }
        }
        tricks.add(t);
        cur = [];
      }
    }

    final counts = {for (final gr in TrainerGrade.values) gr: 0};
    TrainerMove? worst;
    TrainerTrick? worstTrick;
    for (final t in tricks) {
      for (final mv in t.moves) {
        final gr = mv.grade;
        if (gr == null) continue;
        counts[gr] = counts[gr]! + 1;
        if (gr == TrainerGrade.mistake || gr == TrainerGrade.inaccurate) {
          final d = (mv.bestValue ?? 0) - (mv.chosenValue ?? 0);
          if (worst == null || d > (worst.bestValue ?? 0) - (worst.chosenValue ?? 0)) {
            worst = mv;
            worstTrick = t;
          }
        }
      }
    }
    final choices = counts[TrainerGrade.best]! + counts[TrainerGrade.good]! + counts[TrainerGrade.inaccurate]! + counts[TrainerGrade.mistake]!;
    final sb = StringBuffer();
    if (choices == 0) {
      sb.write('Bei deinen Karten gab es kaum eine Wahl.');
    } else {
      sb.write('Von $choices Entscheidungen waren ${counts[TrainerGrade.best]} beste Karte, ${counts[TrainerGrade.good]} gut, ${counts[TrainerGrade.inaccurate]} ungenau und ${counts[TrainerGrade.mistake]} ein Fehler.');
      if (worst != null && worstTrick != null) {
        final d = ((worst.bestValue ?? 0) - (worst.chosenValue ?? 0)).round();
        sb.write(' Der größte Ausrutscher: Stich ${worstTrick.number}, ${worst.card} statt ${worst.best} (etwa $d Punkte).');
      }
    }
    return TrainerReport(tricks: tricks, notes: _notes(fin, human), summary: sb.toString(), counts: counts);
  }

  /// Hinweise zum Spiel als Ganzes (Alleinspieler: Drücken und Spielwert).
  static List<String> _notes(SkatGame fin, int human) {
    final notes = <String>[];
    final r = fin.result;
    if (fin.ramsch) {
      notes.add('Ramsch: Wer die meisten Augen bekommt, verliert sie als Minuspunkte. Ein Durchmarsch (alle zehn Stiche) bringt +120.');
      return notes;
    }
    if (r == null || fin.declarer < 0) return notes;
    if (fin.declarer == human) {
      notes.add('Du hast ${r.kind.label}${r.hand ? ' Hand' : ''} gespielt, Reizwert ${r.bid}, Spielwert ${r.value}${r.won ? '' : ' (verloren)'}.');
      if (r.value < r.bid) {
        notes.add('Überreizt: Der Spielwert (${r.value}) deckt den Reizwert (${r.bid}) nicht. Dann ist das Spiel verloren, egal wie die Stiche fallen. Höher reizen als die Hand trägt kostet doppelt.');
      }
      final start = fin.playStart;
      if (fin.tookSkat && start != null && fin.discarded.length == 2) {
        final g = SkatGame.fromJson(start, check: false);
        if (g != null) {
          final twelve = [...g.hands[human], ...fin.discarded];
          final pick = SkatAi.pickDiscard(twelve, fin.kind!);
          final same = pick.toSet().containsAll(fin.discarded);
          if (!same) {
            notes.add('Beim Drücken hätte der Computer ${pick.join(' ')} gelegt (du: ${fin.discarded.join(' ')}). Das ist eine Faustregel, kein Beweis.');
          } else {
            notes.add('Gedrückt hast du ${fin.discarded.join(' ')}, das entspricht der Faustregel des Computers.');
          }
        }
      }
    } else {
      notes.add('${fin.names[fin.declarer]} hat ${r.kind.label}${r.hand ? ' Hand' : ''} gespielt (Spielwert ${r.value}) und ${r.won ? 'gewonnen' : 'verloren'}.');
    }
    return notes;
  }

  static String _num(double v) => v.round().toString();

  static String _explain(SkatGame g, TrainerMove mv, TrainerTrick t, PlayingCard? winAtMove, bool lead, int samples) {
    final k = g.kind!;
    final p = mv.player;
    final c = mv.card;
    final b = mv.best;
    final decl = g.declarer;
    final own = g.ramsch ? t.winner == p : ((t.winner == decl) == (p == decl));
    final winnerName = t.winner == p ? 'du' : g.names[t.winner];
    final aug = Skat.augen(c);
    final reasons = <String>[];
    if (mv.grade == TrainerGrade.forced) {
      return 'Du musstest ${c.toString()} spielen (Bedienpflicht, keine Wahl).';
    }
    final good = mv.grade == TrainerGrade.best || mv.grade == TrainerGrade.good;
    if (good) {
      if (!g.ramsch && own && t.winner == p) {
        reasons.add('Mit $c holst du den Stich (${t.augen} Augen) für dein Lager.');
      } else if (!g.ramsch && own) {
        reasons.add(aug >= 10 ? 'Gut geschmiert: Dein Mitspieler hatte den Stich, du hast $aug Augen dazugegeben.' : 'Du hast keine wertvolle Karte verschenkt, der Stich ging an deinen Mitspieler.');
      } else if (g.ramsch && own) {
        reasons.add('Der Stich (${t.augen} Augen) geht an dich. Im Ramsch ist das nur gut, wenn es sich nicht vermeiden ließ.');
      } else if (aug == 0 || aug <= 4) {
        reasons.add('Der Stich ging an $winnerName, aber du hast kaum Augen verloren (nur $aug).');
      } else {
        reasons.add('Auch wenn $winnerName den Stich bekam: Mit anderen Karten wäre es nach der Rechnung schlechter gelaufen.');
      }
    } else {
      if (!own && aug >= 10 && !(g.ramsch)) {
        reasons.add('Du hast $aug Augen an $winnerName gegeben, der den Stich bekam.');
      } else if (b != null && winAtMove != null && SkatTrainerHelpers.beats(b, winAtMove, k) && !SkatTrainerHelpers.beats(c, winAtMove, k) && !own) {
        reasons.add('Mit $b hättest du den Stich bekommen.');
      } else if (lead && b != null && Skat.isTrump(c, k) && !Skat.isTrump(b, k)) {
        reasons.add('Der Trumpf $c war hier mehr wert als beim Ausspielen. Besser war $b.');
      } else if (lead && b != null && !Skat.isTrump(c, k) && Skat.isTrump(b, k)) {
        reasons.add('Trumpf ausspielen ($b) hätte den Gegnern ihre Trümpfe abgenommen.');
      } else if (!own && b != null) {
        reasons.add('Der Stich ging an $winnerName; $b wäre die bessere Wahl gewesen.');
      } else {
        reasons.add('${b ?? 'Eine andere Karte'} wäre besser gewesen.');
      }
    }
    if (b != null && mv.bestValue != null && mv.chosenValue != null && b != c) {
      reasons.add('Rechnung: $c ≈ ${_num(mv.chosenValue!)} Punkte, $b ≈ ${_num(mv.bestValue!)} Punkte (Schätzung aus $samples Probespielen).');
    }
    return reasons.join(' ');
  }
}

/// Kleine Hilfen, die auch die Oberfläche nutzen kann.
class SkatTrainerHelpers {
  SkatTrainerHelpers._();

  /// Ob [c] die aktuell stechende Karte [cur] überbietet.
  static bool beats(PlayingCard c, PlayingCard cur, SkatKind k) {
    final gc = Skat.group(c, k), gw = Skat.group(cur, k);
    if (gc == gw) return Skat.power(c, k) > Skat.power(cur, k);
    return gc == 4;
  }
}
