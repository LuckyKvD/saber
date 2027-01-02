import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:saber/data/games/offiziersskat.dart';
import 'package:saber/data/games/skat.dart';

void main() {
  test('Geben: 32 verschiedene Karten, je acht Stapel', () {
    final g = Offiziersskat.deal(Random(1));
    final all = [...g.cardsOf(0), ...g.cardsOf(1)];
    expect(all.toSet().length, 32);
    expect(g.stacks[0].length, 8);
    expect(g.legal(0), isEmpty, reason: 'erst ansagen');
  });

  test('Ganze Spiele in allen Stufen: 16 Stiche, 120 Augen, Stand übersteht Speichern', () {
    for (var seed = 0; seed < 12; seed++) {
      final rnd = Random(seed);
      var g = Offiziersskat.deal(rnd, forehand: seed % 2);
      g.announce(OffAi.announce(g));
      while (!g.over) {
        if (g.trickFull) {
          g.collect();
        } else {
          final c = OffAi.choose(g, 1 + seed % 3, rnd);
          expect(g.legal(g.turn), contains(c));
          expect(g.play(c), isTrue);
        }
        g = Offiziersskat.fromJson(g.toJson())!;
      }
      expect(g.augen[0] + g.augen[1], 120);
      expect(g.value, g.kind!.base * g.multiplier);
      expect(g.score, g.won ? g.value : -2 * g.value);
    }
  });

  test('Nur offene Karten und Bedienpflicht', () {
    final g = Offiziersskat.deal(Random(3))..announce(SkatKind.grand);
    final lead = g.legal(0).first;
    g.play(lead);
    final follow = Skat.legal(g.open(1), g.trick, SkatKind.grand);
    expect(g.legal(1), follow);
    expect(g.legal(0), isEmpty);
  });
}
