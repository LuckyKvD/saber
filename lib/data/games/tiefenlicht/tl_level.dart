import 'dart:math';

import 'package:saber/data/games/tiefenlicht/tl_config.dart';

/// Ein Ort in der Welt.
typedef TlPoint = ({double x, double y});

/// Eine Karte aus einer Textdatei: `#` Fels, `.` Luft, `S` Start, `T` Laternenturm, `K` Glutkern,
/// `Q` Thermalquelle, `G` Geheimnis, `X` Ausgang.
class TlLevel {
  TlLevel._(this.name, this._rows);

  factory TlLevel.parse(String name, String text) {
    final rows = [for (final line in text.split('\n')) if (line.trim().isNotEmpty) line.trim()];
    if (rows.isEmpty || rows.any((r) => r.length != rows.first.length)) throw const FormatException('Karte beschädigt');
    final level = TlLevel._(name, rows);
    for (var y = 0; y < level.rows; y++) {
      for (var x = 0; x < level.cols; x++) {
        final at = (x: (x + 0.5) * TlConfig.tile, y: (y + 0.5) * TlConfig.tile);
        switch (rows[y][x]) {
          case 'S':
            level.start = at;
          case 'T':
            level.towers.add(at);
          case 'K':
            // Der Kern liegt auf dem Boden der Kachel.
            level.cores.add((x: at.x, y: (y + 1) * TlConfig.tile - TlConfig.coreRadius));
          case 'Q':
            level.springs.add(at);
          case 'G':
            level.secrets.add(at);
          case 'X':
            level.exit = at;
        }
      }
    }
    return level;
  }

  final String name;
  final List<String> _rows;
  int get cols => _rows.first.length;
  int get rows => _rows.length;
  double get width => cols * TlConfig.tile;
  double get height => rows * TlConfig.tile;

  TlPoint start = (x: 0, y: 0);
  TlPoint exit = (x: 0, y: 0);
  final towers = <TlPoint>[], cores = <TlPoint>[], springs = <TlPoint>[], secrets = <TlPoint>[];

  bool solidTile(int x, int y) => x < 0 || y < 0 || x >= cols || y >= rows || _rows[y][x] == '#';

  bool solidAt(double x, double y) => solidTile((x / TlConfig.tile).floor(), (y / TlConfig.tile).floor());

  /// Tiefste Überschneidung eines Kreises mit dem Fels: Richtung aus dem Fels heraus und Tiefe.
  ({double nx, double ny, double depth})? hit(double x, double y, double r) {
    ({double nx, double ny, double depth})? best;
    const t = TlConfig.tile;
    for (var ty = ((y - r) / t).floor(); ty <= ((y + r) / t).floor(); ty++) {
      for (var tx = ((x - r) / t).floor(); tx <= ((x + r) / t).floor(); tx++) {
        if (!solidTile(tx, ty)) continue;
        final px = x.clamp(tx * t, (tx + 1) * t), py = y.clamp(ty * t, (ty + 1) * t);
        final dx = x - px, dy = y - py;
        final d = sqrt(dx * dx + dy * dy);
        if (d >= r || d == 0) continue;
        final depth = r - d;
        if (best == null || depth > best.depth) best = (nx: dx / d, ny: dy / d, depth: depth);
      }
    }
    return best;
  }

  /// Alle Kacheln, die man vom Start aus durch mindestens zwei Kacheln breite Gänge erreicht.
  Set<(int, int)> reachable() {
    bool wide(int x, int y) => [
      for (final (dx, dy) in const [(0, 0), (-1, 0), (0, -1), (-1, -1)])
        !solidTile(x + dx, y + dy) && !solidTile(x + dx + 1, y + dy) && !solidTile(x + dx, y + dy + 1) && !solidTile(x + dx + 1, y + dy + 1),
    ].contains(true);
    final seen = <(int, int)>{};
    final todo = [((start.x / TlConfig.tile).floor(), (start.y / TlConfig.tile).floor())];
    while (todo.isNotEmpty) {
      final (x, y) = todo.removeLast();
      if (solidTile(x, y) || !wide(x, y) || !seen.add((x, y))) continue;
      todo.addAll([(x + 1, y), (x - 1, y), (x, y + 1), (x, y - 1)]);
    }
    return seen;
  }
}
