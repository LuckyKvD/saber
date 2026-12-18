import 'dart:math';

import 'package:saber/data/games/cards.dart';
import 'package:saber/data/games/skat.dart';

/// Computerspieler für Skat. Einfache Faustregeln, keine Suche: beim Reizen zählt die Hand,
/// beim Spielen die Kartenregeln (Trumpf ziehen, schmieren, stechen).
/// Wie viel der Computer rechnet: Probespiele pro Entscheidung beim Kartenspielen ([play]) und beim Reizen ([bid]).
/// 0 = nur Faustregeln (schnell, für Tests).
class SkatAiConfig {
  const SkatAiConfig({this.play = 0, this.bid = 0});

  final int play;
  final int bid;

  static const fast = SkatAiConfig();
  static const strong = SkatAiConfig(play: 24, bid: 14);
}

class SkatAi {
  SkatAi._();

  static final _bidCache = <String, int>{};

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
  static void bidStep(SkatGame g, List<PlayingCard> hand, {int? maxBidValue}) {
    final mb = maxBidValue ?? maxBid(hand);
    if (g.forced) {
      if (mb >= 18) {
        g.forcedPlay();
      } else {
        g.forcedPass();
      }
      return;
    }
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
    if (g.ramsch) return _ramschCard(g, p, legal);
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

  // ---------------------------------------------------------------- Ramsch

  static PlayingCard _ramschCard(SkatGame g, int p, List<PlayingCard> legal) {
    final k = g.kind!;
    int r(PlayingCard c) => _rank(c, k);
    if (g.trick.isEmpty) {
      final l = List.of(legal)
        ..sort((a, b) {
          final c = Skat.augen(a).compareTo(Skat.augen(b));
          return c != 0 ? c : r(a).compareTo(r(b));
        });
      final nt = l.where((c) => !Skat.isTrump(c, k)).toList();
      return nt.isNotEmpty ? nt.first : l.first;
    }
    final wi = Skat.trickWinner(g.trick, k);
    final winCard = g.trick[wi];
    final under = legal.where((c) => Skat.group(c, k) == Skat.group(winCard, k) && !_beats(c, winCard, k)).toList()..sort((a, b) => r(b).compareTo(r(a)));
    if (under.isNotEmpty) return under.first;
    final follows = legal.any((c) => Skat.group(c, k) == Skat.group(g.trick.first, k));
    if (follows) {
      final l = List.of(legal)..sort((a, b) => r(a).compareTo(r(b)));
      return l.first;
    }
    final nt = legal.where((c) => !Skat.isTrump(c, k)).toList();
    final pool = nt.isNotEmpty ? nt : legal;
    final l = List.of(pool)
      ..sort((a, b) {
        final c = Skat.augen(b).compareTo(Skat.augen(a));
        return c != 0 ? c : r(b).compareTo(r(a));
      });
    return l.first;
  }

  // ---------------------------------------------------------------- Rechnen (Probespiele)

  static void _rollout(SkatGame w) {
    var guard = 0;
    while (!w.over && guard++ < 40) {
      final q = w.current;
      w.play(q, chooseCard(w, q));
    }
  }

  static double _utility(SkatGame w, int p) {
    if (w.ramsch) return w.ramschScores[p].toDouble();
    final r = w.result;
    if (r == null) return 0;
    if (p == w.declarer) return r.declarerScore.toDouble();
    return -0.5 * r.declarerScore + r.opponentScore;
  }

  /// Verteilt die für [p] unbekannten Karten zufällig auf die Mitspieler (Fehlfarben werden beachtet).
  static SkatGame _sampleWorld(SkatGame g, int p, Random rnd) {
    final w = g.copy();
    final k = g.kind ?? SkatKind.grand;
    final known = <PlayingCard>{...g.hands[p], ...g.played};
    if (p == g.declarer) known.addAll(g.discarded);
    if (g.ouvert && g.declarer >= 0) known.addAll(g.hands[g.declarer]);
    final unknown = [
      for (var q = 0; q < 3; q++)
        if (q != p && !(g.ouvert && q == g.declarer)) q,
    ];
    final pool = [
      for (final c in Skat.deck)
        if (!known.contains(c)) c,
    ];
    final sizes = {for (final q in unknown) q: g.hands[q].length};
    final need = sizes.values.fold<int>(0, (a, b) => a + b);
    if (pool.length < need) return w;
    for (var attempt = 0; attempt < 30; attempt++) {
      final shuffled = List.of(pool)..shuffle(rnd);
      final enforce = attempt < 25;
      final rest = List.of(shuffled);
      final out = <int, List<PlayingCard>>{};
      var ok = true;
      for (final q in unknown) {
        final got = <PlayingCard>[];
        for (final c in List.of(rest)) {
          if (got.length == sizes[q]) break;
          if (!enforce || !g.voids.contains(q * 10 + Skat.group(c, k))) {
            got.add(c);
            rest.remove(c);
          }
        }
        if (got.length < sizes[q]!) {
          ok = false;
          break;
        }
        out[q] = got;
      }
      if (!ok && attempt < 29) continue;
      if (!ok) return w;
      for (final q in unknown) {
        w.hands[q] = out[q]!;
      }
      if (rest.length >= 2) {
        if (g.tookSkat && p != g.declarer) {
          w.discarded = rest.take(2).toList();
        } else if (!g.tookSkat) {
          w.skat = rest.take(2).toList();
        }
      }
      return w;
    }
    return w;
  }

  /// Erwartete Punkte für jede erlaubte Karte von [p] (aus Sicht von [p]), per Probespielen.
  static Map<PlayingCard, double> evaluate(SkatGame g, int p, Random rnd, {int samples = 24}) {
    final legal = g.legalCards(p);
    final sums = {for (final c in legal) c: 0.0};
    if (legal.length == 1) return sums;
    final n = max(1, samples);
    for (var i = 0; i < n; i++) {
      final world = _sampleWorld(g, p, rnd);
      for (final c in legal) {
        final w = world.copy();
        if (!w.play(p, c)) continue;
        _rollout(w);
        sums[c] = sums[c]! + _utility(w, p);
      }
    }
    return {for (final e in sums.entries) e.key: e.value / n};
  }

  /// Karte wählen: bei [cfg] mit Rechnen per Probespielen, sonst nach Faustregeln.
  static PlayingCard chooseCardAt(SkatGame g, int p, {SkatAiConfig cfg = SkatAiConfig.fast, Random? rnd}) {
    final legal = g.legalCards(p);
    if (legal.length == 1 || cfg.play <= 0) return chooseCard(g, p);
    final ev = evaluate(g, p, rnd ?? Random(), samples: cfg.play);
    PlayingCard? best;
    var bestV = -1e18;
    final heur = chooseCard(g, p);
    for (final e in ev.entries) {
      // Bei Gleichstand gewinnt die Faustregel-Karte.
      if (e.value > bestV + 1e-9 || (e.value > bestV - 1e-9 && e.key == heur)) {
        bestV = e.value;
        best = e.key;
      }
    }
    return best ?? heur;
  }

  // ---------------------------------------------------------------- Ouvert, Kontra, Re

  /// Spielt mehrere Verteilungen mit offenen Karten durch: Ouvert nur, wenn es in jeder Probe klappt
  /// (Farbe und Grand: alle zehn Stiche, Null: kein Stich).
  static bool _sureOuvert(SkatGame g, SkatKind k, SkatAiConfig cfg, Random rnd) {
    final seat = g.declarer;
    final n = max(12, cfg.bid * 2);
    for (var i = 0; i < n; i++) {
      final w = _sampleWorld(g, seat, rnd);
      if (!w.announce(k, ouvert: true)) return false;
      if (w.kontraOpen) w.closeKontra();
      _rollout(w);
      if (!w.over) return false;
      final t = w.tricksWon[seat];
      if (k == SkatKind.nullGame ? t != 0 : t != 10) return false;
    }
    return true;
  }

  /// Ob der Computer als Alleinspieler offen spielt. Nur mit erdrückender Hand und nur, wenn die Rechnung
  /// in jeder Probe aufgeht; ohne Rechnen ([SkatAiConfig.fast]) nie.
  static bool wantsOuvert(SkatGame g, SkatKind k, {SkatAiConfig cfg = SkatAiConfig.fast, Random? rnd}) {
    if (cfg.bid <= 0 || g.declarer < 0 || g.phase != SkatPhase.announce) return false;
    if (!g.canAnnounce(k, ouvert: true)) return false;
    final hand = g.hands[g.declarer];
    if (k == SkatKind.nullGame) {
      // Nur lauter niedrige Karten (Sieben bis Zehn).
      if (hand.any((c) => c.rank != 7 && c.rank != 8 && c.rank != 9 && c.rank != 10)) return false;
    } else {
      if (!g.hand) return false;
      final sp = Skat.spitzen(g.spitzenCards, k);
      // Grand: alle vier Buben. Farbe: alle vier Buben und der Trumpf-Ass.
      if (sp.count < (k == SkatKind.grand ? 4 : 5)) return false;
    }
    return _sureOuvert(g, k, cfg, rnd ?? Random());
  }

  /// Anteil der Probespiele, die der Alleinspieler gewinnt (aus Sicht von [p]).
  static double _declarerWinRate(SkatGame g, int p, SkatAiConfig cfg, Random rnd) {
    final n = max(8, cfg.play);
    var wins = 0, done = 0;
    for (var i = 0; i < n; i++) {
      final w = _sampleWorld(g, p, rnd);
      if (w.kontraOpen) w.closeKontra();
      _rollout(w);
      final r = w.result;
      if (r == null) continue;
      done++;
      if (r.won) wins++;
    }
    return done == 0 ? 0.5 : wins / done;
  }

  /// Gegenspieler [p] sagt Kontra, wenn der Alleinspieler in den Probespielen fast nie gewinnt.
  static bool wantsKontra(SkatGame g, int p, {SkatAiConfig cfg = SkatAiConfig.fast, Random? rnd}) {
    if (cfg.play <= 0 || g.declarer < 0 || p == g.declarer) return false;
    return _declarerWinRate(g, p, cfg, rnd ?? Random()) <= 0.12;
  }

  /// Der Alleinspieler antwortet mit Re, wenn er in den Probespielen fast immer gewinnt.
  static bool wantsRe(SkatGame g, {SkatAiConfig cfg = SkatAiConfig.fast, Random? rnd}) {
    if (cfg.play <= 0 || g.declarer < 0) return false;
    return _declarerWinRate(g, g.declarer, cfg, rnd ?? Random()) >= 0.92;
  }

  // ---------------------------------------------------------------- Rechnen beim Reizen

  /// Spielt zufällige Verteilungen durch: Gewinnanteil und vorsichtiger Spielwert (30. Perzentil).
  static ({double win, double meanScore, int value}) mcGame({
    required List<PlayingCard> hand,
    required SkatKind kind,
    required bool asHand,
    required int seat,
    required int dealer,
    required int bid,
    required int samples,
    required Random rnd,
    List<PlayingCard>? knownSkat,
  }) {
    var wins = 0;
    var total = 0.0;
    final values = <int>[];
    final pool0 = [
      for (final c in Skat.deck)
        if (!hand.contains(c) && !(knownSkat?.contains(c) ?? false)) c,
    ];
    var n = 0;
    for (var i = 0; i < samples; i++) {
      final pool = List.of(pool0)..shuffle(rnd);
      final o1 = pool.sublist(0, 10);
      final o2 = pool.sublist(10, 20);
      final g = SkatGame.deal(rnd, const ['A', 'B', 'C'], dealer: dealer);
      final others = [for (var q = 0; q < 3; q++) if (q != seat) q];
      g.hands[seat] = List.of(hand);
      g.hands[others[0]] = o1;
      g.hands[others[1]] = o2;
      g.skat = knownSkat != null ? List.of(knownSkat) : pool.sublist(20, 22);
      g.declarer = seat;
      g.bid = bid;
      g.phase = SkatPhase.skatChoice;
      if (asHand) {
        g.playHand();
      } else {
        g.takeSkat();
        if (!g.discard(pickDiscard(g.hands[seat], kind))) continue;
      }
      if (!g.announce(kind)) continue;
      _rollout(g);
      final r = g.result;
      if (r == null) continue;
      n++;
      if (r.won) wins++;
      total += r.declarerScore;
      values.add(r.value);
    }
    if (n == 0) return (win: 0, meanScore: -999, value: 0);
    values.sort();
    return (win: wins / n, meanScore: total / n, value: values[(values.length * 0.3).floor()]);
  }

  static const _suitKinds = [SkatKind.clubs, SkatKind.spades, SkatKind.hearts, SkatKind.diamonds, SkatKind.grand];

  /// Höchster Reizwert, den der Computer mitgeht (0 = passen).
  static int maxBidAt(List<PlayingCard> hand, {required int seat, required int dealer, SkatAiConfig cfg = SkatAiConfig.fast, Random? rnd}) {
    if (cfg.bid <= 0) return maxBid(hand);
    final key = '${(List.of(hand)..sort((a, b) => a.suit.index != b.suit.index ? a.suit.index - b.suit.index : a.rank - b.rank)).join()}|$seat|$dealer|${cfg.bid}';
    final cached = _bidCache[key];
    if (cached != null) return cached;
    final r = rnd ?? Random();
    var best = 0;
    for (final k in _suitKinds) {
      // Aussichtslose Hände nicht durchrechnen.
      if (strength(hand, k) < (k == SkatKind.grand ? _grandThreshold : _suitThreshold) - 5) continue;
      final withSkat = mcGame(hand: hand, kind: k, asHand: false, seat: seat, dealer: dealer, bid: 18, samples: cfg.bid, rnd: r);
      if (withSkat.win >= 0.62) best = max(best, Skat.bidAtMost(withSkat.value));
    }
    if (_nullPlayable(hand)) {
      final nl = mcGame(hand: hand, kind: SkatKind.nullGame, asHand: false, seat: seat, dealer: dealer, bid: 18, samples: cfg.bid, rnd: r);
      if (nl.win >= 0.7) best = max(best, Skat.nullValue);
    }
    final res = best < 18 ? 0 : best;
    if (_bidCache.length > 200) _bidCache.clear();
    _bidCache[key] = res;
    return res;
  }

  /// Entscheidet, ob der Alleinspieler aus der Hand spielt (Skat liegen lässt).
  static bool wantsHand(SkatGame g, {SkatAiConfig cfg = SkatAiConfig.fast, Random? rnd}) {
    if (cfg.bid <= 0) return false;
    final seat = g.declarer;
    final hand = g.hands[seat];
    final r = rnd ?? Random();
    var bestHand = -1e9, bestSkat = -1e9;
    for (final k in _suitKinds) {
      if (strength(hand, k) < (k == SkatKind.grand ? _grandThreshold : _suitThreshold) - 2) continue;
      final h = mcGame(hand: hand, kind: k, asHand: true, seat: seat, dealer: g.dealer, bid: g.bid, samples: cfg.bid, rnd: r);
      final s = mcGame(hand: hand, kind: k, asHand: false, seat: seat, dealer: g.dealer, bid: g.bid, samples: cfg.bid, rnd: r);
      if (h.win >= 0.7 && h.meanScore > bestHand) bestHand = h.meanScore;
      if (s.meanScore > bestSkat) bestSkat = s.meanScore;
    }
    return bestHand > -1e8 && bestHand >= bestSkat;
  }

  /// Spielwahl bei Hand: bestes Spiel nach Rechnen (ohne Skat).
  static SkatKind chooseHandGame(SkatGame g, {SkatAiConfig cfg = SkatAiConfig.fast, Random? rnd}) {
    final seat = g.declarer;
    final hand = g.hands[seat];
    final r = rnd ?? Random();
    SkatKind best = SkatKind.clubs;
    var bestV = -1e9;
    for (final k in _suitKinds) {
      if (cfg.bid <= 0) {
        final v = strength(hand, k);
        if (v > bestV) {
          bestV = v;
          best = k;
        }
        continue;
      }
      final h = mcGame(hand: hand, kind: k, asHand: true, seat: seat, dealer: g.dealer, bid: g.bid, samples: cfg.bid, rnd: r);
      if (h.meanScore > bestV) {
        bestV = h.meanScore;
        best = k;
      }
    }
    return best;
  }

  /// Spielwahl und Drücken nach Aufnehmen des Skats, mit Rechnen.
  static ({SkatKind kind, List<PlayingCard> discard}) chooseGameMc(SkatGame g, {required SkatAiConfig cfg, Random? rnd}) {
    final twelve = g.hands[g.declarer];
    if (cfg.bid <= 0) return chooseGame(twelve, g.bid);
    final seat = g.declarer;
    final r = rnd ?? Random();
    final hand10 = [
      for (final c in twelve)
        if (!g.skat.contains(c)) c,
    ];
    SkatKind? best;
    var bestV = -1e9;
    for (final k in _suitKinds) {
      final disc = pickDiscard(twelve, k);
      final rest = [for (final c in twelve) if (!disc.contains(c)) c];
      if (strength(rest, k) < (k == SkatKind.grand ? _grandThreshold : _suitThreshold) - 6) continue;
      // Eigene zehn Karten nach dem Drücken, Gedrücktes ist bekannt (liegt aus der Welt).
      final res = mcGame(hand: hand10, kind: k, asHand: false, seat: seat, dealer: g.dealer, bid: g.bid, samples: cfg.bid, rnd: r, knownSkat: g.skat);
      if (res.meanScore > bestV) {
        bestV = res.meanScore;
        best = k;
      }
    }
    if (Skat.nullValue >= g.bid && _nullPlayable([for (final c in twelve) c])) {
      final res = mcGame(hand: hand10, kind: SkatKind.nullGame, asHand: false, seat: seat, dealer: g.dealer, bid: g.bid, samples: cfg.bid, rnd: r, knownSkat: g.skat);
      if (res.meanScore > bestV) {
        bestV = res.meanScore;
        best = SkatKind.nullGame;
      }
    }
    if (best == null) return chooseGame(twelve, g.bid);
    return (kind: best, discard: pickDiscard(twelve, best));
  }
}
