import 'dart:math';

import 'package:saber/data/games/cards.dart';

/// Karte auf dem Tisch mit Blickrichtung.
class KCard {
  KCard(this.card, {this.up = false});
  final PlayingCard card;
  bool up;
  KCard copy() => KCard(card, up: up);
}

/// Wo eine Karte liegt: Ablagestapel, Tableau-Spalte (ab [index]) oder Ablage (Foundation).
sealed class KPos {
  const KPos();
}

class KWaste extends KPos {
  const KWaste();
}

class KTableau extends KPos {
  const KTableau(this.col, [this.index = -1]);
  final int col;

  /// Ab dieser Karte in der Spalte (−1 = nur die oberste).
  final int index;
}

class KFoundation extends KPos {
  const KFoundation(this.suit);
  final Suit suit;
}

class _Snap {
  _Snap(this.tableau, this.foundation, this.stock, this.waste, this.moves);
  final List<List<KCard>> tableau;
  final Map<Suit, int> foundation;
  final List<KCard> stock;
  final List<KCard> waste;
  final int moves;
}

/// Klondike-Solitär: 7 Spalten, 4 Ablagen, Stapel mit 1 oder 3 Karten ziehen, unbegrenzt rückgängig.
class Klondike {
  Klondike.deal(Random rnd, {this.drawCount = 1}) {
    final cards = PlayingCard.shuffled(PlayingCard.deck(), rnd);
    var i = 0;
    for (var c = 0; c < 7; c++) {
      for (var r = 0; r <= c; r++) {
        tableau[c].add(KCard(cards[i++], up: r == c));
      }
    }
    while (i < cards.length) {
      stock.add(KCard(cards[i++]));
    }
  }

  final int drawCount;
  final List<List<KCard>> tableau = List.generate(7, (_) => <KCard>[]);
  final Map<Suit, int> foundation = {for (final s in Suit.values) s: 0};
  final List<KCard> stock = [];
  final List<KCard> waste = [];
  int moves = 0;
  final List<_Snap> _undo = [];

  bool get won => foundation.values.every((n) => n == 13);
  bool get canUndo => _undo.isNotEmpty;

  /// Darf [c] auf die Spalte mit oberster Karte [top] (null = leer)?
  static bool fitsTableau(PlayingCard c, PlayingCard? top) {
    if (top == null) return c.rank == 13;
    return top.red != c.red && top.rank == c.rank + 1;
  }

  bool fitsFoundation(PlayingCard c) => foundation[c.suit] == c.rank - 1;

  void _save() {
    _undo.add(_Snap([for (final col in tableau) [for (final k in col) k.copy()]], Map.of(foundation), [for (final k in stock) k.copy()], [for (final k in waste) k.copy()], moves));
  }

  void undo() {
    if (_undo.isEmpty) return;
    final s = _undo.removeLast();
    for (var i = 0; i < 7; i++) {
      tableau[i]
        ..clear()
        ..addAll(s.tableau[i]);
    }
    foundation
      ..clear()
      ..addAll(s.foundation);
    stock
      ..clear()
      ..addAll(s.stock);
    waste
      ..clear()
      ..addAll(s.waste);
    moves = s.moves;
  }

  /// Vom Stapel aufdecken; ist er leer, wird der Ablagestapel wieder zum Stapel.
  bool draw() {
    if (stock.isEmpty && waste.isEmpty) return false;
    _save();
    if (stock.isEmpty) {
      stock.addAll(waste.reversed.map((k) => KCard(k.card)));
      waste.clear();
    } else {
      for (var i = 0; i < drawCount && stock.isNotEmpty; i++) {
        final k = stock.removeLast()..up = true;
        waste.add(k);
      }
    }
    moves++;
    return true;
  }

  List<KCard>? _take(KPos from) {
    switch (from) {
      case KWaste():
        return waste.isEmpty ? null : [waste.last];
      case KTableau(:final col, :final index):
        final pile = tableau[col];
        if (pile.isEmpty) return null;
        final i = index < 0 ? pile.length - 1 : index;
        if (i >= pile.length || !pile[i].up) return null;
        return pile.sublist(i);
      case KFoundation(:final suit):
        final n = foundation[suit]!;
        return n == 0 ? null : [KCard(PlayingCard(suit, n), up: true)];
    }
  }

  void _remove(KPos from, int count) {
    switch (from) {
      case KWaste():
        waste.removeLast();
      case KTableau(:final col):
        final pile = tableau[col];
        pile.removeRange(pile.length - count, pile.length);
        if (pile.isNotEmpty && !pile.last.up) pile.last.up = true;
      case KFoundation(:final suit):
        foundation[suit] = foundation[suit]! - 1;
    }
  }

  /// Versucht den Zug; gibt zurück, ob er gültig war.
  bool move(KPos from, KPos to) {
    final cards = _take(from);
    if (cards == null || cards.isEmpty) return false;
    switch (to) {
      case KFoundation(:final suit):
        if (cards.length != 1 || cards.first.card.suit != suit || !fitsFoundation(cards.first.card)) return false;
        if (from is KFoundation) return false;
        _save();
        _remove(from, 1);
        foundation[suit] = foundation[suit]! + 1;
      case KTableau(:final col):
        if (from is KTableau && from.col == col) return false;
        final top = tableau[col].isEmpty ? null : tableau[col].last.card;
        if (!fitsTableau(cards.first.card, top)) return false;
        _save();
        final moved = [for (final k in cards) KCard(k.card, up: true)];
        _remove(from, cards.length);
        tableau[col].addAll(moved);
      case KWaste():
        return false;
    }
    moves++;
    return true;
  }

  /// Sendet die oberste Karte, wenn möglich, in die Ablage; liefert den Zug oder null.
  bool autoToFoundation(KPos from) {
    final cards = _take(from);
    if (cards == null || cards.length != 1) return false;
    if (from is KTableau && from.index >= 0 && from.index != tableau[from.col].length - 1) return false;
    return move(from, KFoundation(cards.first.card.suit));
  }
}
