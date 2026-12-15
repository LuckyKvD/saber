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

/// Vorschlag der Lösungshilfe: [from] nach [to], oder (bei [isDraw]) den Stapel ziehen.
class KHint {
  const KHint(this.from, this.to) : isDraw = false;
  const KHint.draw()
    : from = null,
      to = null,
      isDraw = true;
  final KPos? from;
  final KPos? to;
  final bool isDraw;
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

  Klondike._blank(this.drawCount);

  final int drawCount;
  final List<List<KCard>> tableau = List.generate(7, (_) => <KCard>[]);
  final Map<Suit, int> foundation = {for (final s in Suit.values) s: 0};
  final List<KCard> stock = [];
  final List<KCard> waste = [];
  int moves = 0;
  int _idle = 0; // Züge des Stapels seit dem letzten echten Zug
  final List<_Snap> _undo = [];

  /// Speicherstand (Karten, Zähler und die letzten [maxUndo] Züge zum Zurücknehmen).
  Map<String, dynamic> toJson({int maxUndo = 40}) {
    List<List<int>> cards(List<KCard> l) => [for (final k in l) [k.card.suit.index, k.card.rank, k.up ? 1 : 0]];
    final undo = _undo.length > maxUndo ? _undo.sublist(_undo.length - maxUndo) : _undo;
    return {
      'd': drawCount,
      'm': moves,
      'i': _idle,
      't': [for (final c in tableau) cards(c)],
      'f': [for (final su in Suit.values) foundation[su]],
      's': cards(stock),
      'w': cards(waste),
      'u': [
        for (final u in undo)
          {
            't': [for (final c in u.tableau) cards(c)],
            'f': [for (final su in Suit.values) u.foundation[su]],
            's': cards(u.stock),
            'w': cards(u.waste),
            'm': u.moves,
          },
      ],
    };
  }

  /// Liest einen Speicherstand; bei kaputten oder unstimmigen Daten null.
  static Klondike? fromJson(Map<String, dynamic> j) {
    try {
      List<KCard> cards(Object? o) => [
        for (final e in (o as List))
          KCard(PlayingCard(Suit.values[(e as List)[0] as int], e[1] as int), up: e[2] == 1),
      ];
      List<List<KCard>> cols(Object? o) => [for (final c in (o as List)) cards(c)];
      Map<Suit, int> found(Object? o) {
        final l = (o as List).cast<int>();
        if (l.length != Suit.values.length) throw const FormatException('Ablage');
        return {for (var i = 0; i < l.length; i++) Suit.values[i]: l[i]};
      }

      final g = Klondike._blank((j['d'] as int) == 3 ? 3 : 1);
      final t = cols(j['t']);
      if (t.length != 7) return null;
      for (var i = 0; i < 7; i++) {
        g.tableau[i].addAll(t[i]);
      }
      g.foundation
        ..clear()
        ..addAll(found(j['f']));
      g.stock.addAll(cards(j['s']));
      g.waste.addAll(cards(j['w']));
      g.moves = j['m'] as int;
      g._idle = (j['i'] as int?) ?? 0;
      for (final u in (j['u'] as List? ?? const [])) {
        final m = u as Map;
        final ut = cols(m['t']);
        if (ut.length != 7) continue;
        g._undo.add(_Snap(ut, found(m['f']), cards(m['s']), cards(m['w']), m['m'] as int));
      }
      // Gesamtprobe: jede der 52 Karten genau einmal.
      final all = <PlayingCard>{
        for (final c in g.tableau) ...c.map((k) => k.card),
        ...g.stock.map((k) => k.card),
        ...g.waste.map((k) => k.card),
      };
      var onFound = 0;
      for (final n in g.foundation.values) {
        if (n < 0 || n > 13) return null;
        onFound += n;
      }
      final inPlay = g.tableau.fold<int>(0, (a, c) => a + c.length) + g.stock.length + g.waste.length;
      if (all.length != inPlay || inPlay + onFound != 52) return null;
      return g;
    } on Object {
      return null;
    }
  }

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
    _idle = 0;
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
    _idle++;
    return true;
  }

  /// Karten, die ab [from] bewegt würden (null = dort liegt nichts Greifbares).
  List<KCard>? cardsAt(KPos from) {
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

  /// Ist der Zug erlaubt? Ändert nichts.
  bool canMove(KPos from, KPos to) => _check(from, to) != null;

  List<KCard>? _check(KPos from, KPos to) {
    final cards = cardsAt(from);
    if (cards == null || cards.isEmpty) return null;
    switch (to) {
      case KFoundation(:final suit):
        if (cards.length != 1 || cards.first.card.suit != suit || !fitsFoundation(cards.first.card)) return null;
        if (from is KFoundation) return null;
        return cards;
      case KTableau(:final col):
        if (from is KTableau && from.col == col) return null;
        final top = tableau[col].isEmpty ? null : tableau[col].last.card;
        return fitsTableau(cards.first.card, top) ? cards : null;
      case KWaste():
        return null;
    }
  }

  /// Versucht den Zug; gibt zurück, ob er gültig war.
  bool move(KPos from, KPos to) {
    final cards = _check(from, to);
    if (cards == null) return false;
    _save();
    switch (to) {
      case KFoundation(:final suit):
        _remove(from, 1);
        foundation[suit] = foundation[suit]! + 1;
      case KTableau(:final col):
        final moved = [for (final k in cards) KCard(k.card, up: true)];
        _remove(from, cards.length);
        tableau[col].addAll(moved);
      case KWaste():
        break;
    }
    moves++;
    _idle = 0;
    return true;
  }

  /// Ein sinnvoller nächster Zug als Hilfe, oder null, wenn nichts mehr geht.
  /// Reihenfolge: in die Ablage, Karte aufdecken oder Spalte leeren, vom Ablagestapel, Stapel ziehen.
  KHint? hint() {
    // 1. Ablage
    for (var c = 0; c < 7; c++) {
      if (tableau[c].isNotEmpty && tableau[c].last.up && canMove(KTableau(c), KFoundation(tableau[c].last.card.suit))) {
        return KHint(KTableau(c), KFoundation(tableau[c].last.card.suit));
      }
    }
    if (waste.isNotEmpty && canMove(const KWaste(), KFoundation(waste.last.card.suit))) {
      return KHint(const KWaste(), KFoundation(waste.last.card.suit));
    }
    // 2. Zug, der eine verdeckte Karte freilegt oder (ohne verdeckte) eine Spalte leert
    for (var c = 0; c < 7; c++) {
      final pile = tableau[c];
      final first = pile.indexWhere((k) => k.up);
      if (first < 0) continue;
      if (first == 0 && pile.first.card.rank == 13) continue; // König ganz unten: bleibt
      for (var t = 0; t < 7; t++) {
        if (first == 0 && tableau[t].isEmpty) continue; // leere Spalte gegen leere tauschen bringt nichts
        if (canMove(KTableau(c, first), KTableau(t))) return KHint(KTableau(c, first), KTableau(t));
      }
    }
    // 3. Vom Ablagestapel
    if (waste.isNotEmpty) {
      for (var t = 0; t < 7; t++) {
        if (canMove(const KWaste(), KTableau(t))) return KHint(const KWaste(), KTableau(t));
      }
    }
    // 4. Stapel, aber höchstens einmal rundherum ohne echten Zug
    final total = stock.length + waste.length;
    if (total > 0 && _idle <= (total / drawCount).ceil()) return const KHint.draw();
    return null;
  }

  /// Sendet die oberste Karte, wenn möglich, in die Ablage; liefert den Zug oder null.
  bool autoToFoundation(KPos from) {
    final cards = cardsAt(from);
    if (cards == null || cards.length != 1) return false;
    if (from is KTableau && from.index >= 0 && from.index != tableau[from.col].length - 1) return false;
    return move(from, KFoundation(cards.first.card.suit));
  }
}
