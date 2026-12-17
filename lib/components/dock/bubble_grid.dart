import 'dart:math' as math;
import 'dart:ui';

/// Gitter für die schwebenden Fenster-Knöpfe: Zellen der Knopfgröße plus [gap], gleichmäßig
/// auf den Bildschirm verteilt (links und rechts gleicher Rand, oben und unten gleicher Rand).
class BubbleGrid {
  BubbleGrid(this.screen, this.button, {this.gap = 8})
    : cell = button + gap,
      cols = math.max(1, ((screen.width + gap) / (button + gap)).floor()),
      rows = math.max(1, ((screen.height + gap) / (button + gap)).floor()) {
    final usedW = cols * cell - gap, usedH = rows * cell - gap;
    left = math.max(0, (screen.width - usedW) / 2);
    top = math.max(0, (screen.height - usedH) / 2);
  }

  final Size screen;
  final double button, gap, cell;
  final int cols, rows;
  late final double left, top;

  /// Linke obere Ecke der Zelle ([c], [r]) in Pixeln.
  Offset origin(int c, int r) => Offset(left + c * cell, top + r * cell);

  double get _maxX => math.max(0, screen.width - button);
  double get _maxY => math.max(0, screen.height - button);

  Offset toPixels(Offset frac) => Offset(frac.dx * _maxX, frac.dy * _maxY);

  Offset toFraction(Offset px) => Offset(_maxX == 0 ? 0 : (px.dx / _maxX).clamp(0.0, 1.0), _maxY == 0 ? 0 : (px.dy / _maxY).clamp(0.0, 1.0));

  /// Rastet die Knöpfe ein. [fracs] sind Anteile (0 bis 1) der Bildschirmfläche, in der die linke
  /// obere Ecke liegen darf. Der Knopf [first] (der gerade losgelassene) sucht sich zuerst seine
  /// nächste Zelle; alle anderen folgen in der Reihenfolge der Einträge und weichen auf die
  /// nächste freie Zelle aus. Gibt es mehr Knöpfe als Zellen, bleibt der Rest unverändert.
  Map<K, Offset> snap<K>(Map<K, Offset> fracs, {K? first}) {
    final order = <K>[if (first != null && fracs.containsKey(first)) first, ...fracs.keys.where((k) => k != first)];
    final taken = <int>{};
    final out = <K, Offset>{};
    for (final k in order) {
      final p = toPixels(fracs[k]!);
      var best = -1;
      var bestD = double.infinity;
      for (var r = 0; r < rows; r++) {
        for (var c = 0; c < cols; c++) {
          final id = r * cols + c;
          if (taken.contains(id)) continue;
          final o = origin(c, r);
          final d = (o.dx - p.dx) * (o.dx - p.dx) + (o.dy - p.dy) * (o.dy - p.dy);
          if (d < bestD) {
            bestD = d;
            best = id;
          }
        }
      }
      if (best < 0) {
        out[k] = fracs[k]!;
        continue;
      }
      taken.add(best);
      out[k] = toFraction(origin(best % cols, best ~/ cols));
    }
    return out;
  }
}
