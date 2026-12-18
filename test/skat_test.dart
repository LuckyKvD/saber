import 'dart:convert';
import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:saber/data/games/cards.dart';
import 'package:saber/data/games/game_stats.dart';
import 'package:saber/data/games/skat.dart';
import 'package:saber/data/games/skat_ai.dart';

PlayingCard c(Suit s, int r) => PlayingCard(s, r);
const bC = PlayingCard(Suit.clubs, 11), bS = PlayingCard(Suit.spades, 11), bH = PlayingCard(Suit.hearts, 11), bD = PlayingCard(Suit.diamonds, 11);

SkatResult eval(SkatKind k, {bool hand = false, bool sa = false, bool wa = false, int bid = 18, List<PlayingCard> cards = const [bC], int augen = 70, int tricks = 5}) =>
    SkatResult.evaluate(kind: k, hand: hand, schneiderAnn: sa, schwarzAnn: wa, bid: bid, declarerCards: cards, declarerAugen: augen, declarerTricks: tricks);

void main() {
  statsTests();
  group('Reizwerte', () {
    test('Reihenfolge wie in der Skatordnung', () {
      expect(Skat.bidValues.take(20).toList(), [18, 20, 22, 23, 24, 27, 30, 33, 35, 36, 40, 44, 45, 46, 48, 50, 54, 55, 59, 60]);
      expect(Skat.nextBid(0), 18);
      expect(Skat.nextBid(24), 27);
      expect(Skat.bidAtMost(26), 24);
      expect(Skat.bidAtMost(17), 0);
    });
  });

  group('Karten', () {
    test('Augen und 120 insgesamt', () {
      expect(Skat.deck.fold<int>(0, (a, x) => a + Skat.augen(x)), 120);
      expect(Skat.deck.length, 32);
    });

    test('Spitzen: mit und ohne, Farbspiel zählt Trümpfe weiter', () {
      expect(Skat.spitzen([bC, bS, c(Suit.hearts, 1)], SkatKind.grand), (withTop: true, count: 2));
      expect(Skat.spitzen([bD, c(Suit.clubs, 1)], SkatKind.grand), (withTop: false, count: 3));
      expect(Skat.spitzen([bS, bH], SkatKind.hearts), (withTop: false, count: 1));
      final all = [bC, bS, bH, bD, c(Suit.hearts, 1), c(Suit.hearts, 10), c(Suit.hearts, 13)];
      expect(Skat.spitzen(all, SkatKind.hearts), (withTop: true, count: 7));
      expect(Skat.spitzen([bC, bS, bH, bD, ...[1, 10, 13, 12, 9, 8, 7].map((r) => c(Suit.hearts, r))], SkatKind.hearts).count, 11);
    });

    test('Stichgewinner Farbspiel: Bube sticht Trumpf, Trumpf sticht Farbe', () {
      const k = SkatKind.hearts;
      expect(Skat.trickWinner([c(Suit.clubs, 1), c(Suit.hearts, 7), c(Suit.clubs, 10)], k), 1);
      expect(Skat.trickWinner([c(Suit.clubs, 7), c(Suit.hearts, 7), bD], k), 2);
      expect(Skat.trickWinner([c(Suit.clubs, 7), c(Suit.diamonds, 1), c(Suit.clubs, 9)], k), 2);
      expect(Skat.trickWinner([c(Suit.clubs, 10), c(Suit.clubs, 13), c(Suit.clubs, 1)], k), 2);
      expect(Skat.trickWinner([bS, bC, bH], SkatKind.grand), 1);
    });

    test('Stichgewinner Null: Dame über Bube über Zehn', () {
      expect(Skat.trickWinner([c(Suit.diamonds, 10), bD, c(Suit.diamonds, 12)], SkatKind.nullGame), 2);
      expect(Skat.trickWinner([c(Suit.diamonds, 7), c(Suit.hearts, 1), c(Suit.diamonds, 8)], SkatKind.nullGame), 2);
    });

    test('Bedienpflicht: Trumpf bedienen, Buben sind Trumpf', () {
      const k = SkatKind.hearts;
      final hand = [bD, c(Suit.hearts, 9), c(Suit.clubs, 1), c(Suit.clubs, 7)];
      expect(Skat.legal(hand, [c(Suit.hearts, 7)], k).toSet(), {bD, c(Suit.hearts, 9)});
      expect(Skat.legal(hand, [c(Suit.clubs, 10)], k).toSet(), {c(Suit.clubs, 1), c(Suit.clubs, 7)});
      expect(Skat.legal(hand, [c(Suit.spades, 10)], k).length, 4, reason: 'nicht bedienbar: frei');
      expect(Skat.legal(hand, [bC], SkatKind.grand).toSet(), {bD});
      expect(Skat.legal(hand, [], k).length, 4);
    });
  });

  group('Abrechnung', () {
    test('einfach gewonnen: mit 1 spielt 2, Kreuz = 24, plus 50', () {
      final r = eval(SkatKind.clubs);
      expect(r.won, isTrue);
      expect(r.multiplier, 2);
      expect(r.value, 24);
      expect(r.declarerScore, 74);
      expect(r.opponentScore, 0);
    });

    test('Schneider: +1', () {
      final r = eval(SkatKind.clubs, augen: 95, tricks: 8);
      expect(r.value, 36);
      expect(r.declarerScore, 86);
    });

    test('verloren: minus 50 und doppelter Wert, Gegner je 40', () {
      final r = eval(SkatKind.clubs, augen: 50, tricks: 4);
      expect(r.won, isFalse);
      expect(r.value, 24);
      expect(r.declarerScore, -98);
      expect(r.opponentScore, 40);
    });

    test('Alleinspieler Schneider und Schwarz im verlorenen Spiel', () {
      final r = eval(SkatKind.hearts, augen: 22, tricks: 0, bid: 18);
      // mit 1 spielt 2, Schneider +1, Schwarz +1 -> Multiplikator 4, Herz 10
      expect(r.multiplier, 4);
      expect(r.value, 40);
      expect(r.declarerScore, -130);
    });

    test('überreizt: Reizwert 48, Herz, Wert 20 -> Vielfaches 50, verloren', () {
      final r = eval(SkatKind.hearts, cards: [bC], bid: 48, augen: 80, tricks: 6);
      expect(r.overbid, isTrue);
      expect(r.won, isFalse);
      expect(r.value, 50);
      expect(r.declarerScore, -150);
    });

    test('Hand mit Schwarz angesagt und gewonnen', () {
      // Grand mit 2: Spiel 3, Hand +1, Schneider +1, Schwarz +1, Schneider angesagt +1, Schwarz angesagt +1 = 8
      final r = eval(SkatKind.grand, hand: true, sa: true, wa: true, cards: [bC, bS], augen: 120, tricks: 10, bid: 48);
      expect(r.won, isTrue);
      expect(r.multiplier, 8);
      expect(r.value, 192);
      expect(r.declarerScore, 242);
    });

    test('Schneider angesagt, aber nur 80 Augen: verloren', () {
      final r = eval(SkatKind.diamonds, hand: true, sa: true, cards: [bC], augen: 80, tricks: 7, bid: 18);
      expect(r.won, isFalse);
      // mit 1 spielt 2, Hand +1, Schneider angesagt +1 = 4, Karo 9
      expect(r.value, 36);
      expect(r.declarerScore, -122);
    });

    test('Null: 23, Hand 35, verloren bei einem Stich', () {
      expect(eval(SkatKind.nullGame, tricks: 0, bid: 23).declarerScore, 73);
      expect(eval(SkatKind.nullGame, hand: true, tricks: 0, bid: 35).declarerScore, 85);
      final lost = eval(SkatKind.nullGame, tricks: 1, bid: 18);
      expect(lost.won, isFalse);
      expect(lost.declarerScore, -96);
      expect(lost.opponentScore, 40);
    });

    test('Speichern und Lesen des Ergebnisses', () {
      final r = eval(SkatKind.clubs, augen: 95, tricks: 8);
      final back = SkatResult.fromJson(jsonDecode(jsonEncode(r.toJson())))!;
      expect(back.value, r.value);
      expect(back.notes, r.notes);
      expect(SkatResult.fromJson('Quatsch'), isNull);
    });
  });

  group('Reizen', () {
    SkatGame fresh() => SkatGame.deal(Random(7), ['A', 'B', 'C'], dealer: 0);

    test('Mittelhand beginnt, Vorhand hört', () {
      final g = fresh();
      expect(g.forehand, 1);
      expect(g.middlehand, 2);
      expect(g.actor, 2);
      g.call();
      expect(g.bid, 18);
      expect(g.actor, 1);
      g.hold();
      expect(g.actor, 2);
      expect(g.nextCall, 20);
    });

    test('Mittelhand 18 20, Vorhand weg, Hinterhand passt: Mittelhand spielt mit 20', () {
      final g = fresh();
      g.call();
      g.hold();
      g.call();
      g.passHear();
      expect(g.stage, 2);
      expect(g.caller, 0);
      expect(g.hearer, 2);
      g.passCall();
      expect(g.phase, SkatPhase.skatChoice);
      expect(g.declarer, 2);
      expect(g.bid, 20);
    });

    test('alle passen: Vorhand kann mit 18 spielen oder einpassen', () {
      final g = fresh();
      g.passCall(); // Mittelhand weg
      expect(g.caller, 0);
      expect(g.hearer, 1);
      g.passCall(); // Hinterhand weg
      expect(g.forced, isTrue);
      expect(g.actor, 1);
      g.forcedPass();
      expect(g.passedOut, isTrue);
      expect(g.over, isTrue);
      expect(g.scores(), [0, 0, 0]);

      final h = fresh()..passCall()..passCall();
      h.forcedPlay();
      expect(h.declarer, 1);
      expect(h.bid, 18);
      expect(h.phase, SkatPhase.skatChoice);
    });

    test('Hinterhand überreizt Mittelhand', () {
      final g = fresh();
      g.call();
      g.passHear(); // Vorhand weg, Mittelhand hat 18
      expect(g.hearer, 2);
      g.call(); // Hinterhand sagt 20
      expect(g.bid, 20);
      g.passHear(); // Mittelhand weg
      expect(g.declarer, 0);
    });

    test('Skat aufnehmen, drücken, ansagen', () {
      final g = fresh();
      g.call();
      g.passHear();
      g.passCall();
      expect(g.declarer, 2);
      g.takeSkat();
      expect(g.hands[2].length, 12);
      expect(g.discard([g.hands[2][0], g.hands[2][0]]), isFalse);
      expect(g.discard([g.hands[2][0], g.hands[2][1]]), isTrue);
      expect(g.hands[2].length, 10);
      expect(g.announce(SkatKind.hearts, schneider: true), isFalse, reason: 'Ansage nur bei Hand');
      expect(g.announce(SkatKind.hearts), isTrue);
      expect(g.phase, SkatPhase.play);
      expect(g.current, 1);
    });

    test('Null nur, wenn der Wert den Reizwert deckt', () {
      final g = fresh();
      g.call();
      g.hold();
      for (var i = 0; i < 5; i++) {
        g.call();
        g.hold();
      }
      g.call();
      g.passHear();
      g.passCall();
      g.playHand();
      expect(g.bid, greaterThan(23));
      expect(g.canAnnounce(SkatKind.nullGame), g.bid <= 35);
    });
  });

  group('Ganze Spiele mit Computerspielern', () {
    SkatGame playOut(int seed, {bool checkJson = false}) {
      final g = SkatGame.deal(Random(seed), ['A', 'B', 'C'], dealer: seed % 3);
      var guard = 0;
      while (!g.over) {
        if (++guard > 200) fail('Spiel hängt (Seed $seed, Phase ${g.phase})');
        switch (g.phase) {
          case SkatPhase.bidding:
            SkatAi.bidStep(g, g.hands[g.actor]);
          case SkatPhase.skatChoice:
            g.takeSkat();
          case SkatPhase.discard:
            final pick = SkatAi.chooseGame(g.hands[g.declarer], g.bid);
            expect(g.discard(pick.discard), isTrue);
            // Spielart merken, indem sofort angesagt wird
            expect(g.announce(pick.kind), isTrue, reason: 'Ansage ${pick.kind} bei Reizwert ${g.bid}');
          case SkatPhase.announce:
            fail('unerwartet');
          case SkatPhase.play:
            final p = g.current;
            final card = SkatAi.chooseCard(g, p);
            expect(g.legalCards(p), contains(card));
            expect(g.play(p, card), isTrue);
          case SkatPhase.finished:
            break;
        }
        if (checkJson) {
          final back = SkatGame.fromJson(jsonDecode(jsonEncode(g.toJson())) as Map<String, dynamic>);
          expect(back, isNotNull, reason: 'Speicherstand in Phase ${g.phase} (Seed $seed, guard $guard)');
          expect(back!.phase, g.phase);
          expect(back.current, g.current);
        }
      }
      return g;
    }

    test('300 Spiele laufen zu Ende, Augen ergeben 120, Speichern klappt', () {
      var passed = 0, won = 0, lost = 0, nulls = 0;
      for (var seed = 0; seed < 300; seed++) {
        final g = playOut(seed, checkJson: seed < 25);
        if (g.passedOut) {
          passed++;
          continue;
        }
        final skatAugen = (g.tookSkat ? g.discarded : g.skat).fold<int>(0, (a, x) => a + Skat.augen(x));
        expect(g.augenWon.fold<int>(0, (a, b) => a + b) + skatAugen, 120, reason: 'Seed $seed');
        expect(g.tricksWon.fold<int>(0, (a, b) => a + b), 10);
        final r = g.result!;
        expect(r.value, greaterThan(0));
        if (r.won) {
          won++;
          expect(g.scores()[g.declarer], r.value + 50);
        } else {
          lost++;
          expect(g.scores()[g.declarer], -50 - 2 * r.value);
        }
        if (r.kind == SkatKind.nullGame) nulls++;
        final opp = [for (var i = 0; i < 3; i++) if (i != g.declarer) g.scores()[i]];
        expect(opp.every((x) => x == r.opponentScore), isTrue);
      }
      // ignore: avoid_print
      print('Skat-Simulation: eingepasst $passed, gewonnen $won, verloren $lost, Null $nulls');
      expect(passed, lessThan(230), reason: 'Der Computer reizt zu selten');
      expect(won, greaterThan(15));
      expect(lost, greaterThan(0));
    });

    test('Serie: Punkte summieren, Geber wechselt', () {
      final s = SkatSeries();
      for (var seed = 0; seed < 6; seed++) {
        final g = playOut(seed + 40);
        s.add(g);
      }
      expect(s.games, 6);
      final total = s.points.fold<int>(0, (a, b) => a + b);
      expect(total, s.lines.fold<int>(0, (a, l) => a + l.points.fold<int>(0, (x, y) => x + y)));
      final back = SkatSeries.fromJson(jsonDecode(jsonEncode(s.toJson())));
      expect(back.points, s.points);
      expect(back.games, 6);
    });
  });
}

void statsTests() {
  group('Skat-Statistik', () {
    test('Spiele zählen, bestes Spiel, Verlauf, Speichern', () {
      final s = GameStats()
        ..skatDone(kind: 2, value: 40, role: 0, won: true, points: 90)
        ..skatDone(kind: 0, value: 24, role: 0, won: false, points: -98)
        ..skatDone(kind: 4, value: 48, role: 1, won: true, points: 40)
        ..skatDone(kind: -1, value: 0, role: 2, won: false, points: 0)
        ..skatSeriesDone(30)
        ..skatSeriesDone(10);
      expect(s.skat.games, 4);
      expect(s.skat.declared, 2);
      expect(s.skat.declaredWon, 1);
      expect(s.skat.defended, 1);
      expect(s.skat.defendedWon, 1);
      expect(s.skat.passedOut, 1);
      expect(s.skat.points, 32);
      expect(s.skat.bestValue, 40);
      expect(s.skat.bestSeries, 30);
      final back = GameStats.parse(s.toJson()).skat;
      expect(back.history.length, 4);
      expect(back.history.first.value, 40);
      expect(back.points, 32);
      expect(back.bestSeries, 30);
    });

    test('Verlauf behält nur die letzten 40 Spiele', () {
      final s = GameStats();
      for (var i = 0; i < 55; i++) {
        s.skatDone(kind: 3, value: 18, role: 0, won: true, points: i);
      }
      expect(s.skat.history.length, 40);
      expect(s.skat.history.last.points, 54);
    });
  });
}
