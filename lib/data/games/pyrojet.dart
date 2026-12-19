import 'dart:math';

/// Spielkern von Pyrojet: ein Seitwärts-Flugspiel mit Zwangs-Scrolling.
/// Rein in Dart, ohne Oberfläche; die Zeit kommt als [step] von außen, damit Tests deterministisch laufen.
class PyConst {
  PyConst._();

  /// Virtuelle Bildgröße (Pixel).
  static const double w = 320;
  static const double h = 200;

  /// Obere Leiste für die Anzeige; das Spielfeld beginnt darunter.
  static const double hud = 16;

  /// Breite einer Geländespalte.
  static const int col = 4;

  /// Spalten je Abschnitt und Zahl der Abschnitte.
  static const int sectionCols = 360;
  static const int sections = 6;

  static const double scrollSpeed = 32;
  static const double shipSpeed = 70;
  static const double shipW = 12;
  static const double shipH = 6;
  static const double laserSpeed = 190;
  static const double gravity = 130;
  static const int maxBombs = 2;
  static const int extraLifeEvery = 10000;
}

enum PyTargetKind { rocket, fuel, secret, base }

class PyTarget {
  PyTarget(this.kind, this.x, this.bonus);

  final PyTargetKind kind;

  /// Weltposition (linke Kante).
  final double x;

  /// Nur für Geheimbasen: 100, 200 oder 300 Punkte.
  final int bonus;
  bool alive = true;

  double get width => kind == PyTargetKind.base ? 24 : 10;
  double get height => kind == PyTargetKind.base ? 22 : 12;
}

class PyShot {
  PyShot(this.x, this.y);
  double x;
  double y;
}

class PyBomb {
  PyBomb(this.x, this.y, this.vx);
  double x;
  double y;
  double vx;
  double vy = 0;
}

class PyBang {
  PyBang(this.x, this.y, {this.big = false});
  final double x;
  final double y;
  final bool big;
  double age = 0;
}

/// Eingaben eines Zeitschritts. Beim klassischen Modus löst [fire] auch die Bombe aus.
class PyInput {
  bool up = false;
  bool down = false;
  bool left = false;
  bool right = false;
  bool fire = false;
  bool bomb = false;
}

enum PyPhase { ready, playing, dying, over }

class PyGame {
  PyGame({int seed = 7, this.classic = true}) : _seed = seed {
    _build();
    reset();
  }

  final int _seed;

  /// Klassisch: eine Taste feuert Laser und wirft eine Bombe. Sonst getrennte Tasten.
  bool classic;

  late final List<int> _floor;
  late final List<int> _ceil;
  late final List<PyTarget> _targets;

  int get totalCols => PyConst.sectionCols * PyConst.sections;
  double get levelLength => totalCols * PyConst.col.toDouble();

  // Zustand
  PyPhase phase = PyPhase.ready;
  double scroll = 0;
  int round = 0;
  double shipX = 60;
  double shipY = 100;
  double fuel = 100;
  int lives = 3;
  int score = 0;
  int best = 0;
  int bestSection = 0;
  int basesDown = 0;
  double _dyingFor = 0;
  double _checkpoint = 0;
  bool _fireHeld = false;
  bool _bombHeld = false;
  double _extraNext = PyConst.extraLifeEvery.toDouble();
  final List<PyShot> shots = [];
  final List<PyBomb> bombs = [];
  final List<PyBang> bangs = [];

  /// Ereignisse seit dem letzten Abholen (für Töne): shoot, bomb, bang, fuel, extra, die, over.
  final List<String> events = [];

  /// 0-basierter Abschnitt an der aktuellen Bildschirmmitte.
  int get section => ((scroll + shipX) / PyConst.col ~/ PyConst.sectionCols).clamp(0, PyConst.sections - 1).toInt();

  /// Treibstoffverbrauch je Sekunde; mit jeder Runde etwas höher.
  double get burn => 2.6 + 0.5 * round;

  void reset() {
    phase = PyPhase.ready;
    scroll = 0;
    round = 0;
    lives = 3;
    score = 0;
    bestSection = 0;
    basesDown = 0;
    _extraNext = PyConst.extraLifeEvery.toDouble();
    _checkpoint = 0;
    _respawn();
    for (final t in _targets) {
      t.alive = true;
    }
  }

  void start() {
    if (phase == PyPhase.ready) phase = PyPhase.playing;
  }

  void _respawn() {
    shots.clear();
    bombs.clear();
    bangs.clear();
    fuel = 100;
    shipX = 60;
    shipY = 90;
    _dyingFor = 0;
    _fireHeld = false;
    _bombHeld = false;
  }

  // ---- Gelände ----

  /// Höhe des Bodens in Pixeln, gemessen vom unteren Bildrand.
  int floorAt(int c) => _floor[((c % totalCols) + totalCols) % totalCols];

  /// Höhe der Decke in Pixeln, gemessen vom oberen Rand des Spielfelds (0 = keine Decke).
  int ceilAt(int c) => _ceil[((c % totalCols) + totalCols) % totalCols];

  double groundY(int c) => PyConst.h - floorAt(c).toDouble();
  double ceilingY(int c) => PyConst.hud + ceilAt(c).toDouble();

  List<PyTarget> get targets => _targets;

  void _build() {
    final r = Random(_seed);
    final n = totalCols;
    _floor = List<int>.filled(n, 0);
    _ceil = List<int>.filled(n, 0);
    for (var c = 0; c < n; c++) {
      final s = c ~/ PyConst.sectionCols;
      final t = (c % PyConst.sectionCols) / PyConst.sectionCols;
      final x = c.toDouble();
      double f;
      double d = 0;
      switch (s) {
        case 0: // Gebirge
          f = 22 + 16 * sin(x / 19) + 11 * sin(x / 7.3);
        case 1: // Höhle, Decke senkt sich
          f = 20 + 10 * sin(x / 15) + 6 * sin(x / 5.1);
          d = 10 + 40 * sin(t * pi) + 6 * sin(x / 9);
        case 2: // Meteoritenfeld, offener Himmel
          f = 18 + 9 * sin(x / 21) + 5 * sin(x / 6.2);
        case 3: // Stadt: Türme
          final block = (c ~/ 9);
          final seedH = Random(_seed + block * 31).nextInt(46);
          f = 14 + seedH.toDouble();
        case 4: // Labyrinth
          f = 30 + 22 * sin(x / 11) + 8 * sin(x / 4.3);
          d = 36 + 22 * sin(x / 13 + 1.7) + 6 * sin(x / 5.5);
        default: // Basis
          f = 24 + 8 * sin(x / 17) + (t > 0.8 ? 0 : 10 * sin(x / 6));
          d = t < 0.7 ? 14 + 18 * sin(t * pi / 0.7) : 0;
      }
      _floor[c] = f.round().clamp(8, 90);
      _ceil[c] = d.round().clamp(0, 80);
      // Mindestens 64 Pixel Flugraum, sonst kommt kein Schiff durch.
      final room = (PyConst.h - PyConst.hud).toInt() - _floor[c] - _ceil[c];
      if (room < 64) _ceil[c] = max(0, _ceil[c] - (64 - room));
    }
    _targets = [];
    for (var s = 0; s < PyConst.sections; s++) {
      final base = s * PyConst.sectionCols;
      var c = base + 26;
      while (c < base + PyConst.sectionCols - 12) {
        final roll = r.nextInt(10);
        final kind = roll < 4 ? PyTargetKind.fuel : (roll < 8 ? PyTargetKind.rocket : PyTargetKind.secret);
        // Nur auf ebenem Boden, sonst steht das Ziel in der Luft.
        final fl = floorAt(c);
        if ((floorAt(c + 2) - fl).abs() <= 3) {
          _targets.add(PyTarget(kind, c * PyConst.col.toDouble(), (1 + r.nextInt(3)) * 100));
        }
        c += 14 + r.nextInt(14);
      }
    }
    // Hauptbasis am Ende des letzten Abschnitts, auf ebenem Boden.
    final bc = n - 30;
    for (var c = bc - 2; c < bc + 8; c++) {
      _floor[c] = _floor[bc];
    }
    _targets.add(PyTarget(PyTargetKind.base, bc * PyConst.col.toDouble(), 800));
  }

  // ---- Schritt ----

  void step(double dt, PyInput inp) {
    for (final b in bangs) {
      b.age += dt;
    }
    bangs.removeWhere((b) => b.age > 0.6);
    if (phase == PyPhase.ready || phase == PyPhase.over) return;
    if (phase == PyPhase.dying) {
      _dyingFor += dt;
      if (_dyingFor > 1.2) {
        if (lives <= 0) {
          phase = PyPhase.over;
          if (score > best) best = score;
          events.add('over');
        } else {
          scroll = _checkpoint;
          _respawn();
          phase = PyPhase.playing;
        }
      }
      return;
    }

    scroll += PyConst.scrollSpeed * dt;
    if (scroll >= levelLength) {
      // Runde geschafft (die Basis ist gefallen oder verpasst): von vorn, etwas härter.
      scroll -= levelLength;
      round++;
      _checkpoint = 0;
      for (final t in _targets) {
        t.alive = true;
      }
    }
    final sec = section;
    if (sec > bestSection) bestSection = sec;
    _checkpoint = max(_checkpoint, (sec * PyConst.sectionCols * PyConst.col).toDouble() - 40);
    if (_checkpoint > scroll) _checkpoint = scroll;

    // Treibstoff und Antrieb
    fuel = max(0, fuel - burn * dt);
    final powered = fuel > 0;
    if (powered) {
      final dx = (inp.right ? 1 : 0) - (inp.left ? 1 : 0);
      final dy = (inp.down ? 1 : 0) - (inp.up ? 1 : 0);
      final k = (dx != 0 && dy != 0) ? 0.7071 : 1.0;
      shipX += dx * PyConst.shipSpeed * k * dt;
      shipY += dy * PyConst.shipSpeed * k * dt;
    } else {
      shipY += 90 * dt;
    }
    shipX = shipX.clamp(4, PyConst.w - PyConst.shipW - 4);
    shipY = shipY.clamp(PyConst.hud - 4, PyConst.h);

    // Waffen (Flanke: ein Tastendruck, ein Schuss)
    final wantLaser = inp.fire;
    final wantBomb = classic ? inp.fire : inp.bomb;
    if (powered && wantLaser && !_fireHeld) {
      shots.add(PyShot(shipX + PyConst.shipW, shipY + PyConst.shipH / 2));
      events.add('shoot');
    }
    if (powered && wantBomb && !_bombHeld && bombs.length < PyConst.maxBombs) {
      bombs.add(PyBomb(shipX + 4, shipY + PyConst.shipH, PyConst.scrollSpeed + 30));
      events.add('bomb');
    }
    _fireHeld = wantLaser;
    _bombHeld = wantBomb;

    for (final s in shots) {
      s.x += PyConst.laserSpeed * dt;
    }
    for (final b in bombs) {
      b.vy += PyConst.gravity * dt;
      b.x += b.vx * dt;
      b.y += b.vy * dt;
    }

    _hits();
    _terrainHits();
    shots.removeWhere((s) => s.x > PyConst.w);
    bombs.removeWhere((b) => b.y > PyConst.h + 8 || b.x > PyConst.w + 8);

    // Schiff gegen Gelände
    if (_shipCrashed()) _die();
  }

  double screenX(double worldX) => worldX - scroll;

  int _colAt(double screenPx) => ((scroll + screenPx) / PyConst.col).floor();

  bool _solid(double sx, double sy) {
    final c = _colAt(sx);
    return sy >= groundY(c) || (ceilAt(c) > 0 && sy <= ceilingY(c));
  }

  bool _shipCrashed() {
    for (final px in [shipX, shipX + PyConst.shipW / 2, shipX + PyConst.shipW]) {
      for (final py in [shipY, shipY + PyConst.shipH]) {
        if (_solid(px, py)) return true;
      }
    }
    for (final t in _targets) {
      if (!t.alive) continue;
      final tx = screenX(t.x);
      final ty = groundY(_colAt(tx)) - t.height;
      if (shipX + PyConst.shipW > tx && shipX < tx + t.width && shipY + PyConst.shipH > ty && shipY < ty + t.height) {
        return true;
      }
    }
    return false;
  }

  void _terrainHits() {
    shots.removeWhere((s) => _solid(s.x, s.y));
    final gone = <PyBomb>[];
    for (final b in bombs) {
      if (_solid(b.x, b.y)) {
        bangs.add(PyBang(b.x, b.y));
        events.add('bang');
        gone.add(b);
      }
    }
    bombs.removeWhere(gone.contains);
  }

  void _hits() {
    for (final t in _targets) {
      if (!t.alive) continue;
      final tx = screenX(t.x);
      if (tx > PyConst.w || tx + t.width < 0) continue;
      final ty = groundY(_colAt(tx)) - t.height;
      bool hitBy(double x, double y) => x >= tx && x <= tx + t.width && y >= ty && y <= ty + t.height;
      var hit = false;
      shots.removeWhere((s) {
        if (!hit && hitBy(s.x, s.y)) {
          hit = true;
          return true;
        }
        return false;
      });
      if (!hit) {
        bombs.removeWhere((b) {
          if (!hit && hitBy(b.x, b.y)) {
            hit = true;
            return true;
          }
          return false;
        });
      }
      if (hit) _destroy(t, tx, ty);
    }
  }

  void _destroy(PyTarget t, double tx, double ty) {
    t.alive = false;
    bangs.add(PyBang(tx + t.width / 2, ty + t.height / 2, big: t.kind == PyTargetKind.base));
    events.add('bang');
    switch (t.kind) {
      case PyTargetKind.rocket:
        _add(50);
      case PyTargetKind.fuel:
        _add(150);
        fuel = min(100, fuel + 35);
        events.add('fuel');
      case PyTargetKind.secret:
        _add(t.bonus);
      case PyTargetKind.base:
        _add(800);
        events.add('clear');
        basesDown++;
        scroll = levelLength - 1;
    }
  }

  void _add(int p) {
    score += p;
    if (score > best) best = score;
    while (score >= _extraNext) {
      lives++;
      _extraNext += PyConst.extraLifeEvery;
      events.add('extra');
    }
  }

  void _die() {
    bangs.add(PyBang(shipX + PyConst.shipW / 2, shipY + PyConst.shipH / 2, big: true));
    events.add('die');
    lives--;
    phase = PyPhase.dying;
    _dyingFor = 0;
  }

  /// Holt die gesammelten Ereignisse und leert die Liste.
  List<String> takeEvents() {
    final l = List<String>.of(events);
    events.clear();
    return l;
  }
}
