import 'dart:math' as math;
import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:saber/components/dragon/dragon_brain.dart';

DragonBrain _brain(int seed, {DateTime Function()? now, bool signs = false, double firstWait = 1}) =>
    DragonBrain(random: math.Random(seed), firstWait: firstWait, now: now ?? () => DateTime(2026, 12, 16, 10), signsEnabled: signs)
      ..area = const Size(400, 800)
      ..unit = 14;

void main() {
  test('Drache: kommt, schaut, speit Feuer und geht; nach kurzer Pause kommt er von der Gegenseite', () {
    final b = _brain(7);
    final seen = <DragonPhase>{};
    var appearances = 0;
    var wasVisible = false;
    double? lastExitSide;
    var maxAway = 0.0, away = 0.0;
    var oppositeOk = 0;
    for (var t = 0.0; t < 1800; t += 1 / 15) {
      b.step(1 / 15);
      seen.add(b.phase);
      if (b.visible && !wasVisible) {
        appearances++;
        if (lastExitSide != null) {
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
    expect(appearances, greaterThanOrEqualTo(5));
    expect(oppositeOk, greaterThanOrEqualTo(appearances - 2));
    expect(maxAway, lessThan(4), reason: 'nur kurz aus dem Bild');
    expect(seen, containsAll([DragonPhase.away, DragonPhase.walkIn, DragonPhase.look, DragonPhase.leave, DragonPhase.fire, DragonPhase.sit]));
  });

  test('Drache: Bildnummern liegen immer im Bogen (0 bis 5)', () {
    final b = _brain(3, signs: true, firstWait: 0.1);
    for (var i = 0; i < 20000; i++) {
      b.step(1 / 15);
      expect(b.frame.frame, inInclusiveRange(0, 5));
    }
  });

  test('Drache: Feuerbilder laufen von 0 bis 5 durch', () {
    final b = _brain(5, firstWait: 0.1);
    final fireFrames = <int>{};
    for (var i = 0; i < 20000; i++) {
      b.step(1 / 15);
      if (b.phase == DragonPhase.fire) fireFrames.add(b.frame.frame);
    }
    expect(fireFrames, {0, 1, 2, 3, 4, 5});
  });

  test('Drache: schläft ab und zu, Antippen weckt ihn auf', () {
    final b = _brain(11, firstWait: 0.1);
    var steps = 0;
    while (b.phase != DragonPhase.sleep && steps++ < 200000) {
      b.step(1 / 15);
    }
    expect(b.phase, DragonPhase.sleep);
    expect(b.frame.sheet, DragonSheet.sleep);
    b.touch();
    expect(b.phase, DragonPhase.wake);
    expect(b.frame.sheet, DragonSheet.yawn);
    for (var i = 0; i < 15 * 5; i++) {
      b.step(1 / 15);
    }
    expect(b.phase, isNot(DragonPhase.wake));
    expect(b.phase, isNot(DragonPhase.sleep));
  });

  test('Drache: Antippen verscheucht ihn, er ist länger weg und kommt von der Gegenseite', () {
    final b = _brain(2, firstWait: 0.1);
    var steps = 0;
    while (b.phase != DragonPhase.look && steps++ < 100000) {
      b.step(1 / 15);
    }
    expect(b.touchRect.contains(b.pos), isTrue);
    b.touch();
    expect(b.phase, DragonPhase.leave);
    expect(b.frame.sheet, DragonSheet.flee);
    final exit = b.target.dx > 200 ? 1 : -1;
    steps = 0;
    while (b.visible && steps++ < 100000) {
      b.step(1 / 15);
    }
    expect(b.phase, DragonPhase.away);
    expect(b.waitLeft, greaterThanOrEqualTo(8));
    while (!b.visible && steps++ < 200000) {
      b.step(1 / 15);
    }
    expect(b.phase, DragonPhase.walkIn);
    expect(exit > 0 ? b.pos.dx < 0 : b.pos.dx > 400, isTrue);
  });

  test('Drache: Pause-Schild mittags, nur einmal pro Tag', () {
    final b = _brain(4, now: () => DateTime(2026, 12, 16, 12, 5), signs: true, firstWait: 0.1);
    var starts = 0;
    var was = false;
    final kinds = <DragonSign>[];
    for (var i = 0; i < 15 * 200; i++) {
      b.step(1 / 15);
      final on = b.phase == DragonPhase.sign;
      if (on && !was) {
        starts++;
        kinds.add(b.sign!);
        expect(b.flips, isFalse);
        expect(b.frame.sheet, DragonSheet.pause);
      }
      was = on;
    }
    expect(starts, 1);
    expect(kinds, [DragonSign.pause]);
  });

  test('Drache: Trink-was alle 15 Minuten, nachts keine Schilder', () {
    var t = DateTime(2026, 12, 16, 9);
    final b = _brain(6, now: () => t, signs: true, firstWait: 0.1);
    var drinks = 0;
    var was = false;
    for (var i = 0; i < 15 * 3000; i++) {
      t = t.add(const Duration(milliseconds: 66));
      b.step(1 / 15);
      final on = b.phase == DragonPhase.sign;
      if (on && !was && b.sign == DragonSign.drink) drinks++;
      was = on;
    }
    // 3000 Sekunden = 50 Minuten: mindestens zwei Erinnerungen.
    expect(drinks, greaterThanOrEqualTo(2));

    final n = _brain(6, now: () => DateTime(2026, 12, 16, 23, 30), signs: true, firstWait: 0.1);
    for (var i = 0; i < 15 * 1200; i++) {
      n.step(1 / 15);
      expect(n.phase, isNot(DragonPhase.sign));
    }
  });
}
