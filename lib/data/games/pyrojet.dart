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

  static const double scrollSpeed = 52;
  static const double shipSpeed = 115;
  static const double shipW = 34;
  static const double shipH = 13;
  static const double laserSpeed = 250;
  static const double gravity = 170;
  static const int maxBombs = 2;
  static const int extraLifeEvery = 10000;
}

enum PyTargetKind { rocket, fuel, secret, base }

enum PyEnemyKind { ufo, fireball }

class PyTarget {
  PyTarget(this.kind, this.x, this.bonus);

  final PyTargetKind kind;

  /// Weltposition (linke Kante).
  final double x;

  /// Nur für Geheimbasen: 100, 200 oder 300 Punkte.
  final int bonus;
  bool alive = true;

  /// Nur Raketen: manche starten, wenn das Schiff nah kommt.
  bool mobile = false;
  bool launched = false;

  /// Höhe, um die eine gestartete Rakete schon gestiegen ist.
  double rise = 0;

  double get width => switch (kind) {
    PyTargetKind.base => 54,
    PyTargetKind.rocket => 15,
    _ => 30,
  };
  double get height => switch (kind) {
    PyTargetKind.base => 27,
    PyTargetKind.rocket => 21,
    PyTargetKind.fuel => 15,
    PyTargetKind.secret => 21,
  };
}

/// Fliegende Gegner (Bildschirmkoordinaten).
class PyEnemy {
  PyEnemy(this.kind, this.x, this.y, this.vx) : baseY = y;
  final PyEnemyKind kind;
  double x;
  double y;
  final double baseY;
  double vx;
  double age = 0;
  bool alive = true;

  double get width => kind == PyEnemyKind.ufo ? 27 : 24;
  double get height => kind == PyEnemyKind.ufo ? 12 : 9;
}

class _Spawn {
  _Spawn(this.x, this.kind, this.y, this.count);
  final double x;
  final PyEnemyKind kind;
  final double y;
  final int count;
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
  late final List<_Spawn> _spawns;
  int _spawnIdx = 0;
  double _lowT = 0;
  final List<PyEnemy> enemies = [];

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

  /// Läuft mindestens ein UFO im Bild (für das Dauergeräusch)?
  bool get ufosOnScreen => enemies.any((e) => e.alive && e.kind == PyEnemyKind.ufo && e.x < PyConst.w && e.x > -e.width);

  double get _speedUp => min(2.0, 1 + 0.15 * round);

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
    for (final t in _targets) {
      t.alive = true;
      t.launched = false;
      t.rise = 0;
    }
    _respawn();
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
    enemies.clear();
    _lowT = 0;
    for (final t in _targets) {
      if (t.alive && t.launched) {
        t.launched = false;
        t.rise = 0;
      }
    }
    final i = _spawns.indexWhere((e) => e.x >= scroll + PyConst.w);
    _spawnIdx = i < 0 ? _spawns.length : i;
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
    var sinceFuel = 0;
    for (var s = 0; s < PyConst.sections; s++) {
      final base = s * PyConst.sectionCols;
      var c = base + 26;
      sinceFuel += 40; // Der Abschnittswechsel lässt eine Lücke.
      // Im letzten Abschnitt bleibt vor der Hauptbasis Platz.
      final end = s == PyConst.sections - 1 ? n - 80 : base + PyConst.sectionCols - 14;
      while (c < end) {
        final roll = r.nextInt(10);
        var kind = roll < 5 ? PyTargetKind.fuel : (roll < 8 ? PyTargetKind.rocket : PyTargetKind.secret);
        // Spätestens nach etwa 70 Spalten (280 Pixel) steht ein Tank.
        if (sinceFuel >= 70) kind = PyTargetKind.fuel;
        // Unter jedes Ziel kommt ein ebenes Stück Boden, damit es nie in der Luft steht.
        final level = floorAt(c + 4);
        for (var k = 0; k < 11; k++) {
          final i = c + k;
          _floor[i] = level;
          final room = (PyConst.h - PyConst.hud).toInt() - level - _ceil[i];
          if (room < 64) _ceil[i] = max(0, _ceil[i] - (64 - room));
        }
        final tg = PyTarget(kind, (c + 1) * PyConst.col.toDouble(), (1 + r.nextInt(3)) * 100);
        tg.mobile = kind == PyTargetKind.rocket && r.nextInt(3) != 0;
        _targets.add(tg);
        final step = 20 + r.nextInt(14);
        sinceFuel = kind == PyTargetKind.fuel ? 0 : sinceFuel + step;
        c += step;
      }
    }
    // Hauptbasis am Ende des letzten Abschnitts, auf ebenem Boden.
    final bc = n - 30;
    for (var c = bc - 2; c < bc + 18; c++) {
      _floor[c] = _floor[bc];
    }
    _targets.add(PyTarget(PyTargetKind.base, bc * PyConst.col.toDouble(), 800));
    // Fliegende Gegner: UFO-Wellen in der Höhle, Feuerbälle im Meteoritenfeld, wenige UFOs sonst.
    _spawns = [];
    for (var s = 0; s < PyConst.sections; s++) {
      final base = s * PyConst.sectionCols;
      var c = base + 40;
      while (c < base + PyConst.sectionCols - 20) {
        final worldX = c * PyConst.col.toDouble();
        final mid = (ceilingY(c + 80) + groundY(c + 80)) / 2;
        if (s == 1) {
          _spawns.add(_Spawn(worldX, PyEnemyKind.ufo, mid, 5));
          c += 70 + r.nextInt(30);
        } else if (s == 2) {
          final span = groundY(c + 80) - ceilingY(c + 80) - 60;
          _spawns.add(_Spawn(worldX, PyEnemyKind.fireball, ceilingY(c + 80) + 20 + r.nextDouble() * max(10, span), 1));
          c += 12 + r.nextInt(18);
        } else if (s == 0 || s == 3) {
          _spawns.add(_Spawn(worldX, PyEnemyKind.ufo, mid, 3));
          c += 120 + r.nextInt(60);
        } else {
          c += 200;
        }
      }
    }
    _spawns.sort((a, b) => a.x.compareTo(b.x));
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
        t.launched = false;
        t.rise = 0;
      }
      enemies.clear();
      _spawnIdx = 0;
    }
    final sec = section;
    if (sec > bestSection) bestSection = sec;
    _checkpoint = max(_checkpoint, (sec * PyConst.sectionCols * PyConst.col).toDouble() - 40);
    if (_checkpoint > scroll) _checkpoint = scroll;

    // Treibstoff und Antrieb
    fuel = max(0, fuel - burn * dt);
    if (fuel > 0 && fuel < 25) {
      _lowT -= dt;
      if (_lowT <= 0) {
        events.add('low');
        _lowT = 0.8;
      }
    }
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
      bombs.add(PyBomb(shipX + 12, shipY + PyConst.shipH, PyConst.scrollSpeed + 30));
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

    _enemies(dt);
    _hits();
    _terrainHits();
    shots.removeWhere((s) => s.x > PyConst.w);
    bombs.removeWhere((b) => b.y > PyConst.h + 8 || b.x > PyConst.w + 8);

    // Schiff gegen Gelände
    if (_shipCrashed()) _die();
  }

  void _enemies(double dt) {
    // Neue Gegner erscheinen am rechten Rand, sobald ihre Stelle im Level erreicht ist.
    while (_spawnIdx < _spawns.length && _spawns[_spawnIdx].x <= scroll + PyConst.w) {
      final sp = _spawns[_spawnIdx++];
      if (sp.kind == PyEnemyKind.ufo) {
        for (var i = 0; i < sp.count; i++) {
          enemies.add(PyEnemy(PyEnemyKind.ufo, PyConst.w + 14 + i * 34.0, sp.y, -(85 + 8 * round) * _speedUp));
        }
        events.add('ufo');
      } else {
        enemies.add(PyEnemy(PyEnemyKind.fireball, PyConst.w + 10, sp.y, -(230 + 12 * round) * _speedUp));
        events.add('fireball');
      }
    }
    for (final e in enemies) {
      e.age += dt;
      e.x += e.vx * dt;
      if (e.kind == PyEnemyKind.ufo) {
        e.y = (e.baseY + 26 * sin(e.age * 2.6 + e.x / 40)).clamp(PyConst.hud + 8, PyConst.h - 40);
      }
    }
    enemies.removeWhere((e) => !e.alive || e.x < -50);
    // Raketen, die starten, sobald das Schiff nah ist
    for (final t in _targets) {
      if (!t.alive || t.kind != PyTargetKind.rocket || !t.mobile) continue;
      final tx = screenX(t.x);
      if (!t.launched && tx > shipX && tx - shipX < 150) t.launched = true;
      if (t.launched) {
        t.rise += (85 + 8 * round) * dt;
        if (t.rise > PyConst.h) t.alive = false;
      }
    }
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
      final ty = groundY(_colAt(tx)) - t.height - t.rise;
      if (shipX + PyConst.shipW > tx && shipX < tx + t.width && shipY + PyConst.shipH > ty && shipY < ty + t.height) {
        return true;
      }
    }
    for (final e in enemies) {
      if (!e.alive) continue;
      if (shipX + PyConst.shipW > e.x + 2 && shipX < e.x + e.width - 2 && shipY + PyConst.shipH > e.y + 1 && shipY < e.y + e.height - 1) {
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
    for (final e in enemies) {
      if (!e.alive || e.kind == PyEnemyKind.fireball) continue;
      bool inside(double x, double y) => x >= e.x && x <= e.x + e.width && y >= e.y && y <= e.y + e.height;
      var hit = false;
      shots.removeWhere((s) {
        if (!hit && inside(s.x, s.y)) {
          hit = true;
          return true;
        }
        return false;
      });
      if (!hit) {
        bombs.removeWhere((b) {
          if (!hit && inside(b.x, b.y)) {
            hit = true;
            return true;
          }
          return false;
        });
      }
      if (hit) {
        e.alive = false;
        bangs.add(PyBang(e.x + e.width / 2, e.y + e.height / 2));
        events.add('bang');
        _add(100);
      }
    }
    for (final t in _targets) {
      if (!t.alive) continue;
      final tx = screenX(t.x);
      if (tx > PyConst.w || tx + t.width < 0) continue;
      final ty = groundY(_colAt(tx)) - t.height - t.rise;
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
    if (t.kind != PyTargetKind.fuel) events.add('bang');
    switch (t.kind) {
      case PyTargetKind.rocket:
        _add(50);
      case PyTargetKind.fuel:
        _add(150);
        fuel = min(100, fuel + 40);
        events.add('fuelbang');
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
