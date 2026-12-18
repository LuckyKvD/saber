import 'dart:convert';
import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:saber/data/games/cards.dart';
import 'package:saber/data/games/skat.dart';
import 'package:saber/data/games/skat_ai.dart';

const bC = PlayingCard(Suit.clubs, 11), bS = PlayingCard(Suit.spades, 11), bH = PlayingCard(Suit.hearts, 11), bD = PlayingCard(Suit.diamonds, 11);

/// Ein Spiel im Stand „angesagt“: Kreuz, nach dem Drücken. [kontra] schaltet das Kontra/Re-Fenster ein.
SkatGame announced({bool kontra = false, bool bockGame = false, bool bockOn = false}) {
  for (var seed = 0; seed < 200; seed++) {
    final g = SkatGame.deal(Random(seed), ['A', 'B', 'C'], dealer: seed % 3)
      ..kontraEnabled = kontra
      ..bockEnabled = bockOn
      ..bock = bockGame;
    var guard = 0;
    while (g.phase == SkatPhase.bidding && guard++ < 60) {
      SkatAi.bidStep(g, g.hands[g.actor]);
    }
    if (g.phase != SkatPhase.skatChoice) continue;
    g.takeSkat();
    expect(g.discard(g.hands[g.declarer].take(2).toList()), isTrue);
    expect(g.announce(SkatKind.clubs), isTrue);
    return g;
  }
  fail('Kein Spiel mit Alleinspieler gefunden');
}

void playOut(SkatGame g) {
  var guard = 0;
  while (!g.over) {
    if (++guard > 60) fail('Spiel hängt');
    final p = g.current;
    expect(g.play(p, SkatAi.chooseCard(g, p)), isTrue);
  }
}

/// Spiel, in dem Spieler 0 alle vier Buben und sechs Kreuz hat (Kreuz angesagt, aus der Hand).
SkatGame crushing({SkatKind kind = SkatKind.clubs, bool announce = false}) {
  final g = SkatGame.deal(Random(1), ['A', 'B', 'C'], dealer: 2);
  final mine = [bC, bS, bH, bD, for (final r in [1, 10, 13, 12, 9, 8]) PlayingCard(Suit.clubs, r)];
  final rest = [
    for (final c in Skat.deck)
      if (!mine.contains(c)) c,
  ]..shuffle(Random(3));
  g.hands[0] = List.of(mine);
  g.hands[1] = rest.sublist(0, 10);
  g.hands[2] = rest.sublist(10, 20);
  g.skat = rest.sublist(20, 22);
  g.declarer = 0;
  g.bid = 18;
  g.hand = true;
  g.spitzenCards = List.of(mine);
  g.phase = SkatPhase.announce;
  if (announce) expect(g.announce(kind), isTrue);
  return g;
}

void main() {
  group('Kontra und Re', () {
    test('Ohne Einschalten gibt es kein Fenster', () {
      final g = announced();
      expect(g.kontraOpen, isFalse);
      expect(g.actor, g.current);
      expect(g.playStart, isNotNull);
    });

    test('Fenster: Gegenspieler zuerst, vor der ersten Karte darf niemand ausspielen', () {
      final g = announced(kontra: true);
      expect(g.kontraOpen, isTrue);
      expect(g.kontraActor, (g.declarer + 1) % 3);
      expect(g.actor, (g.declarer + 1) % 3);
      final p = g.current;
      expect(g.play(p, g.legalCards(p).first), isFalse);
      expect(g.playStart, isNull, reason: 'Startstand erst nach dem Fenster');
    });

    test('Beide Gegenspieler verzichten: Fenster zu, Faktor 1', () {
      final g = announced(kontra: true);
      g.kontraDecline();
      expect(g.kontraOpen, isTrue);
      g.kontraDecline();
      expect(g.kontraOpen, isFalse);
      expect(g.kontra, 0);
      expect(g.factor, 1);
      expect(g.playStart, isNotNull);
    });

    test('Kontra, dann Re: Faktor 4 und Abrechnung', () {
      final g = announced(kontra: true);
      final by = g.kontraActor!;
      g.sayKontra();
      expect(g.kontra, 1);
      expect(g.kontraBy, by);
      expect(g.declarerMayRe, isTrue);
      expect(g.actor, g.declarer);
      expect(g.factor, 2);
      g.sayRe();
      expect(g.kontra, 2);
      expect(g.kontraOpen, isFalse);
      expect(g.factor, 4);
      playOut(g);
      final r = g.result!;
      expect(r.factor, 4);
      expect(g.scores()[g.declarer], r.won ? 50 + r.value * 4 : -50 - 2 * r.value * 4);
      expect(r.notes.any((n) => n.contains('Re')), isTrue);
    });

    test('Kontra, Alleinspieler verzichtet auf Re: Faktor 2', () {
      final g = announced(kontra: true);
      g.sayKontra();
      g.kontraDecline();
      expect(g.kontraOpen, isFalse);
      expect(g.factor, 2);
      playOut(g);
      expect(g.result!.factor, 2);
    });

    test('Speichern mitten im Fenster', () {
      final g = announced(kontra: true);
      g.sayKontra();
      final back = SkatGame.fromJson(jsonDecode(jsonEncode(g.toJson())) as Map<String, dynamic>)!;
      expect(back.kontraOpen, isTrue);
      expect(back.kontra, 1);
      expect(back.declarerMayRe, isTrue);
      back.sayRe();
      expect(back.factor, 4);
    });

    test('Der Trainer-Startstand kommt nach dem Fenster und lässt sich nachspielen', () {
      final g = announced(kontra: true);
      g.sayKontra();
      g.kontraDecline();
      playOut(g);
      final re = SkatGame.fromJson(g.playStart!, check: false)!;
      expect(re.kontraOpen, isFalse);
      for (final m in g.moves) {
        expect(re.play(m[0], PlayingCard(Suit.values[m[1]], m[2])), isTrue);
      }
      expect(re.over, isTrue);
    });
  });

  group('Bockrunden', () {
    test('Bockspiel verdoppelt die Abrechnung', () {
      final g = announced(bockGame: true, bockOn: true);
      expect(g.factor, 2);
      playOut(g);
      final r = g.result!;
      expect(r.factor, 2);
      expect(g.scores()[g.declarer], r.won ? 50 + r.value * 2 : -50 - 2 * r.value * 2);
      expect(r.notes.any((n) => n.contains('Bock')), isTrue);
    });

    test('Kontra löst drei Bockspiele aus, jedes Bockspiel zählt eines ab', () {
      final s = SkatSeries();
      final g = announced(kontra: true, bockOn: true);
      g.sayKontra();
      g.kontraDecline();
      playOut(g);
      s.add(g);
      expect(s.bockLeft, 3);
      final b = announced(bockGame: true, bockOn: true);
      playOut(b);
      s.add(b);
      expect(s.bockLeft, 2);
      final back = SkatSeries.fromJson(jsonDecode(jsonEncode(s.toJson())));
      expect(back.bockLeft, 2);
    });

    test('Ohne eingeschaltetes Bock löst nichts aus', () {
      final s = SkatSeries();
      final g = announced(kontra: true);
      g.sayKontra();
      g.kontraDecline();
      playOut(g);
      s.add(g);
      expect(s.bockLeft, 0);
    });

    test('Ramsch im Bockspiel zählt doppelt', () {
      final g = SkatGame.deal(Random(5), ['A', 'B', 'C'], dealer: 1, ramschEnabled: true)
        ..bock = true
        ..bockEnabled = true;
      while (g.phase == SkatPhase.bidding) {
        if (g.forced) {
          g.forcedPass();
        } else if (g.awaitingHear) {
          g.passHear();
        } else {
          g.passCall();
        }
      }
      expect(g.ramsch, isTrue);
      playOut(g);
      final through = g.tricksWon.indexOf(10);
      if (through >= 0) {
        expect(g.scores()[through], 240);
      } else {
        final most = g.ramschAugen.reduce(max);
        for (var i = 0; i < 3; i++) {
          expect(g.scores()[i], g.ramschAugen[i] == most ? -2 * most : 0);
        }
      }
      final s = SkatSeries()..add(g);
      expect(s.bockLeft, 3, reason: 'Ramsch löst Bockspiele aus');
    });
  });

  group('Computer: Ouvert, Kontra, Re', () {
    const cfg = SkatAiConfig(play: 6, bid: 6);

    test('Erdrückende Hand: Computer spielt Ouvert, schwache Hand nie', () {
      final g = crushing();
      expect(SkatAi.wantsOuvert(g, SkatKind.clubs, cfg: cfg, rnd: Random(2)), isTrue);
      expect(SkatAi.wantsOuvert(g, SkatKind.clubs, rnd: Random(2)), isFalse, reason: 'ohne Rechnen nie');
      final weak = SkatGame.deal(Random(8), ['A', 'B', 'C'], dealer: 0);
      weak
        ..declarer = 1
        ..hand = true
        ..bid = 18
        ..spitzenCards = List.of(weak.hands[1])
        ..phase = SkatPhase.announce;
      expect(SkatAi.wantsOuvert(weak, SkatKind.clubs, cfg: cfg, rnd: Random(2)), isFalse);
    });

    test('Ouvert ohne Hand gibt es nur bei Null', () {
      final g = crushing();
      g.hand = false;
      expect(SkatAi.wantsOuvert(g, SkatKind.clubs, cfg: cfg, rnd: Random(2)), isFalse);
    });

    test('Ouvert-Spiel läuft zu Ende und gewinnt mit erdrückender Hand', () {
      final g = crushing();
      expect(g.announce(SkatKind.clubs, ouvert: true), isTrue);
      playOut(g);
      final r = g.result!;
      expect(r.ouvert, isTrue);
      expect(r.won, isTrue);
      expect(g.tricksWon[0], 10);
    });

    test('Re bei sicherem Spiel, Kontra nur mit erdrückender Gegenhand', () {
      final sure = crushing(announce: true);
      expect(SkatAi.wantsRe(sure, cfg: cfg, rnd: Random(4)), isTrue);
      expect(SkatAi.wantsKontra(sure, 0, cfg: cfg, rnd: Random(4)), isFalse, reason: 'der Alleinspieler sagt kein Kontra');
      expect(SkatAi.wantsRe(sure, rnd: Random(4)), isFalse, reason: 'ohne Rechnen nie');
      expect(SkatAi.wantsKontra(sure, 1, rnd: Random(4)), isFalse, reason: 'ohne Rechnen nie');

      // Gegenspieler 1 hält alle vier Buben und sechs Karo, Karo ist Trumpf.
      final g = SkatGame.deal(Random(2), ['A', 'B', 'C'], dealer: 2);
      final strong = [bC, bS, bH, bD, for (final r in [1, 10, 13, 12, 9, 8]) PlayingCard(Suit.diamonds, r)];
      final rest = [
        for (final c in Skat.deck)
          if (!strong.contains(c)) c,
      ]..shuffle(Random(9));
      g.hands[1] = List.of(strong);
      g.hands[0] = rest.sublist(0, 10);
      g.hands[2] = rest.sublist(10, 20);
      g.skat = rest.sublist(20, 22);
      g.declarer = 0;
      g.bid = 18;
      g.hand = true;
      g.spitzenCards = List.of(g.hands[0]);
      g.phase = SkatPhase.announce;
      expect(g.announce(SkatKind.diamonds), isTrue);
      expect(SkatAi.wantsKontra(g, 1, cfg: cfg, rnd: Random(5)), isTrue);
      expect(SkatAi.wantsRe(g, cfg: cfg, rnd: Random(5)), isFalse);
    });

    test('Mit offenem Kontra-Fenster rechnet die KI trotzdem (Fenster der Kopie wird geschlossen)', () {
      final g = SkatGame.deal(Random(1), ['A', 'B', 'C'], dealer: 2)..kontraEnabled = true;
      final mine = [bC, bS, bH, bD, for (final r in [1, 10, 13, 12, 9, 8]) PlayingCard(Suit.clubs, r)];
      final rest = [
        for (final c in Skat.deck)
          if (!mine.contains(c)) c,
      ];
      g.hands[0] = List.of(mine);
      g.hands[1] = rest.sublist(0, 10);
      g.hands[2] = rest.sublist(10, 20);
      g.skat = rest.sublist(20, 22);
      g.declarer = 0;
      g.bid = 18;
      g.hand = true;
      g.spitzenCards = List.of(mine);
      g.phase = SkatPhase.announce;
      expect(g.announce(SkatKind.clubs), isTrue);
      expect(g.kontraOpen, isTrue);
      expect(SkatAi.wantsRe(g, cfg: cfg, rnd: Random(4)), isTrue);
      expect(g.kontraOpen, isTrue, reason: 'das echte Spiel bleibt unverändert');
    });
  });
}
