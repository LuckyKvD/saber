import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:saber/components/dock/bubble_grid.dart';

void main() {
  const screen = Size(400, 800);
  final grid = BubbleGrid(screen, 40);

  test('Zellen: Rand links und rechts gleich, Zellen ohne Überlappung', () {
    expect(grid.cols, 8);
    final first = grid.origin(0, 0).dx;
    final last = grid.origin(grid.cols - 1, 0).dx + 40;
    expect(first, closeTo(screen.width - last, 0.001));
    expect(grid.origin(1, 0).dx - grid.origin(0, 0).dx, 48);
  });

  test('Ein Knopf rastet auf die nächste Zelle ein', () {
    final p = grid.toFraction(grid.origin(3, 5) + const Offset(9, -7));
    final r = grid.snap<String>({'a': p});
    final px = grid.toPixels(r['a']!);
    expect(px.dx, closeTo(grid.origin(3, 5).dx, 0.001));
    expect(px.dy, closeTo(grid.origin(3, 5).dy, 0.001));
  });

  test('Zwei Knöpfe auf derselben Zelle: der losgelassene behält sie, der andere weicht aus', () {
    final p = grid.toFraction(grid.origin(2, 2));
    final r = grid.snap<String>({'a': p, 'b': p}, first: 'b');
    expect(grid.toPixels(r['b']!), grid.origin(2, 2));
    final a = grid.toPixels(r['a']!);
    expect(a, isNot(grid.origin(2, 2)));
    // Nachbarzelle: genau eine Zellbreite oder -höhe entfernt.
    expect((a - grid.origin(2, 2)).distance, closeTo(48, 0.001));
  });

  test('Ergebnis liegt immer auf dem Bildschirm und alle Zellen sind verschieden', () {
    final in_ = {for (var i = 0; i < 6; i++) 'k$i': const Offset(0.5, 0.5)};
    final r = grid.snap<String>(in_);
    final seen = <Offset>{};
    for (final f in r.values) {
      expect(f.dx, inInclusiveRange(0, 1));
      expect(f.dy, inInclusiveRange(0, 1));
      expect(seen.add(grid.toPixels(f)), isTrue);
    }
  });

  test('Mehr Knöpfe als Zellen: Rest bleibt unverändert', () {
    final tiny = BubbleGrid(const Size(40, 40), 40);
    final r = tiny.snap<String>({'a': const Offset(0, 0), 'b': const Offset(1, 1)});
    expect(r['b'], const Offset(1, 1));
  });

  test('Erneutes Einrasten ändert nichts (stabil)', () {
    final once = grid.snap<String>({'a': const Offset(0.31, 0.42), 'b': const Offset(0.33, 0.44)});
    final twice = grid.snap<String>(once);
    for (final k in once.keys) {
      expect((grid.toPixels(once[k]!) - grid.toPixels(twice[k]!)).distance, lessThan(0.001));
    }
  });
}
