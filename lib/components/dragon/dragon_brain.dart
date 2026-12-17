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

  /// Läuft aus dem Bild (bei Berührung schnell).
  leave,

  /// Gähnt und legt sich hin.
  yawn,

  /// Schläft.
  sleep,

  /// Wacht auf (gähnt, reibt sich das Auge).
  wake,

  /// Hält ein Schild hoch.
  sign,
}

/// Die Bildbögen (je 3 mal 2 Bilder).
enum DragonSheet {
  walk,
  look,
  fire,
  flee,
  yawn,
  sleep,
  pause,
  hopp,
  drink,

  /// Optional: Bogen zum Sitzen (der eingebaute Drache hat keinen und steht dann im Gehbild).
  sit,
}

/// Welches Schild der Drache hochhält.
enum DragonSign { pause, hopp, drink }

/// Reine Logik des Drachen (ohne Flutter-Widgets, damit sie testbar ist): wohin er läuft
/// und was er tut. [step] wird mit der vergangenen Zeit gerufen. Er verlässt den Bildschirm nur
/// kurz und kommt direkt auf der anderen Seite wieder herein. Antippen verscheucht ihn oder
/// weckt ihn auf. Schilder: mittags „Pause“, mehrmals am Tag „Hopp Hopp“, alle 15 Minuten „Trink was“.
class DragonBrain {
  DragonBrain({math.Random? random, this.firstWait = 2, DateTime Function()? now, this.signsEnabled = true})
    : _rng = random ?? math.Random(),
      _now = now ?? DateTime.now {
    waitLeft = firstWait;
    final t = _now();
    _nextHopp = t.add(Duration(minutes: 30 + _rng.nextInt(31)));
    _nextDrink = t.add(const Duration(minutes: 15));
  }

  final math.Random _rng;
  final DateTime Function() _now;

  /// Bogen, die die gewählte Figur hat. Fehlende Bogen schalten Verhalten ab: ohne `fire` kein Feuer,
  /// ohne `yawn` und `sleep` kein Gähnen und Schlafen, ohne Schild-Bogen kein Schild.
  Set<DragonSheet> sheets = {...defaultSheets};

  /// Die Bogen des eingebauten Drachen.
  static const defaultSheets = {
    DragonSheet.walk,
    DragonSheet.look,
    DragonSheet.fire,
    DragonSheet.flee,
    DragonSheet.yawn,
    DragonSheet.sleep,
    DragonSheet.pause,
    DragonSheet.hopp,
    DragonSheet.drink,
  };

  /// Schaut das Gehbild nach links (Drache) oder nach rechts (zum Beispiel eine Gruppe)?
  bool baseFacesLeft = true;

  /// Hüpft beim Gehen leicht auf und ab (für Figuren ohne Gehbilder).
  bool bob = false;

  bool get canFire => sheets.contains(DragonSheet.fire);
  bool get canSleep => sheets.contains(DragonSheet.yawn) && sheets.contains(DragonSheet.sleep);
  final double firstWait;

  /// Schilder ein oder aus.
  bool signsEnabled;

  /// Sichtbare Fläche; [unit] ist ein Fünftel der Höhe des Drachen in Pixel.
  Size area = const Size(400, 800);
  double unit = 14;

  /// Höhe des Drachen auf dem Bildschirm (ohne Schildvergrößerung).
  double get height => unit * 5;

  /// Seitenverhältnis einer Zelle der Bildbögen (Breite durch Höhe).
  double aspect = defaultAspect;
  static const defaultAspect = 300 / 254;

  DragonPhase phase = DragonPhase.away;
  DragonSign? sign;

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
  bool _scared = false;

  late DateTime _nextHopp;
  late DateTime _nextDrink;
  int _pauseDay = 0;

  static const fireDuration = 1.3;
  static const yawnDuration = 2.4;
  static const wakeDuration = 2.0;

  bool get visible => phase != DragonPhase.away;
  bool get walking => phase == DragonPhase.walkIn || phase == DragonPhase.walkTo || phase == DragonPhase.leave;

  /// Mit Schild wird der Drache größer gezeichnet, damit man die Schrift lesen kann.
  double get scale => phase == DragonPhase.sign ? 1.9 : 1;

  /// Wo der Drache gezeichnet wird (bleibt ganz im Bild).
  Rect get drawRect {
    final h = height * scale;
    final w = h * aspect;
    final cx = pos.dx.clamp(math.min(w / 2, area.width / 2), math.max(w / 2, area.width - w / 2)).toDouble();
    final cy = pos.dy.clamp(math.min(h / 2, area.height / 2), math.max(h / 2, area.height - h / 2)).toDouble();
    // Beim Hereinlaufen/Hinauslaufen darf er über den Rand.
    final x = walking ? pos.dx : cx;
    final hop = walking && bob ? math.sin(clock * 14).abs() * unit * 0.6 : 0.0;
    final y = (walking ? pos.dy : cy) - hop;
    return Rect.fromCenter(center: Offset(x, y), width: w, height: h);
  }

  /// Fläche, die auf Berührung reagiert.
  Rect get touchRect => drawRect;

  /// Sheets mit Schrift dürfen nicht gespiegelt werden.
  bool get flips => phase != DragonPhase.sign;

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

  /// Der Nutzer tippt auf den Drachen: Schlafenden wecken, sonst verscheuchen.
  void touch() {
    switch (phase) {
      case DragonPhase.away:
      case DragonPhase.wake:
        return;
      case DragonPhase.sleep:
      case DragonPhase.yawn:
        _go(DragonPhase.wake, wakeDuration);
      case DragonPhase.leave:
        _scared = true;
      case DragonPhase.walkIn:
      case DragonPhase.walkTo:
      case DragonPhase.look:
      case DragonPhase.fire:
      case DragonPhase.sit:
      case DragonPhase.sign:
        _scared = true;
        _leaveTarget();
        _go(DragonPhase.leave);
    }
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

  /// Welches Schild jetzt dran ist (oder keines). Nur zwischen 7 und 21 Uhr.
  DragonSign? _dueSign() {
    if (!signsEnabled) return null;
    final t = _now();
    if (t.hour < 7 || t.hour >= 21) return null;
    final day = t.year * 10000 + t.month * 100 + t.day;
    if (t.hour == 12 && _pauseDay != day && sheets.contains(DragonSheet.pause)) return DragonSign.pause;
    if (!t.isBefore(_nextHopp) && sheets.contains(DragonSheet.hopp)) return DragonSign.hopp;
    if (!t.isBefore(_nextDrink) && sheets.contains(DragonSheet.drink)) return DragonSign.drink;
    return null;
  }

  bool _trySign() {
    final s = _dueSign();
    if (s == null) return false;
    final t = _now();
    switch (s) {
      case DragonSign.pause:
        _pauseDay = t.year * 10000 + t.month * 100 + t.day;
      case DragonSign.hopp:
        _nextHopp = t.add(Duration(minutes: 90 + _rng.nextInt(61)));
      case DragonSign.drink:
        _nextDrink = t.add(const Duration(minutes: 15));
    }
    sign = s;
    _go(DragonPhase.sign, s == DragonSign.pause ? 15 : 10);
    return true;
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
        if (phaseLeft <= 0 && !_trySign()) {
          final r = _rng.nextDouble();
          if (r < 0.45 && canFire) {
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
        if (phaseLeft <= 0 && !_trySign()) _go(DragonPhase.sit, _rand(1, 2.5));
      case DragonPhase.sit:
        phaseLeft -= dt;
        if (phaseLeft <= 0 && !_trySign()) {
          final r = _rng.nextDouble();
          if (r < 0.12 && canSleep) {
            _go(DragonPhase.yawn, yawnDuration);
          } else if (r < 0.55) {
            _leaveTarget();
            _go(DragonPhase.leave);
          } else {
            _pickTarget();
            _go(DragonPhase.walkTo);
          }
        }
      case DragonPhase.yawn:
        phaseLeft -= dt;
        if (phaseLeft <= 0) _go(DragonPhase.sleep, _rand(25, 60));
      case DragonPhase.sleep:
        phaseLeft -= dt;
        if (phaseLeft <= 0) _go(DragonPhase.wake, wakeDuration);
      case DragonPhase.wake:
        phaseLeft -= dt;
        if (phaseLeft <= 0) _go(DragonPhase.sit, 1);
      case DragonPhase.sign:
        phaseLeft -= dt;
        if (phaseLeft <= 0) {
          sign = null;
          _go(DragonPhase.sit, 1.5);
        }
      case DragonPhase.leave:
        _moveTo(target, height * (_scared ? 5.5 : 2.2), dt);
        if ((target - pos).distance < 2) {
          _go(DragonPhase.away);
          waitLeft = _scared ? _rand(8, 15) : _rand(1.2, 2.8);
          _scared = false;
          pos = const Offset(-1000, -1000);
        }
    }
  }

  void _after() {
    // Angekommen: manchmal erst noch ein Stück weiter, sonst Schild oder den Nutzer anschauen.
    if (_trySign()) return;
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

  static const _lookSeq = [1, 2, 4, 3, 4, 2, 5, 5, 4, 3, 2, 5];
  static const _yawnSeq = [5, 0, 1, 2, 3, 0];
  static const _wakeSeq = [1, 2, 3, 4, 5, 5];
  static const _sleepSeq = [0, 1, 2, 5, 3, 4, 3, 4, 5, 2];

  /// Welches Bild aus welchem Bogen gezeichnet wird.
  ({DragonSheet sheet, int frame}) get frame {
    final elapsed = phaseTotal - phaseLeft;
    switch (phase) {
      case DragonPhase.fire:
        final t = (elapsed / phaseTotal).clamp(0.0, 0.999);
        return (sheet: DragonSheet.fire, frame: (t * 6).floor());
      case DragonPhase.look:
        if (!sheets.contains(DragonSheet.look)) return (sheet: DragonSheet.walk, frame: 0);
        return (sheet: DragonSheet.look, frame: _lookSeq[(elapsed / 0.4).floor() % _lookSeq.length]);
      case DragonPhase.yawn:
        return (sheet: DragonSheet.yawn, frame: _yawnSeq[(elapsed / 0.4).floor().clamp(0, _yawnSeq.length - 1)]);
      case DragonPhase.wake:
        return (sheet: DragonSheet.yawn, frame: _wakeSeq[(elapsed / 0.33).floor().clamp(0, _wakeSeq.length - 1)]);
      case DragonPhase.sleep:
        return (sheet: DragonSheet.sleep, frame: _sleepSeq[(clock / 0.7).floor() % _sleepSeq.length]);
      case DragonPhase.sign:
        final sheet = switch (sign) {
          DragonSign.pause => DragonSheet.pause,
          DragonSign.hopp => DragonSheet.hopp,
          _ => DragonSheet.drink,
        };
        return (sheet: sheet, frame: (clock / 0.5).floor() % 6);
      case DragonPhase.sit:
        if (sheets.contains(DragonSheet.sit)) return (sheet: DragonSheet.sit, frame: (clock / 0.9).floor() % 6);
        return (sheet: DragonSheet.walk, frame: 0);
      case DragonPhase.away:
        return (sheet: DragonSheet.walk, frame: 0);
      case DragonPhase.leave:
        if (_scared && sheets.contains(DragonSheet.flee)) return (sheet: DragonSheet.flee, frame: (clock * 10).floor() % 6);
        if (_scared) return (sheet: DragonSheet.walk, frame: (clock * 12).floor() % 6);
        return (sheet: DragonSheet.walk, frame: (clock * 7).floor() % 6);
      case DragonPhase.walkIn:
      case DragonPhase.walkTo:
        return (sheet: DragonSheet.walk, frame: (clock * 7).floor() % 6);
    }
  }
}
