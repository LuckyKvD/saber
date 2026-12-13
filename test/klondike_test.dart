import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:saber/data/games/cards.dart';
import 'package:saber/data/games/klondike.dart';

void main() {
  test('Austeilen: 28 Karten im Tableau, 24 im Stapel, oberste offen', () {
    final g = Klondike.deal(Random(1));
    expect([for (final c in g.tableau) c.length], [1, 2, 3, 4, 5, 6, 7]);
    expect(g.stock.length, 24);
    expect(g.waste, isEmpty);
    for (final c in g.tableau) {
      expect(c.last.up, isTrue);
      expect(c.where((k) => k.up).length, 1);
    }
    final all = [for (final c in g.tableau) ...c.map((k) => k.card), ...g.stock.map((k) => k.card)];
    expect(all.toSet().length, 52);
  });

  test('Regeln Tableau und Ablage', () {
    expect(Klondike.fitsTableau(const PlayingCard(Suit.hearts, 5), const PlayingCard(Suit.spades, 6)), isTrue);
    expect(Klondike.fitsTableau(const PlayingCard(Suit.hearts, 5), const PlayingCard(Suit.diamonds, 6)), isFalse);
    expect(Klondike.fitsTableau(const PlayingCard(Suit.hearts, 12), null), isFalse);
    expect(Klondike.fitsTableau(const PlayingCard(Suit.hearts, 13), null), isTrue);
    final g = Klondike.deal(Random(1));
    expect(g.fitsFoundation(const PlayingCard(Suit.clubs, 1)), isTrue);
    expect(g.fitsFoundation(const PlayingCard(Suit.clubs, 2)), isFalse);
  });

  test('Ziehen deckt auf, leerer Stapel wird recycelt, rückgängig', () {
    final g = Klondike.deal(Random(2), drawCount: 3);
    expect(g.draw(), isTrue);
    expect(g.waste.length, 3);
    expect(g.stock.length, 21);
    expect(g.waste.every((k) => k.up), isTrue);
    g.undo();
    expect(g.waste, isEmpty);
    expect(g.stock.length, 24);
    for (var i = 0; i < 8; i++) {
      g.draw();
    }
    expect(g.stock, isEmpty);
    expect(g.waste.length, 24);
    g.draw();
    expect(g.stock.length, 24);
    expect(g.waste, isEmpty);
    expect(g.stock.every((k) => !k.up), isTrue);
  });

  test('Zug in die Ablage und zurück, Aufdecken der Folgekarte', () {
    final g = Klondike.deal(Random(3));
    for (final c in g.tableau) {
      c.clear();
    }
    g.tableau[0]
      ..add(KCard(const PlayingCard(Suit.spades, 9)))
      ..add(KCard(const PlayingCard(Suit.hearts, 1), up: true));
    expect(g.move(const KTableau(0), const KFoundation(Suit.hearts)), isTrue);
    expect(g.foundation[Suit.hearts], 1);
    expect(g.tableau[0].last.up, isTrue);
    expect(g.move(const KTableau(0), const KFoundation(Suit.spades)), isFalse);
    g.undo();
    expect(g.foundation[Suit.hearts], 0);
    expect(g.tableau[0].length, 2);
    expect(g.tableau[0].first.up, isFalse);
  });

  test('Mehrere Karten verschieben, König auf leere Spalte', () {
    final g = Klondike.deal(Random(4));
    for (final c in g.tableau) {
      c.clear();
    }
    g.tableau[0]
      ..add(KCard(const PlayingCard(Suit.clubs, 13), up: true))
      ..add(KCard(const PlayingCard(Suit.hearts, 12), up: true))
      ..add(KCard(const PlayingCard(Suit.spades, 11), up: true));
    expect(g.move(const KTableau(0, 1), const KTableau(1)), isFalse);
    expect(g.move(const KTableau(0, 0), const KTableau(1)), isTrue);
    expect(g.tableau[0], isEmpty);
    expect(g.tableau[1].length, 3);
    expect(g.move(const KTableau(1, 0), const KTableau(1)), isFalse);
  });

  test('Gewonnen, wenn alle Ablagen voll sind', () {
    final g = Klondike.deal(Random(5));
    expect(g.won, isFalse);
    for (final s in Suit.values) {
      g.foundation[s] = 13;
    }
    expect(g.won, isTrue);
  });

  Klondike leer() {
    final g = Klondike.deal(Random(9));
    for (final c in g.tableau) {
      c.clear();
    }
    g.stock.clear();
    return g;
  }

  test('Hilfe: Ablage zuerst', () {
    final g = leer();
    g.tableau[0].add(KCard(const PlayingCard(Suit.hearts, 1), up: true));
    final h = g.hint()!;
    expect(h.isDraw, isFalse);
    expect(h.to, isA<KFoundation>());
    expect((h.to as KFoundation).suit, Suit.hearts);
  });

  test('Hilfe: Zug, der eine verdeckte Karte freilegt', () {
    final g = leer();
    g.tableau[0]
      ..add(KCard(const PlayingCard(Suit.spades, 9)))
      ..add(KCard(const PlayingCard(Suit.hearts, 7), up: true));
    g.tableau[1].add(KCard(const PlayingCard(Suit.spades, 8), up: true));
    final h = g.hint()!;
    expect(h.from, isA<KTableau>());
    expect((h.from as KTableau).col, 0);
    expect((h.to as KTableau).col, 1);
    expect(g.move(h.from!, h.to!), isTrue);
    expect(g.tableau[0].last.up, isTrue);
  });

  test('Hilfe: vom Ablagestapel auf die Spalte', () {
    final g = leer();
    g.tableau[2].add(KCard(const PlayingCard(Suit.spades, 8), up: true));
    g.waste.add(KCard(const PlayingCard(Suit.hearts, 7), up: true));
    final h = g.hint()!;
    expect(h.from, isA<KWaste>());
    expect((h.to as KTableau).col, 2);
  });

  test('Hilfe: Stapel ziehen, aber nicht endlos', () {
    final g = leer();
    g.stock
      ..add(KCard(const PlayingCard(Suit.clubs, 2)))
      ..add(KCard(const PlayingCard(Suit.diamonds, 4)));
    var draws = 0;
    for (var i = 0; i < 50; i++) {
      final h = g.hint();
      if (h == null) break;
      expect(h.isDraw, isTrue);
      g.draw();
      draws++;
    }
    expect(draws, greaterThan(1));
    expect(draws, lessThan(10));
    expect(g.hint(), isNull);
  });

  test('canMove ändert nichts', () {
    final g = leer();
    g.tableau[0].add(KCard(const PlayingCard(Suit.hearts, 1), up: true));
    expect(g.canMove(const KTableau(0), const KFoundation(Suit.hearts)), isTrue);
    expect(g.tableau[0].length, 1);
    expect(g.foundation[Suit.hearts], 0);
    expect(g.canMove(const KTableau(0), const KFoundation(Suit.spades)), isFalse);
  });
}
