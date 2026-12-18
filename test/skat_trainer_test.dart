import 'dart:convert';
import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:saber/data/games/cards.dart';
import 'package:saber/data/games/game_stats.dart';
import 'package:saber/data/games/skat.dart';
import 'package:saber/data/games/skat_ai.dart';
import 'package:saber/data/games/skat_trainer.dart';

const bC = PlayingCard(Suit.clubs, 11);

SkatResult evalGrand({required bool ouvert}) => SkatResult.evaluate(
  kind: SkatKind.grand,
  hand: true,
  ouvert: ouvert,
  schneiderAnn: true,
  schwarzAnn: true,
  bid: 18,
  declarerCards: const [bC],
  declarerAugen: 120,
  declarerTricks: 10,
);

/// Spielt ein Spiel mit dem Computer für alle drei Plätze zu Ende (wie die Seite).
SkatGame playOut(int seed, {SkatAiConfig cfg = SkatAiConfig.fast, bool ramsch = false}) {
  final rnd = Random(seed);
  final g = SkatGame.deal(rnd, ['A', 'B', 'C'], dealer: seed % 3, ramschEnabled: ramsch);
  var guard = 0;
  SkatKind? kind;
  while (!g.over) {
    if (++guard > 200) fail('Spiel hängt (Seed $seed, Phase ${g.phase})');
    final a = g.actor;
    switch (g.phase) {
      case SkatPhase.bidding:
        final mb = SkatAi.maxBidAt(g.hands[a], seat: a, dealer: g.dealer, cfg: cfg, rnd: rnd);
        SkatAi.bidStep(g, g.hands[a], maxBidValue: mb);
      case SkatPhase.skatChoice:
        if (SkatAi.wantsHand(g, cfg: cfg, rnd: rnd)) {
          g.playHand();
          kind = SkatAi.chooseHandGame(g, cfg: cfg, rnd: rnd);
        } else {
          g.takeSkat();
        }
      case SkatPhase.discard:
        final pick = SkatAi.chooseGameMc(g, cfg: cfg, rnd: rnd);
        kind = pick.kind;
        expect(g.discard(pick.discard), isTrue);
      case SkatPhase.announce:
        if (!g.announce(kind ?? SkatKind.clubs)) {
          expect(g.announce(SkatKind.clubs), isTrue);
        }
      case SkatPhase.play:
        final p = g.current;
        final card = SkatAi.chooseCardAt(g, p, cfg: cfg, rnd: rnd);
        expect(g.legalCards(p), contains(card));
        expect(g.play(p, card), isTrue);
      case SkatPhase.finished:
        break;
    }
  }
  return g;
}

SkatGame allPass(int seed) {
  final g = SkatGame.deal(Random(seed), ['A', 'B', 'C'], dealer: seed % 3, ramschEnabled: true);
  while (g.phase == SkatPhase.bidding) {
    if (g.forced) {
      g.forcedPass();
    } else if (g.awaitingHear) {
      g.passHear();
    } else {
      g.passCall();
    }
  }
  return g;
}

void main() {
  group('Ouvert', () {
    test('Ouvert zählt eine Stufe mehr', () {
      final a = evalGrand(ouvert: false), b = evalGrand(ouvert: true);
      expect(b.value - a.value, SkatKind.grand.base, reason: 'Ouvert zählt einmal den Grundwert dazu');
      expect(b.notes.any((n) => n.contains('Ouvert')), isTrue);
      expect(b.ouvert, isTrue);
      final back = SkatResult.fromJson(jsonDecode(jsonEncode(b.toJson())));
      expect(back?.ouvert, isTrue);
    });

    test('Null ouvert: 46, mit Hand 59', () {
      expect(Skat.nullBase(false, ouvert: true), 46);
      expect(Skat.nullBase(true, ouvert: true), 59);
      expect(Skat.nullBase(false), 23);
      final r = SkatResult.evaluate(kind: SkatKind.nullGame, hand: false, ouvert: true, schneiderAnn: false, schwarzAnn: false, bid: 18, declarerCards: const [], declarerAugen: 0, declarerTricks: 0);
      expect(r.value, 46);
      expect(r.won, isTrue);
      expect(r.declarerScore, 96);
    });

    test('Farbspiel ouvert nur mit Hand; Null ouvert auch mit Skat', () {
      SkatGame? g;
      for (var seed = 0; seed < 60 && g == null; seed++) {
        final x = SkatGame.deal(Random(seed), ['A', 'B', 'C'], dealer: 0);
        var guard = 0;
        while (x.phase == SkatPhase.bidding && guard++ < 60) {
          SkatAi.bidStep(x, x.hands[x.actor]);
        }
        if (x.phase == SkatPhase.skatChoice) g = x;
      }
      expect(g, isNotNull);
      final h = g!.copy();
      g.takeSkat();
      expect(g.discard(g.hands[g.declarer].take(2).toList()), isTrue);
      expect(g.canAnnounce(SkatKind.clubs, ouvert: true), isFalse);
      expect(g.canAnnounce(SkatKind.nullGame, ouvert: true), g.bid <= 46);
      h.playHand();
      expect(h.canAnnounce(SkatKind.clubs, ouvert: true), isTrue);
      expect(h.announce(SkatKind.clubs, ouvert: true), isTrue);
      expect(h.ouvert, isTrue);
      expect(h.schwarzAnn && h.schneiderAnn, isTrue, reason: 'Ouvert zählt als Schwarz angesagt');
    });
  });

  group('Ramsch', () {
    test('Wenn alle passen, beginnt Ramsch (nur wenn eingeschaltet)', () {
      final g = allPass(3);
      expect(g.ramsch, isTrue);
      expect(g.phase, SkatPhase.play);
      expect(g.declarer, -1);
      expect(g.passedOut, isFalse);
      final off = SkatGame.deal(Random(3), ['A', 'B', 'C'], dealer: 0);
      while (off.phase == SkatPhase.bidding && !off.forced) {
        if (off.awaitingHear) {
          off.passHear();
        } else {
          off.passCall();
        }
      }
      expect(off.forced, isTrue);
      expect(off.ramsch, isFalse);
    });

    test('Ramsch läuft zu Ende: 120 Augen, Durchmarsch oder Minuspunkte', () {
      for (var seed = 0; seed < 40; seed++) {
        final g = allPass(seed);
        var guard = 0;
        while (!g.over) {
          if (++guard > 60) fail('Ramsch hängt (Seed $seed)');
          final p = g.current;
          final c = SkatAi.chooseCard(g, p);
          expect(g.legalCards(p), contains(c));
          expect(g.play(p, c), isTrue);
          if (guard == 7) {
            final back = SkatGame.fromJson(jsonDecode(jsonEncode(g.toJson())) as Map<String, dynamic>);
            expect(back, isNotNull, reason: 'Speichern mitten im Ramsch');
            expect(back!.ramsch, isTrue);
          }
        }
        expect(g.ramschAugen.fold<int>(0, (a, b) => a + b), 120, reason: 'Seed $seed');
        final s = g.scores();
        final through = g.tricksWon.indexOf(10);
        if (through >= 0) {
          expect(s[through], 120);
        } else {
          final most = g.ramschAugen.reduce(max);
          for (var i = 0; i < 3; i++) {
            expect(s[i], g.ramschAugen[i] == most ? -most : 0, reason: 'Seed $seed Spieler $i');
          }
        }
        expect(g.result, isNull);
      }
    });

    test('Reihe: Ramsch zählt als Zeile ohne Alleinspieler', () {
      final s = SkatSeries();
      final g = allPass(5);
      while (!g.over) {
        final p = g.current;
        g.play(p, SkatAi.chooseCard(g, p));
      }
      s.add(g);
      expect(s.lines.single.ramsch, isTrue);
      expect(s.lines.single.declarer, -1);
      final back = SkatSeries.fromJson(jsonDecode(jsonEncode(s.toJson())));
      expect(back.lines.single.ramsch, isTrue);
    });

    test('Statistik zählt Ramsch', () {
      final st = GameStats.parse('')..skatDone(kind: 6, value: 0, role: 3, won: true, points: 0);
      expect(st.skat.ramsch, 1);
      expect(st.skat.games, 1);
      final back = GameStats.parse(st.toJson());
      expect(back.skat.ramsch, 1);
      expect(back.skat.history.single.role, 3);
    });
  });

  group('Verlauf und Kopie', () {
    test('Zugfolge und Startstand erlauben das Nachspielen', () {
      final g = playOut(7);
      if (g.passedOut) return;
      expect(g.moves.length, 30);
      expect(g.playStart, isNotNull);
      final re = SkatGame.fromJson(g.playStart!, check: false)!;
      for (final m in g.moves) {
        expect(re.play(m[0], PlayingCard(Suit.values[m[1]], m[2])), isTrue);
      }
      expect(re.over, isTrue);
      expect(re.tricksWon, g.tricksWon);
      expect(re.augenWon, g.augenWon);
      // Speichern samt Verlauf
      final back = SkatGame.fromJson(jsonDecode(jsonEncode(g.toJson())) as Map<String, dynamic>, check: false)!;
      expect(back.moves.length, 30);
      expect(back.playStart, isNotNull);
    });

    test('copy ist unabhängig', () {
      final g = SkatGame.deal(Random(11), ['A', 'B', 'C'], dealer: 1);
      final c = g.copy();
      expect(c.hands[0], g.hands[0]);
      c.hands[0].removeLast();
      expect(c.hands[0].length, 9);
      expect(g.hands[0].length, 10);
    });
  });

  group('Stärkere KI', () {
    test('Spiele mit Probespielen laufen zu Ende', () {
      const cfg = SkatAiConfig(play: 3, bid: 3);
      var played = 0;
      for (var seed = 0; seed < 12; seed++) {
        final g = playOut(seed + 100, cfg: cfg, ramsch: seed % 2 == 0);
        if (g.passedOut) continue;
        played++;
        expect(g.tricksWon.fold<int>(0, (a, b) => a + b), 10);
      }
      expect(played, greaterThan(3));
    });

    test('Reizen mit Rechnen liefert 0 oder einen gültigen Wert', () {
      final rnd = Random(4);
      for (var seed = 0; seed < 10; seed++) {
        final g = SkatGame.deal(Random(seed), ['A', 'B', 'C'], dealer: 0);
        final v = SkatAi.maxBidAt(g.hands[1], seat: 1, dealer: 0, cfg: const SkatAiConfig(bid: 3), rnd: rnd);
        expect(v == 0 || Skat.bidValues.contains(v), isTrue, reason: 'Wert $v');
      }
    });

    test('Ohne Rechnen bleiben die Faustregeln', () {
      final g = playOut(21, ramsch: true);
      expect(g.over, isTrue);
      expect(SkatAi.wantsHand(SkatGame.deal(Random(1), ['A', 'B', 'C'], dealer: 0), cfg: SkatAiConfig.fast), isFalse);
    });
  });

  group('Trainer', () {
    test('Bewertungsstufen nach Punktabstand', () {
      expect(SkatTrainer.gradeFor(0), TrainerGrade.best);
      expect(SkatTrainer.gradeFor(5), TrainerGrade.good);
      expect(SkatTrainer.gradeFor(15), TrainerGrade.inaccurate);
      expect(SkatTrainer.gradeFor(40), TrainerGrade.mistake);
    });

    test('Analyse eines Spiels: zehn Stiche, eigene Karten bewertet und erklärt', () async {
      SkatGame? g;
      for (var seed = 0; seed < 40 && g == null; seed++) {
        final x = playOut(seed);
        if (!x.passedOut) g = x;
      }
      expect(g, isNotNull);
      final progress = <double>[];
      final r = await SkatTrainer.analyse(g!, samples: 4, rnd: Random(2), onProgress: progress.add);
      expect(r, isNotNull);
      expect(r!.tricks.length, 10);
      expect(r.tricks.every((t) => t.moves.length == 3), isTrue);
      expect(r.tricks.fold<int>(0, (a, t) => a + t.augen) + (g.tookSkat ? g.discarded : g.skat).fold<int>(0, (a, x) => a + Skat.augen(x)), 120);
      for (final t in r.tricks) {
        final mine = t.moves.where((m) => m.player == 0).single;
        expect(mine.grade, isNotNull);
        expect(mine.text, isNotEmpty, reason: 'Stich ${t.number}');
        for (final m in t.moves.where((m) => m.player != 0)) {
          expect(m.grade, isNull);
        }
      }
      expect(r.summary, isNotEmpty);
      expect(progress.last, closeTo(1, 1e-9));
      expect(r.notes, isNotEmpty);
    });

    test('Analyse auch beim Ramsch; ohne Verlauf kein Ergebnis', () async {
      final g = allPass(9);
      while (!g.over) {
        final p = g.current;
        g.play(p, SkatAi.chooseCard(g, p));
      }
      final r = await SkatTrainer.analyse(g, samples: 3, rnd: Random(5));
      expect(r, isNotNull);
      expect(r!.tricks.length, 10);
      final fresh = SkatGame.deal(Random(1), ['A', 'B', 'C'], dealer: 0);
      expect(await SkatTrainer.analyse(fresh), isNull);
    });
  });
}
