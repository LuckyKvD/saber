import 'dart:math';

import 'package:saber/data/games/cards.dart';
import 'package:saber/data/games/skat.dart';

/// Ein Stapel in der Auslage: unten verdeckt, darauf offen.
class OffStack {
  OffStack(this.down, this.up);
  PlayingCard? down, up;
}

/// Offiziersskat zu zweit: 32 Karten, jeder hat acht Stapel mit je einer verdeckten und einer
/// offenen Karte. Vorhand sieht zuerst nur vier offene Karten, sagt Trumpf an und spielt aus.
/// Gewertet wird wie beim Skat (Grundwert mal Spitzen, Schneider, Schwarz; verloren zählt doppelt).
class Offiziersskat {
  Offiziersskat._(this.stacks, this.forehand) : turn = forehand;

  factory Offiziersskat.deal(Random rnd, {int forehand = 0}) {
    final deck = PlayingCard.shuffled(Skat.deck, rnd);
    var i = 0;
    return Offiziersskat._([
      for (var p = 0; p < 2; p++) [for (var s = 0; s < 8; s++) OffStack(deck[i++], deck[i++])],
    ], forehand);
  }

  /// So viele Stapel sieht man vor der Ansage.
  static const announceStacks = 4;

  final List<List<OffStack>> stacks;

  /// Sagt an und spielt den ersten Stich aus.
  final int forehand;
  int turn;
  SkatKind? kind;

  /// Laufender Stich; die erste Karte hat [leader] gespielt.
  final List<PlayingCard> trick = [];
  int leader = 0;
  final augen = [0, 0];
  final tricks = [0, 0];
  var spitzen = 0;
  var withTop = true;

  bool get announcing => kind == null;
  bool get trickFull => trick.length == 2;
  bool get over => tricks[0] + tricks[1] == 16;

  static const kinds = [SkatKind.clubs, SkatKind.spades, SkatKind.hearts, SkatKind.diamonds, SkatKind.grand];

  List<PlayingCard> cardsOf(int p) => [
    for (final s in stacks[p]) ...[?s.down, ?s.up],
  ];

  List<PlayingCard> open(int p) => [for (final s in stacks[p]) ?s.up];

  void announce(SkatKind k) {
    if (!announcing || !kinds.contains(k)) return;
    kind = k;
    final sp = Skat.spitzen(cardsOf(forehand), k);
    spitzen = sp.count;
    withTop = sp.withTop;
    turn = leader = forehand;
  }

  /// Karten, die [p] jetzt legen darf (Bedienpflicht).
  List<PlayingCard> legal(int p) {
    final k = kind;
    if (k == null || over || trickFull || p != turn) return const [];
    return Skat.legal(open(p), trick, k);
  }

  bool play(PlayingCard c) {
    if (!legal(turn).contains(c)) return false;
    final s = stacks[turn].firstWhere((s) => s.up == c);
    s.up = null;
    if (trick.isEmpty) leader = turn;
    trick.add(c);
    turn = 1 - turn;
    return true;
  }

  /// Wer den vollen Stich bekommt.
  int get trickWinner => Skat.trickWinner(trick, kind!) == 0 ? leader : 1 - leader;

  /// Vollen Stich einsammeln und freigewordene verdeckte Karten aufdecken.
  void collect() {
    if (!trickFull) return;
    final w = trickWinner;
    augen[w] += Skat.augen(trick[0]) + Skat.augen(trick[1]);
    tricks[w]++;
    trick.clear();
    turn = leader = w;
    for (final side in stacks) {
      for (final s in side) {
        if (s.up == null && s.down != null) {
          s.up = s.down;
          s.down = null;
        }
      }
    }
  }

  // ---------------------------------------------------------------- Wertung

  bool get won => augen[forehand] >= 61;
  int get winner => won ? forehand : 1 - forehand;
  bool get schneider => won ? augen[1 - forehand] <= 30 : augen[forehand] <= 30;
  bool get schwarz => tricks[won ? 1 - forehand : forehand] == 0;
  int get multiplier => spitzen + 1 + (schneider ? 1 : 0) + (schwarz ? 1 : 0);
  int get value => (kind?.base ?? 0) * multiplier;

  /// Punkte für den Ansager: gewonnen einfach, verloren doppelt abgezogen.
  int get score => won ? value : -2 * value;

  String get resultText {
    final extra = [if (schwarz) 'Schwarz' else if (schneider) 'Schneider'].join();
    return '${kind!.label}, ${withTop ? 'mit' : 'ohne'} $spitzen${extra.isEmpty ? '' : ', $extra'}: Wert $value. ${augen[forehand]} zu ${augen[1 - forehand]} Augen.';
  }

  // ---------------------------------------------------------------- Speichern

  static int _code(PlayingCard c) => c.suit.index * 100 + c.rank;
  static PlayingCard? _card(Object? o) => o is int && o >= 0 && o < 400 ? PlayingCard(Suit.values[o ~/ 100], o % 100) : null;

  Map<String, dynamic> toJson() => {
    's': [
      for (final side in stacks) [for (final s in side) [if (s.down == null) null else _code(s.down!), if (s.up == null) null else _code(s.up!)]],
    ],
    'f': forehand,
    't': turn,
    if (kind != null) 'k': kind!.index,
    'tr': [for (final c in trick) _code(c)],
    'l': leader,
    'a': augen,
    'n': tricks,
    'sp': spitzen,
    'w': withTop,
  };

  static Offiziersskat? fromJson(Object? o) {
    if (o is! Map) return null;
    try {
      final stacks = [
        for (final side in o['s'] as List) [for (final s in side as List) OffStack(_card((s as List)[0]), _card(s[1]))],
      ];
      if (stacks.length != 2 || stacks.any((s) => s.length != 8)) return null;
      final g = Offiziersskat._(stacks, o['f'] as int)
        ..turn = o['t'] as int
        ..leader = o['l'] as int
        ..spitzen = o['sp'] as int
        ..withTop = o['w'] as bool;
      final k = o['k'];
      if (k is int) g.kind = SkatKind.values[k];
      g.trick.addAll([for (final c in o['tr'] as List) _card(c)!]);
      for (var i = 0; i < 2; i++) {
        g.augen[i] = (o['a'] as List)[i] as int;
        g.tricks[i] = (o['n'] as List)[i] as int;
      }
      return g;
    } on Object {
      return null;
    }
  }

  Offiziersskat copy() => fromJson(toJson())!;
}

/// Computergegner. Er kennt nur, was offen liegt; verdeckte Karten werden nie angeschaut.
abstract class OffAi {
  /// Trumpfwahl nach den vier sichtbaren Karten.
  static SkatKind announce(Offiziersskat g) {
    final seen = [for (final s in g.stacks[g.forehand].take(Offiziersskat.announceStacks)) ?s.up];
    final jacks = seen.where(Skat.isJack).length;
    if (jacks >= 2 && seen.where((c) => c.rank == 1).isNotEmpty) return SkatKind.grand;
    int score(Suit s) {
      var v = 0;
      for (final c in seen) {
        if (!Skat.isJack(c) && c.suit == s) v += 10 + Skat.augen(c);
      }
      return v;
    }

    var best = Suit.clubs;
    for (final s in Suit.values) {
      if (score(s) > score(best)) best = s;
    }
    return SkatKind.values[best.index];
  }

  static PlayingCard choose(Offiziersskat g, int level, Random rnd) {
    final legal = g.legal(g.turn);
    if (legal.length == 1) return legal.single;
    if (level <= 1) return rnd.nextDouble() < 0.5 ? legal[rnd.nextInt(legal.length)] : greedy(g);
    if (level == 2) return greedy(g);
    return _search(g, legal, rnd);
  }

  /// Faustregel allein nach den offenen Karten.
  static PlayingCard greedy(Offiziersskat g) {
    final k = g.kind!;
    final me = g.turn;
    final legal = g.legal(me);
    // Kleiner ist billiger: wenig Augen, dann niedriger Rang, Trümpfe zuletzt.
    int cost(PlayingCard c) => Skat.augen(c) * 20 + (Skat.isTrump(c, k) ? 200 : 0) + Skat.power(c, k);
    PlayingCard cheapest(List<PlayingCard> l) => l.reduce((a, b) => cost(b) < cost(a) ? b : a);
    if (g.trick.isNotEmpty) {
      final lead = g.trick.first;
      final winners = [for (final c in legal) if (Skat.trickWinner([lead, c], k) == 1) c];
      if (winners.isEmpty) return cheapest(legal);
      // Augenreiche Farbkarten gleich mitnehmen, sonst so billig wie möglich stechen.
      final plain = [for (final c in winners) if (!Skat.isTrump(c, k)) c];
      if (plain.isNotEmpty) return plain.reduce((a, b) => Skat.augen(b) > Skat.augen(a) ? b : a);
      if (Skat.augen(lead) >= 3) return cheapest(winners);
      final cheap = cheapest(legal);
      return Skat.trickWinner([lead, cheap], k) == 1 || Skat.augen(cheap) == 0 ? cheap : cheapest(winners);
    }
    final other = g.open(1 - me);
    double worth(PlayingCard c) {
      final answers = Skat.legal(other, [c], k);
      if (answers.isEmpty) return Skat.augen(c).toDouble();
      final beats = [for (final a in answers) if (Skat.trickWinner([c, a], k) == 1) a];
      if (beats.isNotEmpty) return -(Skat.augen(c) + beats.map(Skat.augen).reduce(max)) - cost(c) / 10000;
      return Skat.augen(c) + answers.map(Skat.augen).reduce(min) - cost(c) / 1000;
    }

    return legal.reduce((a, b) => worth(b) > worth(a) ? b : a);
  }

  /// Verdeckte Karten mehrfach zufällig verteilen, je Zug zu Ende spielen, Schnitt nehmen.
  static PlayingCard _search(Offiziersskat g, List<PlayingCard> legal, Random rnd, {int worlds = 40}) {
    final me = g.turn;
    final hidden = [
      for (final side in g.stacks)
        for (final s in side) ?s.down,
    ];
    final sum = List<double>.filled(legal.length, 0);
    for (var w = 0; w < worlds; w++) {
      hidden.shuffle(rnd);
      final world = g.copy();
      var i = 0;
      for (final side in world.stacks) {
        for (final s in side) {
          if (s.down != null) s.down = hidden[i++];
        }
      }
      for (var m = 0; m < legal.length; m++) {
        final t = world.copy()..play(legal[m]);
        while (!t.over) {
          if (t.trickFull) {
            t.collect();
          } else {
            t.play(greedy(t));
          }
        }
        sum[m] += t.augen[me] + (t.winner == me ? 60 : 0);
      }
    }
    var best = 0;
    for (var m = 1; m < legal.length; m++) {
      if (sum[m] > sum[best]) best = m;
    }
    return legal[best];
  }
}
