import 'package:saber/data/games/cards.dart';
import 'package:saber/data/games/skat.dart';

/// Computerspieler für Skat. Einfache Faustregeln, keine Suche: beim Reizen zählt die Hand,
/// beim Spielen die Kartenregeln (Trumpf ziehen, schmieren, stechen).
class SkatAi {
  SkatAi._();

  static int _jacks(List<PlayingCard> h) => h.where(Skat.isJack).length;

  /// Stärke der Hand für eine Spielart (höher = besser).
  static double strength(List<PlayingCard> h, SkatKind k) {
    if (k == SkatKind.nullGame) return 0;
    final jacks = _jacks(h);
    final hasClubs = h.contains(const PlayingCard(Suit.clubs, 11));
    final hasSpades = h.contains(const PlayingCard(Suit.spades, 11));
    final hasHearts = h.contains(const PlayingCard(Suit.hearts, 11));
    if (k == SkatKind.grand) {
      final aces = h.where((c) => c.rank == 1).length;
      final tens = h.where((c) => c.rank == 10 && h.contains(PlayingCard(c.suit, 1))).length;
      return jacks * 4.0 + (hasClubs ? 2 : 0) + (hasSpades ? 1 : 0) + aces * 2.5 + tens + h.where((c) => c.rank == 13).length * 0.3;
    }
    final ts = k.trumpSuit!;
    final trumpCards = h.where((c) => !Skat.isJack(c) && c.suit == ts).length;
    final trumps = jacks + trumpCards;
    var offAces = 0, offTens = 0;
    for (final c in h) {
      if (Skat.isJack(c) || c.suit == ts) continue;
      if (c.rank == 1) offAces++;
      if (c.rank == 10 && h.contains(PlayingCard(c.suit, 1))) offTens++;
    }
    final trumpAce = h.contains(PlayingCard(ts, 1)) ? 1 : 0;
    return trumps * 2.0 + (hasClubs ? 2 : 0) + (hasSpades ? 1.5 : 0) + (hasHearts ? 1 : 0) + offAces * 1.5 + offTens + trumpAce;
  }

  static const _suitThreshold = 13.0;
  static const _grandThreshold = 14.0;

  /// Spielwert, den die Hand voraussichtlich mindestens hergibt (nach Spitzen), 0 = kein Spiel.
  static int estimate(List<PlayingCard> h, SkatKind k) {
    if (k == SkatKind.nullGame) return _nullPlayable(h) ? Skat.nullValue : 0;
    final s = strength(h, k);
    if (s < (k == SkatKind.grand ? _grandThreshold : _suitThreshold)) return 0;
    final sp = Skat.spitzen(h, k);
    return k.base * (sp.count + 1);
  }

  static bool _nullPlayable(List<PlayingCard> h) {
    final high = h.where((c) => c.rank == 1 || c.rank == 13 || c.rank == 12 || c.rank == 11).length;
    if (high > 1) return false;
    // Keine Farbe darf nur aus Zehnern und höher bestehen.
    for (final s in Suit.values) {
      final cs = h.where((c) => c.suit == s).toList();
      if (cs.isNotEmpty && cs.every((c) => c.rank != 7 && c.rank != 8 && c.rank != 9)) return false;
    }
    return true;
  }

  /// Höchster Reizwert, den der Computer mit dieser Hand mitgeht (0 = passen).
  static int maxBid(List<PlayingCard> h) {
    var best = 0;
    for (final k in SkatKind.values) {
      final e = estimate(h, k);
      if (e > best) best = e;
    }
    return best < 18 ? 0 : Skat.bidAtMost(best);
  }

  /// Ein Reizschritt für den Computer-Spieler, der gerade an der Reihe ist.
  static void bidStep(SkatGame g, List<PlayingCard> hand) {
    if (g.forced) {
      if (maxBid(hand) >= 18) {
        g.forcedPlay();
      } else {
        g.forcedPass();
      }
      return;
    }
    final mb = maxBid(hand);
    if (g.awaitingHear) {
      if (g.bid <= mb) {
        g.hold();
      } else {
        g.passHear();
      }
      return;
    }
    final next = g.nextCall;
    if (next != null && next <= mb) {
      g.call();
    } else {
      g.passCall();
    }
  }

  /// Wählt Spiel und zu drückende Karten für den Alleinspieler mit zwölf Karten.
  static ({SkatKind kind, List<PlayingCard> discard}) chooseGame(List<PlayingCard> twelve, int bid) {
    SkatKind? best;
    var bestScore = -1e9;
    for (final k in SkatKind.values) {
      if (k == SkatKind.nullGame) continue;
      final disc = pickDiscard(twelve, k);
      final rest = [
        for (final c in twelve)
          if (!disc.contains(c)) c,
      ];
      final sp = Skat.spitzen(twelve, k);
      final value = k.base * (sp.count + 1);
      var score = strength(rest, k);
      if (value >= bid) score += 1000;
      if (strength(rest, k) < (k == SkatKind.grand ? _grandThreshold : _suitThreshold) - 3) score -= 500;
      if (score > bestScore) {
        bestScore = score;
        best = k;
      }
    }
    // Nullspiel nur, wenn es den Reizwert deckt und die Hand danach aussieht.
    final nullDisc = pickDiscard(twelve, SkatKind.nullGame);
    final nullRest = [
      for (final c in twelve)
        if (!nullDisc.contains(c)) c,
    ];
    if (Skat.nullValue >= bid && _nullPlayable(nullRest) && bestScore < 1000 + 8) {
      return (kind: SkatKind.nullGame, discard: nullDisc);
    }
    final k = best ?? SkatKind.clubs;
    return (kind: k, discard: pickDiscard(twelve, k));
  }

  /// Welche zwei Karten gedrückt werden.
  static List<PlayingCard> pickDiscard(List<PlayingCard> twelve, SkatKind k) {
    final cards = List.of(twelve);
    double keep(PlayingCard c) {
      if (k == SkatKind.nullGame) return -Skat.power(c, k).toDouble();
      if (Skat.isTrump(c, k)) return 1000 + Skat.power(c, k).toDouble();
      final sameSuit = cards.where((x) => !Skat.isTrump(x, k) && x.suit == c.suit).toList();
      final hasAce = sameSuit.any((x) => x.rank == 1);
      return switch (c.rank) {
        1 => 100,
        10 => hasAce ? 90 : 20,
        13 => hasAce || sameSuit.any((x) => x.rank == 10) ? 50 : 15,
        12 => 10,
        _ => 5,
      }.toDouble() +
          (sameSuit.length <= 2 ? -3 : 0);
    }

    cards.sort((a, b) {
      final c = keep(a).compareTo(keep(b));
      return c != 0 ? c : Skat.augen(a).compareTo(Skat.augen(b));
    });
    return cards.take(2).toList();
  }

  // ---------------------------------------------------------------- Spielen

  static int _augen(Iterable<PlayingCard> l) => l.fold(0, (a, c) => a + Skat.augen(c));

  /// Ob [c] unter den noch unbekannten Karten die höchste seiner Gruppe ist.
  static bool _isMaster(SkatGame g, PlayingCard c, List<PlayingCard> myHand) {
    final k = g.kind!;
    final grp = Skat.group(c, k);
    for (final x in Skat.deck) {
      if (x == c || g.played.contains(x) || myHand.contains(x) || g.trick.contains(x)) continue;
      if (Skat.group(x, k) == grp && Skat.power(x, k) > Skat.power(c, k)) return false;
    }
    return true;
  }

  static int _trumpsOutside(SkatGame g, List<PlayingCard> myHand) {
    final k = g.kind!;
    var n = 0;
    for (final x in Skat.deck) {
      if (Skat.isTrump(x, k) && !g.played.contains(x) && !myHand.contains(x) && !g.trick.contains(x)) n++;
    }
    return n;
  }

  /// Wählt die Karte für Spieler [p].
  static PlayingCard chooseCard(SkatGame g, int p) {
    final k = g.kind!;
    final hand = g.hands[p];
    final legal = g.legalCards(p);
    if (legal.length == 1) return legal.first;
    if (k == SkatKind.nullGame) return _nullCard(g, p, legal);
    final isDecl = p == g.declarer;
    if (g.trick.isEmpty) {
      return isDecl ? _declLead(g, hand, legal) : _defLead(g, hand, legal);
    }
    // Aktueller Stand des Stichs
    final wi = Skat.trickWinner(g.trick, k);
    final winner = g.trickPlayers[wi];
    final winCard = g.trick[wi];
    final partnerWins = !isDecl && winner != g.declarer;
    final last = g.trick.length == 2;
    final beating = [
      for (final c in legal)
        if (_beats(c, winCard, k)) c,
    ]..sort((a, b) => _rank(a, k).compareTo(_rank(b, k)));
    if (partnerWins) {
      final safe = last || _isMaster(g, winCard, hand);
      if (safe) {
        return _dumpHigh(legal, k);
      }
      return _dumpLow(legal, k);
    }
    if (beating.isNotEmpty) {
      // Mit der niedrigsten stechenden Karte stechen; bei viel Wert im Stich lohnt es sich besonders.
      return beating.first;
    }
    return _dumpLow(legal, k);
  }

  /// Gesamtstärke einer Karte beim Vergleichen (Trumpf über Farbe).
  static int _rank(PlayingCard c, SkatKind k) => (Skat.isTrump(c, k) ? 1000 : 0) + Skat.power(c, k);

  /// Ob [c] die aktuell stechende Karte [cur] überbietet.
  static bool _beats(PlayingCard c, PlayingCard cur, SkatKind k) {
    final gc = Skat.group(c, k), gw = Skat.group(cur, k);
    if (gc == gw) return Skat.power(c, k) > Skat.power(cur, k);
    return gc == 4;
  }

  static PlayingCard _dumpLow(List<PlayingCard> legal, SkatKind k) {
    final l = List.of(legal)
      ..sort((a, b) {
        final c = Skat.augen(a).compareTo(Skat.augen(b));
        if (c != 0) return c;
        return _rank(a, k).compareTo(_rank(b, k));
      });
    // Trumpf nur, wenn nichts anderes bleibt.
    final nonTrump = l.where((c) => !Skat.isTrump(c, k)).toList();
    return nonTrump.isNotEmpty ? nonTrump.first : l.first;
  }

  static PlayingCard _dumpHigh(List<PlayingCard> legal, SkatKind k) {
    final l = List.of(legal)
      ..sort((a, b) {
        final ta = Skat.isTrump(a, k) ? 1 : 0, tb = Skat.isTrump(b, k) ? 1 : 0;
        if (ta != tb) return ta.compareTo(tb);
        return Skat.augen(b).compareTo(Skat.augen(a));
      });
    return l.first;
  }

  static PlayingCard _declLead(SkatGame g, List<PlayingCard> hand, List<PlayingCard> legal) {
    final k = g.kind!;
    final trumps = legal.where((c) => Skat.isTrump(c, k)).toList()..sort((a, b) => _rank(b, k).compareTo(_rank(a, k)));
    if (trumps.isNotEmpty && _trumpsOutside(g, hand) > 0) return trumps.first;
    final side = legal.where((c) => !Skat.isTrump(c, k)).toList();
    final masters = side.where((c) => _isMaster(g, c, hand)).toList()..sort((a, b) => Skat.augen(b).compareTo(Skat.augen(a)));
    if (masters.isNotEmpty) return masters.first;
    if (trumps.isNotEmpty) return trumps.first;
    return _dumpLow(side, k);
  }

  static PlayingCard _defLead(SkatGame g, List<PlayingCard> hand, List<PlayingCard> legal) {
    final k = g.kind!;
    final side = legal.where((c) => !Skat.isTrump(c, k)).toList();
    if (side.isEmpty) {
      final t = List.of(legal)..sort((a, b) => _rank(a, k).compareTo(_rank(b, k)));
      return t.first;
    }
    final masters = side.where((c) => _isMaster(g, c, hand)).toList()..sort((a, b) => Skat.augen(b).compareTo(Skat.augen(a)));
    if (masters.isNotEmpty) return masters.first;
    // Niedrige Karte aus der längsten Farbe.
    final counts = <int, int>{for (final c in side) c.suit.index: 0};
    for (final c in side) {
      counts[c.suit.index] = counts[c.suit.index]! + 1;
    }
    side.sort((a, b) {
      final c = counts[b.suit.index]!.compareTo(counts[a.suit.index]!);
      if (c != 0) return c;
      return Skat.power(a, k).compareTo(Skat.power(b, k));
    });
    return side.first;
  }

  static PlayingCard _nullCard(SkatGame g, int p, List<PlayingCard> legal) {
    final k = g.kind!;
    final sorted = List.of(legal)..sort((a, b) => Skat.power(a, k).compareTo(Skat.power(b, k)));
    if (g.trick.isEmpty) return sorted.first;
    final wi = Skat.trickWinner(g.trick, k);
    final winCard = g.trick[wi];
    final led = Skat.group(g.trick.first, k);
    // Unter die aktuell höchste Karte der angespielten Farbe, möglichst hoch (Ducken)
    final under = sorted.where((c) => Skat.group(c, k) == led && Skat.power(c, k) < Skat.power(winCard, k)).toList();
    if (under.isNotEmpty) return under.last;
    // Wer nicht bedienen kann, wirft die gefährlichste (höchste) Karte ab.
    final follows = sorted.any((c) => Skat.group(c, k) == led);
    if (!follows) return sorted.last;
    return sorted.first;
  }
}
