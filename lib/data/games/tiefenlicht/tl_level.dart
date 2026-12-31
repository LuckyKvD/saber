import 'dart:math';

import 'package:saber/data/games/tiefenlicht/tl_config.dart';

/// Ein Ort in der Welt.
typedef TlPoint = ({double x, double y});

/// Eine Karte aus einer Textdatei: `#` Fels, `.` Luft, `~` Wasser, `S` Basis, `M` Verschüttete,
/// `W` Verschüttete im Wasser, `R` Bohranlage, `B` Geschütz, `D` Wachkugel, `F` Flatterlinge,
/// `T` Laternenturm, `K` Glutkern, `Q` Thermalquelle, `G` Geheimnis.
class TlLevel {
  TlLevel._(this.name, this._rows, this.dark);

  factory TlLevel.parse(String name, String text, {bool dark = false}) {
    final rows = [for (final line in text.split('\n')) if (line.trim().isNotEmpty) line.trim()];
    if (rows.isEmpty || rows.any((r) => r.length != rows.first.length)) throw const FormatException('Karte beschädigt');
    final level = TlLevel._(name, rows, dark);
    const t = TlConfig.tile;
    for (var y = 0; y < level.rows; y++) {
      for (var x = 0; x < level.cols; x++) {
        final at = (x: (x + 0.5) * t, y: (y + 0.5) * t);
        // Unterkante der Kachel: dort steht, was auf dem Boden liegt.
        final floor = (y + 1) * t;
        switch (rows[y][x]) {
          case 'S':
            level.start = at;
          case 'M':
            level.people.add((x: at.x, y: floor - TlConfig.personHeight / 2));
          case 'W':
            level.people.add(at);
          case 'R':
            level.plant = (x: at.x, y: floor - TlConfig.plantRadius);
          case 'B':
            level.turrets.add((x: at.x, y: floor - 9));
          case 'D':
            level.drones.add(at);
          case 'F':
            level.bats.add(at);
          case 'T':
            level.towers.add(at);
          case 'K':
            level.cores.add((x: at.x, y: floor - TlConfig.coreRadius));
          case 'Q':
            level.springs.add(at);
          case 'G':
            level.secrets.add(at);
        }
      }
    }
    return level;
  }

  final String name;
  final List<String> _rows;

  /// Erst spätere Karten sind dunkel und brauchen den Scheinwerfer.
  final bool dark;

  int get cols => _rows.first.length;
  int get rows => _rows.length;
  double get width => cols * TlConfig.tile;
  double get height => rows * TlConfig.tile;

  TlPoint start = (x: 0, y: 0);
  TlPoint? plant;
  final people = <TlPoint>[], turrets = <TlPoint>[], drones = <TlPoint>[], bats = <TlPoint>[];
  final towers = <TlPoint>[], cores = <TlPoint>[], springs = <TlPoint>[], secrets = <TlPoint>[];

  String _at(int x, int y) => x < 0 || y < 0 || x >= cols || y >= rows ? '#' : _rows[y][x];

  bool solidTile(int x, int y) => _at(x, y) == '#';
  bool waterTile(int x, int y) => _at(x, y) == '~' || _at(x, y) == 'W';

  bool solidAt(double x, double y) => solidTile((x / TlConfig.tile).floor(), (y / TlConfig.tile).floor());
  bool waterAt(double x, double y) => waterTile((x / TlConfig.tile).floor(), (y / TlConfig.tile).floor());

  /// Freie Sicht zwischen zwei Punkten.
  bool sees(double ax, double ay, double bx, double by) {
    final steps = max(1, (max((bx - ax).abs(), (by - ay).abs()) / 12).ceil());
    for (var i = 1; i < steps; i++) {
      if (solidAt(ax + (bx - ax) * i / steps, ay + (by - ay) * i / steps)) return false;
    }
    return true;
  }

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

  /// Alle Kacheln, die man von der Basis aus durch mindestens zwei Kacheln breite Gänge erreicht.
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
