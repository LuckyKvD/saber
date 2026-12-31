import 'dart:math';

import 'package:saber/data/games/tiefenlicht/tl_config.dart';
import 'package:saber/data/games/tiefenlicht/tl_level.dart';

/// Eingaben eines Augenblicks; der Stick wirkt stufenlos.
class TlInput {
  double x = 0, y = 0;

  /// Kanonen- und Bombentaste gehalten.
  bool fire = false, bomb = false;
}

class TlPerson {
  TlPerson(this.at);
  final TlPoint at;
  bool aboard = false, safe = false;
  bool get waiting => !aboard && !safe;
}

enum TlFoeKind { turret, tank, drone, bat, mine, ghost }

/// Schwierigkeit: Leben, Schaden durch Gegner, Pausen der Gegner, Abstand der Geisterhubschrauber.
enum TlDifficulty {
  easy('Leicht', 7, 0.6, 1.4, 35),
  normal('Normal', 5, 1.0, 1.0, 24),
  hard('Schwer', 3, 1.4, 0.7, 14);

  const TlDifficulty(this.label, this.lives, this.damage, this.pause, this.ghostEvery);
  final String label;
  final int lives;
  final double damage, pause, ghostEvery;
}

enum TlPowerKind {
  spread('Streuschuss'),
  shield('Schutzschild'),
  fuel('Voller Tank'),
  life('Extraleben');

  const TlPowerKind(this.label);
  final String label;
}

/// Kapsel, die ein abgeschossener Gegner verliert.
class TlPower {
  TlPower(this.kind, this.x, this.y);
  final TlPowerKind kind;
  final double x, y;
}

class TlFoe {
  TlFoe(this.kind, this.x, this.y) : hp = kind == TlFoeKind.bat || kind == TlFoeKind.mine ? 1 : (kind == TlFoeKind.ghost ? 3 : 2);
  final TlFoeKind kind;
  double x, y;
  int hp;
  double dir = 1, wait = 1.2;

  /// Läuft die Vorwarnung, ist der Wert größer null.
  double warn = 0;
  bool awake = false;

  /// Nur Geisterhubschrauber: Restzeit, bis er verblasst.
  double life = TlConfig.ghostLife;

  bool get alive => hp > 0;
  double get radius => kind == TlFoeKind.bat || kind == TlFoeKind.mine ? 9 : 13;
}

class TlShot {
  TlShot(this.x, this.y, this.vx, this.vy, this.life, {this.bomb = false});
  double x, y, vx, vy, life;
  final bool bomb;
}

enum TlPhase { flying, crashed, won, over }

/// Der Spielkern ohne Oberfläche.
class TlGame {
  TlGame(this.level, {this.difficulty = TlDifficulty.normal}) {
    reset();
  }

  final TlLevel level;
  final TlDifficulty difficulty;
  final powers = <TlPower>[];

  /// Restzeiten der Power-Ups in Sekunden.
  double spread = 0, shield = 0;
  double _ghostWait = 0;
  final people = <TlPerson>[];
  final foes = <TlFoe>[];
  final shots = <TlShot>[], enemyShots = <TlShot>[];

  double x = 0, y = 0, vx = 0, vy = 0;
  double hull = 100, fuel = 100;
  double time = 0;
  int lives = 0;

  /// Flug- und Schussrichtung (-1 links, 1 rechts).
  int facing = 1;
  double tilt = 0, thrustNow = 0;
  var phase = TlPhase.flying;
  double _wait = 0, _lowWait = 0, _shotWait = 0, _bombWait = 0;
  int plantHp = TlConfig.plantHits;
  double escape = 0;
  int kills = 0;

  /// Steht gerade auf einer Tankstation.
  bool landed = false;

  /// Zuletzt benutzte Tankstation: dort geht es nach einem Absturz weiter.
  TlPoint? lastPad;

  /// Seit der letzten Abfrage geschehen: für Rüttler, Ton und Funken.
  final events = <String>[];

  /// Wo zuletzt etwas getroffen oder zerstört wurde.
  final blasts = <TlPoint>[];

  List<String> takeEvents() {
    final out = [...events];
    events.clear();
    return out;
  }

  int get saved => people.where((p) => p.safe).length;
  int get aboard => people.where((p) => p.aboard).length;
  int get missing => people.where((p) => p.waiting).length;

  /// Die Anlage ist geschützt, solange noch jemand wartet.
  bool get shielded => missing > 0;
  bool get plantDestroyed => level.plant != null && plantHp <= 0;

  int get score => saved * 500 + kills * 100 + (plantDestroyed ? 2000 : 0) + (phase == TlPhase.won ? max(0, 3000 - time.round() * 5) : 0);

  void reset() {
    level.broken.clear();
    x = level.start.x;
    y = level.start.y;
    vx = vy = 0;
    hull = fuel = 100;
    time = 0;
    lives = difficulty.lives;
    powers.clear();
    spread = shield = 0;
    _ghostWait = difficulty.ghostEvery;
    phase = TlPhase.flying;
    facing = 1;
    kills = 0;
    plantHp = TlConfig.plantHits;
    escape = 0;
    landed = false;
    lastPad = null;
    events.clear();
    blasts.clear();
    shots.clear();
    enemyShots.clear();
    people
      ..clear()
      ..addAll([for (final p in level.people) TlPerson(p)]);
    foes
      ..clear()
      ..addAll([
        for (final p in level.turrets) TlFoe(TlFoeKind.turret, p.x, p.y),
        for (final p in level.tanks) TlFoe(TlFoeKind.tank, p.x, p.y),
        for (final p in level.drones) TlFoe(TlFoeKind.drone, p.x, p.y),
        for (final p in level.mines) TlFoe(TlFoeKind.mine, p.x, p.y),
        // Ein Schwarm sind drei Tiere.
        for (final p in level.bats)
          for (final (dx, dy) in const [(-14.0, 0.0), (12.0, -10.0), (6.0, 14.0)]) TlFoe(TlFoeKind.bat, p.x + dx, p.y + dy),
      ]);
  }

  static double _dist(double ax, double ay, double bx, double by) => sqrt((ax - bx) * (ax - bx) + (ay - by) * (ay - by));

  bool get atBase => _dist(x, y, level.start.x, level.start.y) < 60;

  /// Wohin als Nächstes: der nächste Wartende, dann die Anlage, dann die Basis.
  TlPoint get goal {
    TlPoint? best;
    var d = double.infinity;
    for (final p in people) {
      if (!p.waiting) continue;
      final n = _dist(x, y, p.at.x, p.at.y);
      if (n < d) {
        d = n;
        best = p.at;
      }
    }
    if (best != null) return best;
    final plant = level.plant;
    return plant != null && !plantDestroyed ? plant : level.start;
  }

  void step(TlInput input) {
    const dt = TlConfig.step;
    if (phase == TlPhase.won || phase == TlPhase.over) return;
    if (plantDestroyed) {
      escape -= dt;
      if (escape <= 0) {
        escape = 0;
        phase = TlPhase.over;
        events.add('crash');
        return;
      }
    }
    time += dt;
    if (phase == TlPhase.crashed) {
      _wait -= dt;
      if (_wait <= 0) _respawn();
      return;
    }

    var ix = input.x, iy = input.y;
    final len = sqrt(ix * ix + iy * iy);
    final mag = min(1.0, len);
    if (len > 0) {
      ix = ix / len * mag;
      iy = iy / len * mag;
    }
    thrustNow = mag;
    vx += ix * TlConfig.thrust * dt;
    vy += iy * TlConfig.thrust * dt;
    // Ohne Treibstoff sackt der Hubschrauber durch.
    if (fuel <= 0) vy += TlConfig.thrust * 1.4 * dt;
    final damp = exp(-TlConfig.drag * dt);
    vx *= damp;
    vy *= damp;
    x += vx * dt;
    y = max(TlConfig.mothRadius + 0.5, y + vy * dt);
    _collide();
    if (phase != TlPhase.flying) return;

    tilt += ((ix * 0.45) - tilt) * min(1, dt * 8);
    if (ix.abs() > 0.25) facing = ix > 0 ? 1 : -1;

    if (spread > 0) spread = max(0, spread - dt);
    if (shield > 0) shield = max(0, shield - dt);
    _ghosts(dt);
    _powers();
    _weapons(input, dt);
    _foes(dt);
    if (phase != TlPhase.flying) return;
    _people();
    _fuel(dt, mag);
  }

  /// Fels und Sperren sind tödlich; nur auf einer Tankstation darf man aufsetzen.
  void _collide() {
    landed = false;
    final h = level.hit(x, y, TlConfig.mothRadius + 0.5);
    if (h == null) return;
    final pad = level.pads.where((p) => (p.x - x).abs() <= TlConfig.padHalf && (p.y - y - TlConfig.mothRadius).abs() < 8).firstOrNull;
    if (pad != null && h.ny < -0.9 && sqrt(vx * vx + vy * vy) <= TlConfig.landSpeed) {
      landed = true;
      y = pad.y - TlConfig.mothRadius;
      vx *= 0.9;
      if (vy > 0) vy = 0;
      if (lastPad != pad) {
        lastPad = pad;
        events.add('refuel');
      }
      return;
    }
    // Der halbe Punkt Spielraum gilt nur fürs Aufsetzen.
    if (h.depth > 0.5) _crash();
  }

  /// Geisterhubschrauber tauchen nur unter der Erde auf und fliegen durch den Fels.
  void _ghosts(double dt) {
    if (y < TlConfig.ghostDepth || landed || foes.any((f) => f.alive && f.kind == TlFoeKind.ghost)) return;
    _ghostWait -= dt;
    if (_ghostWait > 0) return;
    _ghostWait = difficulty.ghostEvery;
    foes.removeWhere((f) => !f.alive && f.kind == TlFoeKind.ghost);
    foes.add(TlFoe(TlFoeKind.ghost, x - facing * TlConfig.ghostFrom, y - 40)..wait = 1.5);
    events.add('ghost');
  }

  void _powers() {
    for (var i = powers.length - 1; i >= 0; i--) {
      final p = powers[i];
      if (_dist(x, y, p.x, p.y) > TlConfig.powerReach) continue;
      powers.removeAt(i);
      switch (p.kind) {
        case TlPowerKind.spread:
          spread = TlConfig.powerSeconds;
        case TlPowerKind.shield:
          shield = TlConfig.powerSeconds;
        case TlPowerKind.fuel:
          fuel = hull = 100;
        case TlPowerKind.life:
          lives++;
      }
      events.add('power${p.kind.index}');
    }
  }

  void _damage(double amount) {
    if (shield > 0) return;
    hull -= amount * difficulty.damage;
    if (hull <= 0) _crash();
  }

  void _crash() {
    if (phase != TlPhase.flying) return;
    hull = 0;
    lives--;
    phase = lives > 0 ? TlPhase.crashed : TlPhase.over;
    _wait = TlConfig.respawnAfter;
    blasts.add((x: x, y: y));
    events.add('crash');
  }

  void _respawn() {
    final pad = lastPad;
    x = pad?.x ?? level.start.x;
    y = pad == null ? level.start.y : pad.y - TlConfig.mothRadius;
    vx = vy = 0;
    hull = 100;
    fuel = 100;
    enemyShots.clear();
    phase = TlPhase.flying;
  }

  void _weapons(TlInput input, double dt) {
    _shotWait -= dt;
    _bombWait -= dt;
    if (input.fire && _shotWait <= 0) {
      _shotWait = TlConfig.shotPause;
      for (final up in spread > 0 ? const [-90.0, 0.0, 90.0] : const [0.0]) {
        shots.add(TlShot(x + facing * 18, y + 2, facing * TlConfig.shotSpeed + vx * 0.3, up, TlConfig.shotLife));
      }
      events.add('shoot');
    }
    if (input.bomb && _bombWait <= 0) {
      _bombWait = TlConfig.bombPause;
      shots.add(TlShot(x, y + 14, vx * 0.6, max(60, vy), 4, bomb: true));
      events.add('drop');
    }
    for (var i = shots.length - 1; i >= 0; i--) {
      final s = shots[i];
      s.life -= dt;
      if (s.bomb) s.vy += TlConfig.bombGravity * dt;
      s.x += s.vx * dt;
      s.y += s.vy * dt;
      final wall = level.solidAt(s.x, s.y);
      final foe = foes.where((f) => f.alive && _dist(s.x, s.y, f.x, f.y) < f.radius + 5).firstOrNull;
      final plant = level.plant;
      final onPlant = plant != null && !plantDestroyed && _dist(s.x, s.y, plant.x, plant.y) < TlConfig.plantRadius + 3;
      if (s.life > 0 && !wall && foe == null && !onPlant) continue;
      shots.removeAt(i);
      if (level.breakAt(s.x, s.y, s.bomb ? TlConfig.bombRadius : 6)) {
        blasts.add((x: s.x, y: s.y));
        events.add('break');
      }
      if (s.bomb) {
        blasts.add((x: s.x, y: s.y));
        events.add('bomb');
        for (final f in foes) {
          if (f.alive && _dist(s.x, s.y, f.x, f.y) < TlConfig.bombRadius + f.radius) _hurt(f, TlConfig.bombDamage);
        }
        if (plant != null && _dist(s.x, s.y, plant.x, plant.y) < TlConfig.bombRadius + TlConfig.plantRadius) _hitPlant(TlConfig.bombDamage);
      } else if (foe != null) {
        _hurt(foe, 1);
      } else if (onPlant) {
        _hitPlant(1);
      }
    }
  }

  void _hurt(TlFoe f, int damage) {
    if (!f.alive) return;
    f.hp -= damage;
    if (f.alive) return;
    kills++;
    // Jeder dritte Abschuss lässt eine Kapsel zurück; die Sorte wechselt reihum.
    if (kills % 3 == 0) powers.add(TlPower(TlPowerKind.values[(kills ~/ 3 - 1) % TlPowerKind.values.length], f.x, f.y - 12));
    blasts.add((x: f.x, y: f.y));
    events.add('kill');
  }

  void _hitPlant(int damage) {
    final plant = level.plant;
    if (plant == null || plantDestroyed) return;
    if (shielded) {
      events.add('shield');
      return;
    }
    plantHp -= damage;
    if (!plantDestroyed) {
      events.add('plant');
      return;
    }
    escape = TlConfig.escapeSeconds;
    blasts.add(plant);
    events.add('destroyed');
  }

  /// Zusammenstoß mit einem Gegner: er ist weg, die Hülle leidet.
  void _ram(TlFoe f, double damage) {
    f.hp = 0;
    blasts.add((x: f.x, y: f.y));
    events.add('hurt');
    _damage(damage);
  }

  void _foes(double dt) {
    for (final f in foes) {
      if (!f.alive) continue;
      final d = _dist(x, y, f.x, f.y);
      final touch = d < TlConfig.mothRadius + f.radius;
      if (f.kind == TlFoeKind.mine) {
        if (touch) _ram(f, TlConfig.mineDamage);
        if (phase != TlPhase.flying) return;
        continue;
      }
      if (f.kind == TlFoeKind.ghost) {
        f.life -= dt;
        if (f.life <= 0) {
          f.hp = 0;
          continue;
        }
        f.dir = x >= f.x ? 1 : -1;
        // Er hält etwas Abstand und schießt.
        if (d > 110) {
          f.x += (x - f.x) / d * TlConfig.ghostSpeed * dt;
          f.y += (y - f.y) / d * TlConfig.ghostSpeed * dt;
        }
        if (touch) _ram(f, TlConfig.batDamage);
        if (phase != TlPhase.flying) return;
        if (!f.alive) continue;
      }
      if (f.kind == TlFoeKind.bat) {
        if (d < TlConfig.batWake && level.sees(f.x, f.y, x, y)) f.awake = true;
        if (!f.awake) continue;
        final nx = f.x + (x - f.x) / max(d, 1) * TlConfig.batSpeed * dt, ny = f.y + (y - f.y) / max(d, 1) * TlConfig.batSpeed * dt;
        if (!level.solidAt(nx, f.y)) f.x = nx;
        if (!level.solidAt(f.x, ny)) f.y = ny;
        if (touch) _ram(f, TlConfig.batDamage);
        if (phase != TlPhase.flying) return;
        continue;
      }
      if (f.kind == TlFoeKind.drone || f.kind == TlFoeKind.tank) {
        final tank = f.kind == TlFoeKind.tank;
        final nx = f.x + f.dir * (tank ? TlConfig.tankSpeed : TlConfig.droneSpeed) * dt;
        final ahead = nx + f.dir * 20;
        if (level.solidAt(ahead, f.y) || tank && !level.solidAt(ahead, f.y + 14)) {
          f.dir = -f.dir;
        } else {
          f.x = nx;
        }
      }
      final range = f.kind == TlFoeKind.drone ? TlConfig.droneRange : TlConfig.turretRange;
      final seen = d < range && (f.kind == TlFoeKind.ghost || level.sees(f.x, f.y - 6, x, y));
      if (f.warn > 0) {
        f.warn -= dt;
        if (f.warn > 0) continue;
        f.warn = 0;
        f.wait = (f.kind == TlFoeKind.drone || f.kind == TlFoeKind.ghost ? TlConfig.dronePause : TlConfig.turretPause) * difficulty.pause;
        if (seen) {
          enemyShots.add(TlShot(f.x, f.y - 6, (x - f.x) / max(d, 1) * TlConfig.enemyShotSpeed, (y - f.y + 6) / max(d, 1) * TlConfig.enemyShotSpeed, 3));
          events.add('enemyshot');
        }
        continue;
      }
      f.wait -= dt;
      if (f.wait <= 0 && seen) f.warn = TlConfig.warn;
    }
    for (var i = enemyShots.length - 1; i >= 0; i--) {
      final s = enemyShots[i];
      s.life -= dt;
      s.x += s.vx * dt;
      s.y += s.vy * dt;
      final hit = _dist(s.x, s.y, x, y) < TlConfig.mothRadius + 3;
      if (!hit && s.life > 0 && !level.solidAt(s.x, s.y)) continue;
      enemyShots.removeAt(i);
      if (!hit) continue;
      blasts.add((x: s.x, y: s.y));
      events.add('hurt');
      _damage(TlConfig.enemyDamage);
      if (phase != TlPhase.flying) return;
    }
  }

  /// Langsam dicht darüber fliegen rettet; an der Basis steigen alle aus.
  void _people() {
    final slow = sqrt(vx * vx + vy * vy) <= TlConfig.rescueSpeed;
    for (final p in people) {
      if (!p.waiting || !slow || _dist(x, y, p.at.x, p.at.y) > TlConfig.rescueReach || !level.sees(p.at.x, p.at.y, x, y)) continue;
      p.aboard = true;
      events.add('rescue');
    }
    if (!atBase) return;
    var any = false;
    for (final p in people) {
      if (!p.aboard) continue;
      p
        ..aboard = false
        ..safe = true;
      any = true;
    }
    if (any) events.add('delivered');
    if (plantDestroyed && missing == 0) {
      phase = TlPhase.won;
      events.add('won');
    }
  }

  void _fuel(double dt, double mag) {
    if (landed) {
      fuel = min(100, fuel + TlConfig.charge * dt);
      hull = min(100, hull + TlConfig.repair * dt);
    } else {
      fuel = max(0, fuel - (TlConfig.drainIdle + TlConfig.drainThrust * mag) * dt);
    }
    _lowWait -= dt;
    if (fuel < TlConfig.lowFuel && !landed && _lowWait <= 0) {
      _lowWait = 1.4;
      events.add('low');
    }
  }
}
