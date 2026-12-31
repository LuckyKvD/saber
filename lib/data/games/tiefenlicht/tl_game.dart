import 'dart:math';

import 'package:saber/data/games/tiefenlicht/tl_config.dart';
import 'package:saber/data/games/tiefenlicht/tl_level.dart';

/// Eingaben eines Augenblicks; die Sticks wirken stufenlos.
class TlInput {
  double x = 0, y = 0;

  /// Richtung des Scheinwerfers; (0, 0) = folgt dem Flug.
  double aimX = 0, aimY = 0;

  /// -1 Seil einholen, +1 ablassen.
  double reel = 0;
}

class TlCore {
  TlCore(this.home) : x = home.x, y = home.y;
  final TlPoint home;
  double x, y, vx = 0, vy = 0;

  /// 1 = unversehrt.
  double health = 1;
  bool delivered = false;

  void reset() {
    x = home.x;
    y = home.y;
    vx = vy = 0;
    health = 1;
  }
}

enum TlPhase { flying, crashed, won }

/// Der Spielkern ohne Oberfläche.
class TlGame {
  TlGame(this.level) : cores = [for (final c in level.cores) TlCore(c)] {
    reset();
  }

  final TlLevel level;
  final List<TlCore> cores;

  double x = 0, y = 0, vx = 0, vy = 0;
  double hull = 100, energy = 100;
  double time = 0;

  /// Blickrichtung des Scheinwerfers (Bogenmaß).
  double aim = 0;
  double tilt = 0, thrustNow = 0;
  bool bright = true;
  TlCore? carried;
  double rope = TlConfig.ropeGrab;
  var phase = TlPhase.flying;
  double _wait = 0, _lastSwing = 0, _lowWait = 0;
  int wallTouches = 0;
  bool secretFound = false;
  final lit = <int>{};

  /// Seit der letzten Abfrage geschehen: für Rüttler und Funken.
  final events = <String>[];

  List<String> takeEvents() {
    final out = [...events];
    events.clear();
    return out;
  }

  bool get allLit => lit.length == level.towers.length;
  int get score => lit.length * 1000 + (secretFound ? 500 : 0) + (phase == TlPhase.won ? max(0, 3000 - time.round() * 5) : 0);

  void reset() {
    x = level.start.x;
    y = level.start.y;
    vx = vy = 0;
    hull = energy = 100;
    time = 0;
    carried = null;
    phase = TlPhase.flying;
    bright = true;
    wallTouches = 0;
    secretFound = false;
    lit.clear();
    events.clear();
    for (final c in cores) {
      c
        ..reset()
        ..delivered = false;
    }
  }

  /// Greifen oder lösen.
  void winch() {
    if (phase != TlPhase.flying) return;
    if (carried != null) {
      carried = null;
      events.add('release');
      return;
    }
    TlCore? near;
    var best = TlConfig.ropeGrab;
    for (final c in cores) {
      if (c.delivered) continue;
      final d = _dist(x, y, c.x, c.y);
      if (d <= best) {
        best = d;
        near = c;
      }
    }
    if (near == null) return;
    carried = near;
    rope = best.clamp(TlConfig.ropeMin, TlConfig.ropeMax);
    events.add('grab');
  }

  void toggleLight() => bright = !bright;

  static double _dist(double ax, double ay, double bx, double by) => sqrt((ax - bx) * (ax - bx) + (ay - by) * (ay - by));

  bool _near(TlPoint p, [double r = TlConfig.towerReach]) => _dist(x, y, p.x, p.y) < r;

  /// An Start, entzündeten Türmen und Quellen wird geladen.
  bool get charging =>
      _near(level.start) || level.springs.any(_near) || [for (final i in lit) level.towers[i]].any(_near);

  void step(TlInput input) {
    const dt = TlConfig.step;
    if (phase == TlPhase.won) return;
    if (phase == TlPhase.crashed) {
      _wait -= dt;
      if (_wait <= 0) _respawn();
      return;
    }
    time += dt;

    var ix = input.x, iy = input.y;
    final mag = min(1.0, sqrt(ix * ix + iy * iy));
    if (mag > 0) {
      final len = sqrt(ix * ix + iy * iy);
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
    final damp = exp(-TlConfig.drag * dt);
    vx *= damp;
    vy *= damp;
    x += vx * dt;
    y += vy * dt;
    _collide();
    if (phase != TlPhase.flying) return;

    tilt += ((ix * 0.45) - tilt) * min(1, dt * 8);
    if (input.aimX != 0 || input.aimY != 0) {
      aim = atan2(input.aimY, input.aimX);
    } else if (vx.abs() + vy.abs() > 30) {
      final want = atan2(vy * 0.5, vx);
      var diff = want - aim;
      while (diff > pi) {
        diff -= 2 * pi;
      }
      while (diff < -pi) {
        diff += 2 * pi;
      }
      aim += diff * min(1, dt * 5);
    }

    if (carried != null) rope = (rope + input.reel * TlConfig.ropeSpeed * dt).clamp(TlConfig.ropeMin, TlConfig.ropeMax);
    _cores(dt);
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
        hull -= (speed - TlConfig.softImpact) * TlConfig.damagePerSpeed * (speed > TlConfig.hardImpact ? 3 : 1);
        events.add(speed > TlConfig.hardImpact ? 'hit' : 'wall');
        if (hull <= 0) _crash();
      }
    }
  }

  void _crash() {
    hull = 0;
    phase = TlPhase.crashed;
    _wait = TlConfig.respawnAfter;
    carried?.reset();
    carried = null;
    events.add('crash');
  }

  /// Zurück zur zuletzt entzündeten Laterne oder zum Start.
  void _respawn() {
    final at = lit.isEmpty ? level.start : level.towers[lit.last];
    x = at.x;
    y = at.y;
    vx = vy = 0;
    hull = 100;
    energy = max(energy, 60);
    phase = TlPhase.flying;
  }

  void _cores(double dt) {
    for (final c in cores) {
      if (c.delivered) continue;
      final held = identical(c, carried);
      final dx0 = c.x - x;
      c.vy += TlConfig.coreGravity * dt;
      final damp = exp(-TlConfig.coreDrag * dt);
      c.vx *= damp;
      c.vy *= damp;
      c.x += c.vx * dt;
      c.y += c.vy * dt;
      if (held) {
        final dx = c.x - x, dy = c.y - y;
        final d = sqrt(dx * dx + dy * dy);
        if (d > rope && d > 0) {
          final nx = dx / d, ny = dy / d;
          // Der Überstand verteilt sich nach den Massen: die Last zieht an der Motte.
          const share = TlConfig.coreMass / (1 + TlConfig.coreMass);
          final over = d - rope;
          c.x -= nx * over * (1 - share);
          c.y -= ny * over * (1 - share);
          x += nx * over * share;
          y += ny * over * share;
          final away = (c.vx - vx) * nx + (c.vy - vy) * ny;
          if (away > 0) {
            c.vx -= nx * away * (1 - share);
            c.vy -= ny * away * (1 - share);
            vx += nx * away * share;
            vy += ny * away * share;
          }
          _collide();
        }
        // Pendelt die Last unten durch, ist das zu spüren.
        if (dx0.sign != (c.x - x).sign && (c.vx - vx).abs() > 60 && time - _lastSwing > 0.25) {
          _lastSwing = time;
          events.add('swing');
        }
      }
      final h = level.hit(c.x, c.y, TlConfig.coreRadius);
      if (h == null) continue;
      c.x += h.nx * h.depth;
      c.y += h.ny * h.depth;
      final vn = c.vx * h.nx + c.vy * h.ny;
      if (vn >= 0) continue;
      c.vx -= 1.35 * vn * h.nx;
      c.vy -= 1.35 * vn * h.ny;
      c.vx *= 0.96;
      if (-vn > TlConfig.coreSoftImpact) {
        c.health -= (-vn - TlConfig.coreSoftImpact) * TlConfig.coreDamagePerSpeed;
        events.add('clink');
        if (c.health <= 0) {
          // Zerbrochen: er glüht an seinem Fundort neu auf.
          if (held) carried = null;
          c.reset();
          events.add('broken');
        }
      }
    }
  }

  void _energy(double dt, double mag) {
    energy -= (TlConfig.drainIdle + TlConfig.drainThrust * mag + (bright ? TlConfig.drainLightBright : TlConfig.drainLightDim)) * dt;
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
    if (c != null) {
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
    if (allLit && _near(level.exit, 40)) {
      phase = TlPhase.won;
      events.add('won');
    }
  }
}
