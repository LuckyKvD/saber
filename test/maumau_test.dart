import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:saber/data/games/cards.dart';
import 'package:saber/data/games/maumau.dart';

const _names = ['Du', 'Anna', 'Bert', 'Cleo'];

MauMau _game({List<PlayingCard>? h0, List<PlayingCard>? h1, PlayingCard? top}) {
  final g = MauMau.deal(Random(1), _names);
  if (h0 != null) g.hands[0]..clear()..addAll(h0);
  if (h1 != null) g.hands[1]..clear()..addAll(h1);
  if (top != null) g.discard.add(top);
  return g;
}

void main() {
  test('Austeilen: 4 Spieler mit je 5 Karten, 32 Karten insgesamt, Startkarte ohne Sonderregel', () {
    for (var seed = 0; seed < 30; seed++) {
      final g = MauMau.deal(Random(seed), _names);
      expect(g.counts, [5, 5, 5, 5]);
      final all = [for (final h in g.hands) ...h, ...g.stock, ...g.discard];
      expect(all.toSet().length, 32);
      expect(g.discard.length, 1);
      expect([7, 8, 11].contains(g.top.rank), isFalse);
      expect(g.current, 0);
    }
  });

  test('Farbe oder Wert bedienen, Bube geht fast immer', () {
    final g = _game(top: const PlayingCard(Suit.hearts, 9));
    expect(g.canPlay(const PlayingCard(Suit.hearts, 13)), isTrue);
    expect(g.canPlay(const PlayingCard(Suit.spades, 9)), isTrue);
    expect(g.canPlay(const PlayingCard(Suit.spades, 13)), isFalse);
    expect(g.canPlay(const PlayingCard(Suit.spades, 11)), isTrue);
  });

  test('Legen: Karte wandert auf den Stapel, nächster Spieler ist dran', () {
    final g = _game(h0: [const PlayingCard(Suit.hearts, 13), const PlayingCard(Suit.clubs, 10)], top: const PlayingCard(Suit.hearts, 9));
    expect(g.play(const PlayingCard(Suit.clubs, 10)), isFalse);
    expect(g.play(const PlayingCard(Suit.hearts, 13)), isTrue);
    expect(g.top, const PlayingCard(Suit.hearts, 13));
    expect(g.current, 1);
    expect(g.hands[0].length, 1);
    expect(g.log.join(' '), contains('Mau'));
  });

  test('Sieben: nächster muss zwei ziehen, außer er legt selbst eine Sieben', () {
    final g = _game(h0: [const PlayingCard(Suit.hearts, 7), const PlayingCard(Suit.clubs, 10)], h1: [const PlayingCard(Suit.spades, 7), const PlayingCard(Suit.clubs, 13)], top: const PlayingCard(Suit.hearts, 9));
    g.play(const PlayingCard(Suit.hearts, 7));
    expect(g.pendingDraw, 2);
    expect(g.canPlay(const PlayingCard(Suit.hearts, 13)), isFalse);
    expect(g.canPlay(const PlayingCard(Suit.spades, 7)), isTrue);
    g.play(const PlayingCard(Suit.spades, 7));
    expect(g.pendingDraw, 4);
    final before = g.hands[2].length;
    g.draw();
    expect(g.hands[2].length, before + 4);
    expect(g.pendingDraw, 0);
    expect(g.current, 3);
  });

  test('Acht: der Nächste setzt aus', () {
    final g = _game(h0: [const PlayingCard(Suit.hearts, 8), const PlayingCard(Suit.clubs, 10)], top: const PlayingCard(Suit.hearts, 9));
    g.play(const PlayingCard(Suit.hearts, 8));
    expect(g.current, 2);
  });

  test('Bube: Farbe muss gewünscht werden und gilt für den Nächsten', () {
    final g = _game(h0: [const PlayingCard(Suit.hearts, 11), const PlayingCard(Suit.clubs, 10)], h1: [const PlayingCard(Suit.spades, 12), const PlayingCard(Suit.hearts, 13)], top: const PlayingCard(Suit.diamonds, 9));
    expect(g.play(const PlayingCard(Suit.hearts, 11)), isFalse);
    expect(g.play(const PlayingCard(Suit.hearts, 11), wishSuit: Suit.spades), isTrue);
    expect(g.activeSuit, Suit.spades);
    expect(g.canPlay(const PlayingCard(Suit.hearts, 13)), isFalse);
    expect(g.canPlay(const PlayingCard(Suit.spades, 12)), isTrue);
    g.play(const PlayingCard(Suit.spades, 12));
    expect(g.wish, isNull);
  });

  test('Ziehen und Passen; leerer Stapel wird aus dem Ablagestapel neu gemischt', () {
    final g = _game(h0: [const PlayingCard(Suit.clubs, 10)], top: const PlayingCard(Suit.hearts, 9));
    g.stock.clear();
    g.discard
      ..clear()
      ..addAll([const PlayingCard(Suit.spades, 1), const PlayingCard(Suit.spades, 13), const PlayingCard(Suit.hearts, 9)]);
    final got = g.draw();
    expect(got.length, 1);
    expect(g.drew, isTrue);
    expect(g.top, const PlayingCard(Suit.hearts, 9));
    expect(g.discard.length, 1);
    g.pass();
    expect(g.current, 1);
    expect(g.drew, isFalse);
  });

  test('Wer die letzte Karte legt, gewinnt', () {
    final g = _game(h0: [const PlayingCard(Suit.hearts, 13)], top: const PlayingCard(Suit.hearts, 9));
    g.play(const PlayingCard(Suit.hearts, 13));
    expect(g.winner, 0);
    expect(g.over, isTrue);
    expect(g.canPlay(const PlayingCard(Suit.hearts, 12)), isFalse);
  });

  test('Computer spielt ganze Partien zu Ende, ohne Karten zu verlieren', () {
    var finished = 0;
    for (var seed = 0; seed < 40; seed++) {
      final g = MauMau.deal(Random(seed), _names);
      // Der Mensch wird hier vom Computer vertreten.
      var guard = 0;
      while (!g.over && guard++ < 2000) {
        final p = g.current;
        final opts = g.playable(p);
        if (p == 0) {
          if (opts.isNotEmpty) {
            g.play(opts.first, wishSuit: opts.first.rank == 11 ? Suit.hearts : null);
          } else {
            g.draw();
            if (!g.over && g.current == 0) {
              final extra = g.playable(0);
              if (extra.isNotEmpty) {
                g.play(extra.first, wishSuit: extra.first.rank == 11 ? Suit.hearts : null);
              } else {
                g.pass();
              }
            }
          }
        } else {
          g.aiTurn();
        }
        final all = [for (final h in g.hands) ...h, ...g.stock, ...g.discard];
        expect(all.length, 32, reason: 'Seed $seed Zug $guard');
        expect(all.toSet().length, 32);
      }
      if (g.over) finished++;
    }
    expect(finished, greaterThanOrEqualTo(36));
  });

  test('Letzte Karte und Aktion je Spieler werden gemerkt', () {
    final g = MauMau.deal(Random(4), _names);
    expect(g.lastPlayed, everyElement(isNull));
    g.pass(); // Mensch setzt aus, damit die Computerspieler dran sind
    var guard = 0;
    while (g.current != 0 && guard++ < 10) {
      g.aiTurn();
    }
    // Wer schon dran war, hat eine Aktion vermerkt; wer eine Karte gelegt hat, dessen Karte ist gemerkt.
    for (var p = 1; p < 4; p++) {
      if (g.lastNote[p] == 'legt') expect(g.lastPlayed[p], isNotNull);
    }
    expect(g.lastNote.where((n) => n != null), isNotEmpty);
  });
}
