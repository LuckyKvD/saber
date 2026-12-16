import 'dart:math' as math;
import 'dart:ui';

/// Was der kleine Drache gerade tut.
enum DragonPhase {
  /// Nicht zu sehen, ist nur kurz aus dem Bild.
  away,

  /// Läuft vom Rand ins Bild.
  walkIn,

  /// Läuft zu einem Ziel auf dem Bildschirm.
  walkTo,

  /// Schaut den Nutzer an (blinzelt, streckt die Zunge raus).
  look,

  /// Speit Feuer.
  fire,

  /// Steht kurz still.
  sit,

  /// Läuft aus dem Bild.
  leave,
}

/// Reine Logik des Drachen (ohne Flutter-Widgets, damit sie testbar ist): wohin er läuft
/// und was er tut. [step] wird mit der vergangenen Zeit gerufen. Er verlässt den Bildschirm nur
/// kurz und kommt direkt auf der anderen Seite wieder herein.
class DragonBrain {
  DragonBrain({math.Random? random, this.firstWait = 2}) : _rng = random ?? math.Random() {
    waitLeft = firstWait;
  }

  final math.Random _rng;
  final double firstWait;

  /// Sichtbare Fläche; [unit] ist ein Fünftel der Höhe des Drachen in Pixel.
  Size area = const Size(400, 800);
  double unit = 14;

  /// Höhe des Drachen auf dem Bildschirm.
  double get height => unit * 5;

  DragonPhase phase = DragonPhase.away;

  /// Mittelpunkt des Drachen.
  Offset pos = const Offset(-1000, -1000);
  Offset target = Offset.zero;

  /// -1 schaut nach links, 1 nach rechts.
  double facing = 1;
  double phaseLeft = 0;
  double phaseTotal = 1;
  double waitLeft = 0;
  double clock = 0;
  double _exitSide = 0;

  static const fireDuration = 1.3;

  bool get visible => phase != DragonPhase.away;
  bool get walking => phase == DragonPhase.walkIn || phase == DragonPhase.walkTo || phase == DragonPhase.leave;

  double _rand(double a, double b) => a + _rng.nextDouble() * (b - a);

  void _go(DragonPhase p, [double duration = 0]) {
    phase = p;
    phaseLeft = duration;
    phaseTotal = duration <= 0 ? 1 : duration;
  }

  /// Sofort auftreten lassen (wenn er gerade weg ist).
  void summon() {
    if (phase == DragonPhase.away) waitLeft = 0;
  }

  void _pickTarget() {
    final mx = height * 0.7;
    final my = height * 0.6;
    target = Offset(
      _rand(mx, math.max(mx + 1, area.width - mx)),
      _rand(my, math.max(my + 1, area.height - my)),
    );
  }

  void _spawn() {
    // Kommt auf der Seite herein, die dem letzten Abgang gegenüberliegt.
    final fromLeft = _exitSide == 0 ? _rng.nextBool() : _exitSide > 0;
    facing = fromLeft ? 1 : -1;
    pos = Offset(fromLeft ? -height * 0.8 : area.width + height * 0.8, _rand(height, math.max(height + 1, area.height - height)));
    _pickTarget();
    _go(DragonPhase.walkIn);
  }

  void _moveTo(Offset to, double speed, double dt) {
    final d = to - pos;
    final dist = d.distance;
    if (dist < 0.001) return;
    final stepLen = math.min(dist, speed * dt);
    final dir = d / dist;
    pos += dir * stepLen;
    if (dir.dx.abs() > 0.2) facing = dir.dx > 0 ? 1 : -1;
  }

  /// Vorwärts um [dt] Sekunden.
  void step(double dt) {
    clock += dt;
    switch (phase) {
      case DragonPhase.away:
        waitLeft -= dt;
        if (waitLeft <= 0) _spawn();
      case DragonPhase.walkIn:
      case DragonPhase.walkTo:
        _moveTo(target, height * 1.1, dt);
        if ((target - pos).distance < 2) _after();
      case DragonPhase.look:
        phaseLeft -= dt;
        if (phaseLeft <= 0) {
          final r = _rng.nextDouble();
          if (r < 0.45) {
            _go(DragonPhase.fire, fireDuration);
          } else if (r < 0.7) {
            _go(DragonPhase.sit, _rand(1.5, 3));
          } else {
            _pickTarget();
            _go(DragonPhase.walkTo);
          }
        }
      case DragonPhase.fire:
        phaseLeft -= dt;
        if (phaseLeft <= 0) _go(DragonPhase.sit, _rand(1, 2.5));
      case DragonPhase.sit:
        phaseLeft -= dt;
        if (phaseLeft <= 0) {
          if (_rng.nextDouble() < 0.5) {
            _leaveTarget();
            _go(DragonPhase.leave);
          } else {
            _pickTarget();
            _go(DragonPhase.walkTo);
          }
        }
      case DragonPhase.leave:
        _moveTo(target, height * 2.2, dt);
        if ((target - pos).distance < 2) {
          _go(DragonPhase.away);
          waitLeft = _rand(1.2, 2.8);
          pos = const Offset(-1000, -1000);
        }
    }
  }

  void _after() {
    // Angekommen: manchmal erst noch ein Stück weiter, sonst den Nutzer anschauen.
    if (phase == DragonPhase.walkTo && _rng.nextDouble() < 0.25) {
      _pickTarget();
      return;
    }
    _go(DragonPhase.look, _rand(2.5, 4));
  }

  void _leaveTarget() {
    final toRight = pos.dx > area.width / 2;
    _exitSide = toRight ? 1 : -1;
    target = Offset(toRight ? area.width + height * 0.9 : -height * 0.9, pos.dy);
  }

  /// Welches Bild aus welchem Bogen gezeichnet wird.
  ({DragonSheet sheet, int frame}) get frame {
    switch (phase) {
      case DragonPhase.fire:
        final t = ((phaseTotal - phaseLeft) / phaseTotal).clamp(0.0, 0.999);
        return (sheet: DragonSheet.fire, frame: (t * 6).floor());
      case DragonPhase.look:
        // blickt an: ruhig, blinzelt, am Ende Zunge
        const seq = [1, 2, 4, 3, 4, 2, 5, 5, 4, 3, 2, 5];
        final elapsed = phaseTotal - phaseLeft;
        return (sheet: DragonSheet.look, frame: seq[(elapsed / 0.4).floor() % seq.length]);
      case DragonPhase.sit:
        return (sheet: DragonSheet.walk, frame: 0);
      case DragonPhase.away:
        return (sheet: DragonSheet.walk, frame: 0);
      case DragonPhase.walkIn:
      case DragonPhase.walkTo:
      case DragonPhase.leave:
        return (sheet: DragonSheet.walk, frame: (clock * 7).floor() % 6);
    }
  }
}

/// Die drei Bildbögen (je 3 mal 2 Bilder).
enum DragonSheet { walk, look, fire }
