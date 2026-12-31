import 'dart:math';

import 'package:saber/data/games/tiefenlicht/tl_config.dart';
import 'package:saber/data/games/tiefenlicht/tl_level.dart';

/// Eingaben eines Augenblicks; die Sticks wirken stufenlos.
class TlInput {
  double x = 0, y = 0;

  /// Rechter Stick: Scheinwerfer; seine Seite bestimmt auch die Schussrichtung. (0, 0) = folgt dem Flug.
  double aimX = 0, aimY = 0;

  /// -1 Seil einholen, +1 ablassen.
  double reel = 0;

  /// Kanonen- und Bombentaste gehalten.
  bool fire = false, bomb = false;
}

/// Etwas, das am Seil hängen kann.
sealed class TlLoad {
  TlLoad(this.home) : x = home.x, y = home.y;
  final TlPoint home;
  double x, y, vx = 0, vy = 0;

  double get radius;

  void reset() {
    x = home.x;
    y = home.y;
    vx = vy = 0;
  }
}

class TlCore extends TlLoad {
  TlCore(super.home);

  /// 1 = unversehrt.
  double health = 1;
  bool delivered = false;

  @override
  double get radius => TlConfig.coreRadius;

  @override
  void reset() {
    super.reset();
    health = 1;
  }
}

enum TlWhere { waiting, aboard, safe }

class TlPerson extends TlLoad {
  TlPerson(super.home, {required this.swims});

  /// Treibt im Wasser: nur mit der Winde zu retten.
  final bool swims;
  var where = TlWhere.waiting;
  bool walking = false;

  @override
  double get radius => TlConfig.personHeight / 2;
}

enum TlFoeKind { turret, drone, bat }

class TlFoe {
  TlFoe(this.kind, this.x, this.y) : hp = kind == TlFoeKind.bat ? 1 : 2;
  final TlFoeKind kind;
  double x, y;
  int hp;
  double dir = 1, wait = 1.2;

  /// Läuft die Vorwarnung, ist der Wert größer null.
  double warn = 0;
  bool awake = false;

  bool get alive => hp > 0;
  double get radius => kind == TlFoeKind.bat ? 9 : 13;
}

class TlShot {
  TlShot(this.x, this.y, this.vx, this.vy, this.life, {this.bomb = false});
  double x, y, vx, vy, life;
  final bool bomb;
}

enum TlPhase { flying, crashed, won, over }

/// Der Spielkern ohne Oberfläche.
class TlGame {
  TlGame(this.level) {
    reset();
  }

  final TlLevel level;
  final cores = <TlCore>[];
  final people = <TlPerson>[];
  final foes = <TlFoe>[];
  final shots = <TlShot>[], enemyShots = <TlShot>[];

  double x = 0, y = 0, vx = 0, vy = 0;
  double hull = 100, energy = 100;
  double time = 0;
  int lives = TlConfig.lives;

  /// Blickrichtung des Scheinwerfers (Bogenmaß) und Schussrichtung (-1 links, 1 rechts).
  double aim = 0;
  int facing = 1;
  double tilt = 0, thrustNow = 0;
  bool bright = true;
  TlLoad? carried;
  double rope = TlConfig.ropeGrab;
  var phase = TlPhase.flying;
  double _wait = 0, _lastSwing = 0, _lowWait = 0, _shotWait = 0, _bombWait = 0, _waterWait = 0;
  int wallTouches = 0;
  int plantHp = TlConfig.plantHits;
  double escape = 0;
  int kills = 0;
  bool secretFound = false;
  final lit = <int>{};

  /// Seit der letzten Abfrage geschehen: für Rüttler, Ton und Funken.
  final events = <String>[];

  /// Wo zuletzt etwas getroffen oder zerstört wurde.
  final blasts = <TlPoint>[];

  List<String> takeEvents() {
    final out = [...events];
    events.clear();
    return out;
  }

  int get saved => people.where((p) => p.where == TlWhere.safe).length;
  int get aboard => people.where((p) => p.where == TlWhere.aboard).length;
  int get missing => people.where((p) => p.where == TlWhere.waiting).length;

  /// Die Anlage ist geschützt, solange noch jemand wartet.
  bool get shielded => missing > 0;
  bool get plantDestroyed => level.plant != null && plantHp <= 0;

  int get score =>
      saved * 500 +
      kills * 100 +
      lit.length * 300 +
      (secretFound ? 500 : 0) +
      (plantDestroyed ? 2000 : 0) +
      (phase == TlPhase.won ? max(0, 3000 - time.round() * 5) : 0);

  void reset() {
    x = level.start.x;
    y = level.start.y;
    vx = vy = 0;
    hull = energy = 100;
    time = 0;
    lives = TlConfig.lives;
    carried = null;
    phase = TlPhase.flying;
    bright = true;
    facing = 1;
    aim = 0;
    wallTouches = 0;
    kills = 0;
    plantHp = TlConfig.plantHits;
    escape = 0;
    secretFound = false;
    lit.clear();
    events.clear();
    blasts.clear();
    shots.clear();
    enemyShots.clear();
    cores
      ..clear()
      ..addAll([for (final c in level.cores) TlCore(c)]);
    people
      ..clear()
      ..addAll([for (final p in level.people) TlPerson(p, swims: level.waterAt(p.x, p.y))]);
    foes
      ..clear()
      ..addAll([
        for (final p in level.turrets) TlFoe(TlFoeKind.turret, p.x, p.y),
        for (final p in level.drones) TlFoe(TlFoeKind.drone, p.x, p.y),
        // Ein Schwarm sind drei Tiere.
        for (final p in level.bats)
          for (final (dx, dy) in const [(-14.0, 0.0), (12.0, -10.0), (6.0, 14.0)]) TlFoe(TlFoeKind.bat, p.x + dx, p.y + dy),
      ]);
  }

  /// Was die Winde jetzt greifen könnte.
  TlLoad? get inReach {
    TlLoad? near;
    var best = TlConfig.ropeGrab;
    for (final load in <TlLoad>[
      for (final c in cores)
        if (!c.delivered) c,
      for (final p in people)
        if (p.where == TlWhere.waiting) p,
    ]) {
      final d = _dist(x, y, load.x, load.y);
      if (d <= best) {
        best = d;
        near = load;
      }
    }
    return near;
  }

  /// Greifen oder lösen.
  void winch() {
    if (phase != TlPhase.flying) return;
    if (carried != null) {
      carried = null;
      events.add('release');
      return;
    }
    final near = inReach;
    if (near == null) {
      events.add('nothing');
      return;
    }
    carried = near;
    rope = _dist(x, y, near.x, near.y).clamp(TlConfig.ropeMin, TlConfig.ropeMax);
    events.add('grab');
  }

  void toggleLight() {
    if (level.dark) bright = !bright;
  }

  static double _dist(double ax, double ay, double bx, double by) => sqrt((ax - bx) * (ax - bx) + (ay - by) * (ay - by));

  bool _near(TlPoint p, [double r = TlConfig.towerReach]) => _dist(x, y, p.x, p.y) < r;

  bool get atBase => _near(level.start, 60);

  /// An der Basis, an entzündeten Türmen und an Quellen wird geladen.
  bool get charging => atBase || level.springs.any(_near) || [for (final i in lit) level.towers[i]].any(_near);

  /// Die Motte sitzt ruhig auf dem Boden.
  bool get landed => vy.abs() < 25 && vx.abs() < 30 && level.solidAt(x, y + TlConfig.mothRadius + 2);

  /// Wohin als Nächstes: der nächste Wartende, dann die Anlage, dann die Basis.
  TlPoint get goal {
    TlPoint? best;
    var d = double.infinity;
    for (final p in people) {
      if (p.where != TlWhere.waiting) continue;
      final n = _dist(x, y, p.x, p.y);
      if (n < d) {
        d = n;
        best = (x: p.x, y: p.y);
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
    var power = TlConfig.thrust;
    if (carried != null) power *= TlConfig.loadedThrust;
    if (energy <= 0) power *= TlConfig.emptyThrust;
    final sink = TlConfig.gravity * (1 - mag);
    vx += ix * power * dt;
    vy += (iy * power + sink) * dt;
    final wet = level.waterAt(x, y);
    final damp = exp(-TlConfig.drag * (wet ? 2.5 : 1) * dt);
    vx *= damp;
    vy *= damp;
    x += vx * dt;
    y += vy * dt;
    _collide();
    if (phase != TlPhase.flying) return;
    _waterWait -= dt;
    if (wet) {
      hull -= TlConfig.waterDamage * dt;
      if (_waterWait <= 0) {
        _waterWait = 0.7;
        events.add('wall');
      }
      if (hull <= 0) {
        _crash();
        return;
      }
    }

    tilt += ((ix * 0.45) - tilt) * min(1, dt * 8);
    if (input.aimX.abs() > 0.3) {
      facing = input.aimX > 0 ? 1 : -1;
    } else if (ix.abs() > 0.2) {
      facing = ix > 0 ? 1 : -1;
    }
    final want = input.aimX != 0 || input.aimY != 0
        ? atan2(input.aimY, input.aimX)
        : atan2(vy.abs() > 30 ? vy * 0.3 : 0, facing * max(60.0, vx.abs()));
    var diff = want - aim;
    while (diff > pi) {
      diff -= 2 * pi;
    }
    while (diff < -pi) {
      diff += 2 * pi;
    }
    aim += diff * min(1, dt * 6);

    if (carried != null) rope = (rope + input.reel * TlConfig.ropeSpeed * dt).clamp(TlConfig.ropeMin, TlConfig.ropeMax);
    _weapons(input, dt);
    _loads(dt);
    _people(dt);
    _foes(dt);
    if (phase != TlPhase.flying) return;
    _energy(dt, mag);
    _places();
  }

  void _collide() {
    for (var i = 0; i < 3; i++) {
      final h = level.hit(x, y, TlConfig.mothRadius);
      if (h == null) return;
      x += h.nx * h.depth;
      y += h.ny * h.depth;
      final vn = vx * h.nx + vy * h.ny;
      if (vn >= 0) continue;
      final speed = -vn;
      // Sanftes Aufsetzen: liegen bleiben statt hüpfen.
      final back = speed < TlConfig.softImpact ? 0.0 : TlConfig.bounce;
      vx -= (1 + back) * vn * h.nx;
      vy -= (1 + back) * vn * h.ny;
      if (back == 0 && h.ny < -0.7) vx *= 0.9;
      if (speed > TlConfig.softImpact) {
        wallTouches++;
        events.add(speed > TlConfig.hardImpact ? 'hit' : 'wall');
        _damage((speed - TlConfig.softImpact) * TlConfig.damagePerSpeed * (speed > TlConfig.hardImpact ? 3 : 1));
        if (phase != TlPhase.flying) return;
      }
    }
  }

  void _damage(double amount) {
    hull -= amount;
    if (hull <= 0) _crash();
  }

  void _crash() {
    if (phase != TlPhase.flying) return;
    hull = 0;
    lives--;
    phase = lives > 0 ? TlPhase.crashed : TlPhase.over;
    _wait = TlConfig.respawnAfter;
    carried?.reset();
    carried = null;
    blasts.add((x: x, y: y));
    events.add('crash');
  }

  /// Zurück zur zuletzt entzündeten Laterne oder zur Basis.
  void _respawn() {
    final at = lit.isEmpty || plantDestroyed ? level.start : level.towers[lit.last];
    x = at.x;
    y = at.y;
    vx = vy = 0;
    hull = 100;
    energy = max(energy, 60);
    enemyShots.clear();
    phase = TlPhase.flying;
  }

  void _weapons(TlInput input, double dt) {
    _shotWait -= dt;
    _bombWait -= dt;
    if (input.fire && _shotWait <= 0) {
      _shotWait = TlConfig.shotPause;
      energy -= TlConfig.shotEnergy;
      shots.add(TlShot(x + facing * 18, y + 2, facing * TlConfig.shotSpeed + vx * 0.3, 0, TlConfig.shotLife));
      events.add('shoot');
    }
    if (input.bomb && _bombWait <= 0) {
      _bombWait = TlConfig.bombPause;
      energy -= TlConfig.bombEnergy;
      shots.add(TlShot(x, y + 16, vx * 0.6, max(40, vy), 4, bomb: true));
      events.add('drop');
    }
    for (var i = shots.length - 1; i >= 0; i--) {
      final s = shots[i];
      s.life -= dt;
      if (s.bomb) s.vy += TlConfig.bombGravity * dt;
      s.x += s.vx * dt;
      s.y += s.vy * dt;
      var done = s.life <= 0 || level.solidAt(s.x, s.y);
      final foe = foes.where((f) => f.alive && _dist(s.x, s.y, f.x, f.y) < f.radius + 4).firstOrNull;
      final plant = level.plant;
      final onPlant = plant != null && !plantDestroyed && _dist(s.x, s.y, plant.x, plant.y) < TlConfig.plantRadius + 3;
      done = done || foe != null || onPlant;
      if (!done) continue;
      shots.removeAt(i);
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

  void _foes(double dt) {
    for (final f in foes) {
      if (!f.alive) continue;
      final d = _dist(x, y, f.x, f.y);
      if (f.kind == TlFoeKind.bat) {
        if (d < TlConfig.batWake && level.sees(f.x, f.y, x, y)) f.awake = true;
        if (!f.awake) continue;
        final nx = f.x + (x - f.x) / max(d, 1) * TlConfig.batSpeed * dt, ny = f.y + (y - f.y) / max(d, 1) * TlConfig.batSpeed * dt;
        if (!level.solidAt(nx, f.y)) f.x = nx;
        if (!level.solidAt(f.x, ny)) f.y = ny;
        if (d < TlConfig.mothRadius + f.radius) {
          f.hp = 0;
          blasts.add((x: f.x, y: f.y));
          events.add('hurt');
          _damage(TlConfig.batDamage);
          if (phase != TlPhase.flying) return;
        }
        continue;
      }
      if (f.kind == TlFoeKind.drone) {
        final nx = f.x + f.dir * TlConfig.droneSpeed * dt;
        if (level.solidAt(nx + f.dir * 20, f.y)) {
          f.dir = -f.dir;
        } else {
          f.x = nx;
        }
      }
      final range = f.kind == TlFoeKind.turret ? TlConfig.turretRange : TlConfig.droneRange;
      final seen = d < range && level.sees(f.x, f.y - 6, x, y);
      if (f.warn > 0) {
        f.warn -= dt;
        if (f.warn > 0) continue;
        f.warn = 0;
        f.wait = f.kind == TlFoeKind.turret ? TlConfig.turretPause : TlConfig.dronePause;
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

  /// Gelandet laufen Wartende herbei und steigen ein; am Seil eingeholt, klettern sie an Bord.
  void _people(double dt) {
    for (final p in people) {
      if (p.where != TlWhere.waiting) continue;
      p.walking = false;
      if (identical(p, carried)) {
        if (rope <= TlConfig.ropeMin + 1) {
          carried = null;
          _board(p);
        }
        continue;
      }
      if (p.swims || !landed || (p.x - x).abs() > TlConfig.landReach || (p.y - y).abs() > 30 || !level.sees(p.x, p.y, x, y)) continue;
      if ((p.x - x).abs() <= TlConfig.boardAt) {
        _board(p);
      } else {
        p.walking = true;
        p.x += (x - p.x).sign * TlConfig.personSpeed * dt;
      }
    }
    if (atBase) {
      var any = false;
      for (final p in people) {
        if (p.where == TlWhere.aboard) {
          p.where = TlWhere.safe;
          any = true;
        }
      }
      if (any) events.add('delivered');
    }
  }

  void _board(TlPerson p) {
    p.where = TlWhere.aboard;
    events.add('rescue');
  }

  void _loads(double dt) {
    for (final load in <TlLoad>[...cores.where((c) => !c.delivered), ...people.where((p) => p.where == TlWhere.waiting)]) {
      final held = identical(load, carried);
      // Wartende bleiben stehen oder treiben, solange sie nicht am Seil hängen.
      if (load is TlPerson && !held) {
        final floor = load.swims ? true : level.solidAt(load.x, load.y + load.radius + 2);
        if (floor) {
          load.vx = load.vy = 0;
          continue;
        }
      }
      final dx0 = load.x - x;
      load.vy += TlConfig.coreGravity * dt;
      final damp = exp(-TlConfig.coreDrag * dt);
      load.vx *= damp;
      load.vy *= damp;
      load.x += load.vx * dt;
      load.y += load.vy * dt;
      if (held) {
        final dx = load.x - x, dy = load.y - y;
        final d = sqrt(dx * dx + dy * dy);
        if (d > rope && d > 0) {
          final nx = dx / d, ny = dy / d;
          // Der Überstand verteilt sich nach den Massen: die Last zieht an der Motte.
          const share = TlConfig.coreMass / (1 + TlConfig.coreMass);
          final over = d - rope;
          load.x -= nx * over * (1 - share);
          load.y -= ny * over * (1 - share);
          x += nx * over * share;
          y += ny * over * share;
          final away = (load.vx - vx) * nx + (load.vy - vy) * ny;
          if (away > 0) {
            load.vx -= nx * away * (1 - share);
            load.vy -= ny * away * (1 - share);
            vx += nx * away * share;
            vy += ny * away * share;
          }
          _collide();
          if (phase != TlPhase.flying) return;
        }
        // Pendelt die Last unten durch, ist das zu spüren.
        if (dx0.sign != (load.x - x).sign && (load.vx - vx).abs() > 60 && time - _lastSwing > 0.25) {
          _lastSwing = time;
          events.add('swing');
        }
      }
      final h = level.hit(load.x, load.y, load.radius);
      if (h == null) continue;
      load.x += h.nx * h.depth;
      load.y += h.ny * h.depth;
      final vn = load.vx * h.nx + load.vy * h.ny;
      if (vn >= 0) continue;
      load.vx -= 1.35 * vn * h.nx;
      load.vy -= 1.35 * vn * h.ny;
      load.vx *= 0.96;
      if (load is TlCore && -vn > TlConfig.coreSoftImpact) {
        load.health -= (-vn - TlConfig.coreSoftImpact) * TlConfig.coreDamagePerSpeed;
        events.add('clink');
        if (load.health <= 0) {
          // Zerbrochen: er glüht an seinem Fundort neu auf.
          if (held) carried = null;
          load.reset();
          events.add('broken');
        }
      }
    }
  }

  void _energy(double dt, double mag) {
    final light = level.dark ? (bright ? TlConfig.drainLightBright : TlConfig.drainLightDim) : 0;
    energy -= (TlConfig.drainIdle + TlConfig.drainThrust * mag + light) * dt;
    if (charging) {
      energy += TlConfig.charge * dt;
      hull = min(100, hull + TlConfig.repair * dt);
    }
    energy = energy.clamp(0, 100);
    _lowWait -= dt;
    if (energy < TlConfig.lowEnergy && !charging && _lowWait <= 0) {
      _lowWait = 1.4;
      events.add('low');
    }
  }

  void _places() {
    final c = carried;
    if (c is TlCore) {
      for (var i = 0; i < level.towers.length; i++) {
        final t = level.towers[i];
        if (lit.contains(i) || _dist(c.x, c.y, t.x, t.y) > TlConfig.towerReach) continue;
        c.delivered = true;
        carried = null;
        lit.add(i);
        events.add('lantern');
        break;
      }
    }
    if (!secretFound && level.secrets.any(_near)) {
      secretFound = true;
      events.add('secret');
    }
    if (plantDestroyed && missing == 0 && aboard == 0 && atBase) {
      phase = TlPhase.won;
      events.add('won');
    }
  }
}
