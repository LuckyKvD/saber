import 'dart:math' as math;
import 'dart:ui';

/// Was der kleine Drache gerade tut.
enum DragonPhase {
  /// Nicht zu sehen, wartet auf seinen nächsten Auftritt.
  away,

  /// Läuft vom Rand ins Bild.
  walkIn,

  /// Läuft zu einem Ziel auf dem Bildschirm.
  walkTo,

  /// Schaut den Nutzer an (frontal), streckt ab und zu die Zunge raus.
  look,

  /// Speit Feuer.
  fire,

  /// Sitzt kurz.
  sit,

  /// Rennt zum Rand und verschwindet.
  leave,
}

/// Ein Feuerfunke.
class DragonSpark {
  DragonSpark(this.pos, this.vel, this.life) : maxLife = life;
  Offset pos;
  Offset vel;
  double life;
  final double maxLife;
}

/// Reine Logik des Drachen (ohne Flutter-Widgets, damit sie testbar ist): wohin er läuft,
/// was er tut und wie sich der Körper schlängelt. [step] wird mit der vergangenen Zeit gerufen.
class DragonBrain {
  DragonBrain({math.Random? random, this.firstWait = 2}) : _rng = random ?? math.Random() {
    waitLeft = firstWait;
  }

  final math.Random _rng;
  final double firstWait;

  /// Sichtbare Fläche und Größe des Drachen (Kopfdurchmesser in Pixel).
  Size area = const Size(400, 800);
  double unit = 22;

  DragonPhase phase = DragonPhase.away;
  Offset head = const Offset(-100, -100);
  Offset target = Offset.zero;
  double facing = 1; // -1 links, 1 rechts
  double phaseLeft = 0;
  double waitLeft = 0;
  double clock = 0;
  bool tongue = false;
  final List<Offset> trail = [];
  final List<DragonSpark> sparks = [];

  static const segments = 9;

  bool get visible => phase != DragonPhase.away;

  /// Sofort auftreten lassen (wenn er gerade weg ist).
  void summon() {
    if (phase == DragonPhase.away) waitLeft = 0;
  }

  /// Schaut den Nutzer direkt an (Kopf von vorn).
  bool get frontal => phase == DragonPhase.look;

  bool get walking => phase == DragonPhase.walkIn || phase == DragonPhase.walkTo || phase == DragonPhase.leave;

  double _rand(double a, double b) => a + _rng.nextDouble() * (b - a);

  void _go(DragonPhase p, [double duration = 0]) {
    phase = p;
    phaseLeft = duration;
  }

  void _pickTarget() {
    final m = unit * 2;
    target = Offset(_rand(m, math.max(m + 1, area.width - m)), _rand(m * 1.5, math.max(m * 1.5 + 1, area.height - m * 2)));
  }

  void _spawn() {
    final fromLeft = _rng.nextBool();
    facing = fromLeft ? 1 : -1;
    head = Offset(fromLeft ? -unit * 2 : area.width + unit * 2, _rand(area.height * 0.15, area.height * 0.85));
    trail
      ..clear()
      ..add(head);
    _pickTarget();
    _go(DragonPhase.walkIn);
  }

  void _moveTo(Offset to, double speed, double dt) {
    final d = to - head;
    final dist = d.distance;
    if (dist < 0.001) return;
    final stepLen = math.min(dist, speed * dt);
    final dir = d / dist;
    head += dir * stepLen;
    if (dir.dx.abs() > 0.2) facing = dir.dx > 0 ? 1 : -1;
    if (trail.isEmpty || (trail.last - head).distance > 1.5) {
      trail.add(head);
      if (trail.length > 600) trail.removeRange(0, trail.length - 600);
    }
  }

  /// Vorwärts um [dt] Sekunden.
  void step(double dt) {
    clock += dt;
    // Funken
    for (final s in sparks) {
      s.pos += s.vel * dt;
      s.vel = Offset(s.vel.dx * 0.96, s.vel.dy * 0.96 - 18 * dt);
      s.life -= dt;
    }
    sparks.removeWhere((s) => s.life <= 0);

    switch (phase) {
      case DragonPhase.away:
        waitLeft -= dt;
        if (waitLeft <= 0) _spawn();
      case DragonPhase.walkIn:
        _moveTo(target, unit * 7, dt);
        if ((target - head).distance < 2) _after();
      case DragonPhase.walkTo:
        _moveTo(target, unit * 7, dt);
        if ((target - head).distance < 2) _after();
      case DragonPhase.look:
        phaseLeft -= dt;
        tongue = (clock * 1.6) % 1.0 > 0.55;
        if (phaseLeft <= 0) {
          tongue = false;
          // Nach dem Anschauen: meist Feuer, sonst hinsetzen oder weiterlaufen.
          final r = _rng.nextDouble();
          if (r < 0.5) {
            _go(DragonPhase.fire, 1.3);
          } else if (r < 0.8) {
            _go(DragonPhase.sit, _rand(2, 4));
          } else {
            _pickTarget();
            _go(DragonPhase.walkTo);
          }
        }
      case DragonPhase.fire:
        phaseLeft -= dt;
        _emitFire(dt);
        if (phaseLeft <= 0) _go(DragonPhase.sit, _rand(1.5, 3));
      case DragonPhase.sit:
        phaseLeft -= dt;
        tongue = false;
        if (phaseLeft <= 0) {
          if (_rng.nextDouble() < 0.55) {
            _leaveTarget();
            _go(DragonPhase.leave);
          } else {
            _pickTarget();
            _go(DragonPhase.walkTo);
          }
        }
      case DragonPhase.leave:
        _moveTo(target, unit * 14, dt);
        if ((target - head).distance < 2) {
          _go(DragonPhase.away);
          waitLeft = _rand(15, 50);
          trail.clear();
          sparks.clear();
          head = const Offset(-100, -100);
        }
    }
  }

  void _after() {
    // Angekommen: den Nutzer anschauen, manchmal erst noch ein Stück weiterlaufen.
    if (phase == DragonPhase.walkTo && _rng.nextDouble() < 0.25) {
      _pickTarget();
      return;
    }
    _go(DragonPhase.look, _rand(2.5, 4));
  }

  void _leaveTarget() {
    final toRight = head.dx > area.width / 2;
    target = Offset(toRight ? area.width + unit * 3 : -unit * 3, head.dy);
  }

  void _emitFire(double dt) {
    final mouth = head + Offset(facing * unit * 0.9, unit * 0.1);
    final n = (dt * 60).round().clamp(1, 4);
    for (var i = 0; i < n; i++) {
      final speed = unit * _rand(3.5, 6);
      sparks.add(DragonSpark(mouth, Offset(facing * speed, _rand(-unit * 0.8, unit * 0.4)), _rand(0.35, 0.7)));
    }
  }

  /// Mittelpunkte der Körperglieder, vom Kopf zum Schwanz, mit seitlichem Wellenschlag.
  /// Das erste Glied ist der Kopf selbst.
  List<Offset> bodyPoints() {
    final out = <Offset>[head];
    if (trail.length < 2) {
      for (var i = 1; i <= segments; i++) {
        out.add(head - Offset(facing * unit * 0.8 * i, 0));
      }
      return out;
    }
    final gap = unit * 0.85;
    var need = gap;
    var acc = 0.0;
    var idx = trail.length - 1;
    var prev = trail[idx];
    var guard = 0;
    while (out.length <= segments && guard++ < 5000) {
      if (idx <= 0) {
        // Spur zu kurz: Rest gerade hinter dem letzten Punkt anhängen.
        out.add(Offset(prev.dx - facing * gap, prev.dy));
        prev = out.last;
        continue;
      }
      final next = trail[idx - 1];
      final seg = (next - prev).distance;
      if (acc + seg >= need) {
        final t = seg == 0 ? 0.0 : (need - acc) / seg;
        final p = Offset.lerp(prev, next, t)!;
        final k = out.length;
        // Wellenschlag: nur beim Laufen, zum Schwanz hin stärker.
        final wave = walking ? math.sin(clock * 7 - k * 0.9) * unit * 0.22 * (k / segments + 0.3) : 0.0;
        final dir = next - prev;
        final len = dir.distance;
        final normal = len == 0 ? Offset.zero : Offset(-dir.dy / len, dir.dx / len);
        out.add(p + normal * wave);
        prev = p;
        acc = 0;
        need = gap;
      } else {
        acc += seg;
        prev = next;
        idx--;
      }
    }
    return out;
  }
}
