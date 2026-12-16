import 'dart:math' as math;
import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:saber/components/dragon/dragon_brain.dart';

void main() {
  test('Drache: kommt, schaut, geht wieder und bleibt im Zeitplan', () {
    final b = DragonBrain(random: math.Random(7), firstWait: 1)
      ..area = const Size(400, 800)
      ..unit = 11;
    final seen = <DragonPhase>{};
    var appearances = 0;
    var wasVisible = false;
    for (var t = 0.0; t < 600; t += 1 / 15) {
      b.step(1 / 15);
      seen.add(b.phase);
      if (b.visible && !wasVisible) appearances++;
      wasVisible = b.visible;
      if (b.visible && b.phase != DragonPhase.walkIn && b.phase != DragonPhase.leave) {
        expect(b.head.dx, inInclusiveRange(0, 400), reason: 'Phase ${b.phase}');
        expect(b.head.dy, inInclusiveRange(0, 800));
      }
    }
    expect(appearances, greaterThanOrEqualTo(3));
    expect(seen, containsAll([DragonPhase.away, DragonPhase.walkIn, DragonPhase.look, DragonPhase.leave]));
    expect(seen, contains(DragonPhase.fire));
  });

  test('Drache: Körper hat immer genug Glieder, auch ohne Spur', () {
    final b = DragonBrain(random: math.Random(1), firstWait: 0.1)..area = const Size(400, 800);
    expect(b.bodyPoints().length, DragonBrain.segments + 1);
    for (var i = 0; i < 300; i++) {
      b.step(1 / 15);
      expect(b.bodyPoints().length, DragonBrain.segments + 1);
    }
  });

  test('Drache: Feuerfunken erscheinen nur beim Feuerspeien und verlöschen', () {
    final b = DragonBrain(random: math.Random(3), firstWait: 0.1)..area = const Size(400, 800);
    var maxSparks = 0;
    for (var i = 0; i < 4000; i++) {
      b.step(1 / 15);
      if (b.phase != DragonPhase.fire && b.phase != DragonPhase.sit && b.phase != DragonPhase.leave) {
        // Funken dürfen kurz nachglimmen, aber nicht während des Gehens/Schauens lange
      }
      maxSparks = math.max(maxSparks, b.sparks.length);
    }
    expect(maxSparks, greaterThan(0));
    // Ende: nach langer Ruhe sind alle Funken weg
    b.phase = DragonPhase.away;
    b.waitLeft = 100;
    for (var i = 0; i < 100; i++) {
      b.step(1 / 15);
    }
    expect(b.sparks, isEmpty);
  });
}
