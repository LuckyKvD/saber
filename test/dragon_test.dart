import 'dart:math' as math;
import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:saber/components/dragon/dragon_brain.dart';

void main() {
  test('Drache: kommt, schaut, speit Feuer und geht; nach kurzer Pause kommt er von der Gegenseite', () {
    final b = DragonBrain(random: math.Random(7), firstWait: 1)
      ..area = const Size(400, 800)
      ..unit = 14;
    final seen = <DragonPhase>{};
    var appearances = 0;
    var wasVisible = false;
    double? lastExitSide;
    var maxAway = 0.0, away = 0.0;
    var oppositeOk = 0;
    for (var t = 0.0; t < 900; t += 1 / 15) {
      b.step(1 / 15);
      seen.add(b.phase);
      if (b.visible && !wasVisible) {
        appearances++;
        if (lastExitSide != null) {
          // Gegenseite: ging er rechts raus, steht er jetzt links (und schaut nach rechts)
          if ((lastExitSide > 0 && b.pos.dx < 0 && b.facing > 0) || (lastExitSide < 0 && b.pos.dx > 400 && b.facing < 0)) oppositeOk++;
        }
        maxAway = math.max(maxAway, away);
        away = 0;
      }
      if (!b.visible) away += 1 / 15;
      if (wasVisible && !b.visible) lastExitSide = b.target.dx > 200 ? 1 : -1;
      wasVisible = b.visible;
      if (b.visible && b.phase != DragonPhase.walkIn && b.phase != DragonPhase.leave) {
        expect(b.pos.dx, inInclusiveRange(0, 400), reason: 'Phase ${b.phase}');
        expect(b.pos.dy, inInclusiveRange(0, 800));
      }
    }
    expect(appearances, greaterThanOrEqualTo(10));
    expect(oppositeOk, greaterThanOrEqualTo(appearances - 2));
    expect(maxAway, lessThan(4), reason: 'nur kurz aus dem Bild');
    expect(seen, containsAll([DragonPhase.away, DragonPhase.walkIn, DragonPhase.look, DragonPhase.leave, DragonPhase.fire, DragonPhase.sit]));
  });

  test('Drache: Bildnummern liegen immer im Bogen (0 bis 5)', () {
    final b = DragonBrain(random: math.Random(3), firstWait: 0.1)..area = const Size(400, 800);
    for (var i = 0; i < 6000; i++) {
      b.step(1 / 15);
      final f = b.frame;
      expect(f.frame, inInclusiveRange(0, 5));
    }
  });

  test('Drache: Feuerbilder laufen von 0 bis 5 durch', () {
    final b = DragonBrain(random: math.Random(5), firstWait: 0.1)..area = const Size(400, 800);
    final fireFrames = <int>{};
    for (var i = 0; i < 20000; i++) {
      b.step(1 / 15);
      if (b.phase == DragonPhase.fire) fireFrames.add(b.frame.frame);
    }
    expect(fireFrames, {0, 1, 2, 3, 4, 5});
  });
}
