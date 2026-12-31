import 'dart:math';

import 'package:saber/data/games/tiefenlicht/tl_config.dart';

/// Ein Ort in der Welt.
typedef TlPoint = ({double x, double y});

/// Eine Karte aus einer Textdatei: `#` Fels, `.` Luft, `=` Sperre (zerschießbar), `S` Basis,
/// `P` Tankstation, `M` Verschüttete, `R` Bohranlage, `B` Geschütz, `Z` Panzer, `D` Wachkugel,
/// `F` Flatterlinge, `N` Schwebemine, `T` Tropfstein, `^`/`v` Auf- und Abwind, `G` Hebetor,
/// `Q` Sporenpilz, `K` Endgegner (statt der Anlage), `A` Munitionsdepot.
class TlLevel {
  TlLevel._(this.name, this._rows);

  factory TlLevel.parse(String name, String text, {bool dark = false}) {
    final rows = [for (final line in text.split('\n')) if (line.trim().isNotEmpty) line.trim()];
    if (rows.isEmpty || rows.any((r) => r.length != rows.first.length)) throw const FormatException('Karte beschädigt');
    final level = TlLevel._(name, rows)..dark = dark;
    const t = TlConfig.tile;
    for (var y = 0; y < level.rows; y++) {
      for (var x = 0; x < level.cols; x++) {
        final at = (x: (x + 0.5) * t, y: (y + 0.5) * t);
        // Unterkante der Kachel: dort steht, was auf dem Boden liegt.
        final floor = (y + 1) * t;
        switch (rows[y][x]) {
          case 'S':
            level.start = (x: at.x, y: floor - TlConfig.mothRadius);
            level.pads.add((x: at.x, y: floor));
          case 'P':
            level.pads.add((x: at.x, y: floor));
          case 'M':
            level.people.add((x: at.x, y: floor - TlConfig.personHeight / 2));
          case 'R':
            level.plant = (x: at.x, y: floor - TlConfig.plantRadius);
          case 'K':
            level
              ..boss = true
              ..plant = (x: at.x, y: floor - TlConfig.bossRadius);
          case 'T':
            level.drips.add((x: at.x, y: y * t + 9));
          case 'A':
            level.depots.add((x: at.x, y: floor - 8));
          case 'Q':
            level.spores.add((x: at.x, y: floor - 8));
          case 'B':
            level.turrets.add((x: at.x, y: floor - 9));
          case 'Z':
            level.tanks.add((x: at.x, y: floor - 9));
          case 'D':
            level.drones.add(at);
          case 'F':
            level.bats.add(at);
          case 'N':
            level.mines.add(at);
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
  TlPoint? plant;

  /// Die Anlage ist der Endgegner.
  bool boss = false;

  /// Nur das eigene Licht und was selbst leuchtet ist zu sehen.
  bool dark = false;

  /// Stehen die Hebetore gerade unten? Setzt das Spiel nach seinem Takt.
  bool gatesClosed = false;
  final drips = <TlPoint>[], spores = <TlPoint>[], depots = <TlPoint>[];

  /// Aufsetzflächen: Mitte der Oberkante des Bodens.
  final pads = <TlPoint>[];
  final people = <TlPoint>[], turrets = <TlPoint>[], tanks = <TlPoint>[], drones = <TlPoint>[], bats = <TlPoint>[], mines = <TlPoint>[];

  /// Schon zerschossene Sperren (Zeile × Breite + Spalte).
  final broken = <int>{};

  String _at(int x, int y) => x < 0 || y < 0 || x >= cols || y >= rows ? '#' : _rows[y][x];

  bool rockTile(int x, int y) => _at(x, y) == '#';
  bool barrierTile(int x, int y) => _at(x, y) == '=' && !broken.contains(y * cols + x);
  bool gateTile(int x, int y) => _at(x, y) == 'G';
  bool solidTile(int x, int y) => rockTile(x, y) || barrierTile(x, y) || gatesClosed && gateTile(x, y);

  /// -1 Aufwind, 1 Abwind, 0 ruhig.
  int windAt(double x, double y) => switch (_at((x / TlConfig.tile).floor(), (y / TlConfig.tile).floor())) {
    '^' => -1,
    'v' => 1,
    _ => 0,
  };
  bool solidAt(double x, double y) => solidTile((x / TlConfig.tile).floor(), (y / TlConfig.tile).floor());

  /// Zerstört die Sperren im Umkreis; liefert, ob eine getroffen wurde.
  bool breakAt(double x, double y, double r) {
    const t = TlConfig.tile;
    var any = false;
    for (var ty = ((y - r) / t).floor(); ty <= ((y + r) / t).floor(); ty++) {
      for (var tx = ((x - r) / t).floor(); tx <= ((x + r) / t).floor(); tx++) {
        if (!barrierTile(tx, ty)) continue;
        final dx = x - x.clamp(tx * t, (tx + 1) * t), dy = y - y.clamp(ty * t, (ty + 1) * t);
        if (dx * dx + dy * dy > r * r) continue;
        broken.add(ty * cols + tx);
        any = true;
      }
    }
    return any;
  }

  /// Freie Sicht zwischen zwei Punkten.
  bool sees(double ax, double ay, double bx, double by) {
    final steps = max(1, (max((bx - ax).abs(), (by - ay).abs()) / 12).ceil());
    for (var i = 1; i < steps; i++) {
      if (solidAt(ax + (bx - ax) * i / steps, ay + (by - ay) * i / steps)) return false;
    }
    return true;
  }

  /// Tiefste Überschneidung eines Kreises mit Fels oder Sperre: Richtung heraus und Tiefe.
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

  /// Kacheln, die man von der Basis aus durch mindestens [gap] Kacheln breite Gänge erreicht
  /// (Sperren zählen als offen).
  Set<(int, int)> reachable([int gap = 4]) {
    bool fits(int x, int y) {
      for (var ox = 0; ox < gap; ox++) {
        for (var oy = 0; oy < gap; oy++) {
          var free = true;
          for (var i = 0; i < gap && free; i++) {
            for (var j = 0; j < gap && free; j++) {
              free = !rockTile(x - ox + i, y - oy + j);
            }
          }
          if (free) return true;
        }
      }
      return false;
    }

    final seen = <(int, int)>{};
    final todo = [((start.x / TlConfig.tile).floor(), (start.y / TlConfig.tile).floor())];
    while (todo.isNotEmpty) {
      final (x, y) = todo.removeLast();
      if (rockTile(x, y) || !fits(x, y) || !seen.add((x, y))) continue;
      todo.addAll([(x + 1, y), (x - 1, y), (x, y + 1), (x, y - 1)]);
    }
    return seen;
  }
}
