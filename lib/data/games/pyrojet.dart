import 'dart:math';

/// Spielkern von Pyrojet: ein Seitwärts-Flugspiel mit Zwangs-Scrolling.
/// Rein in Dart, ohne Oberfläche; die Zeit kommt als [PyGame.step] von außen, damit Tests deterministisch laufen.
class PyConst {
  PyConst._();

  /// Virtuelle Bildgröße (Einheiten). Gezeichnet wird in voller Bildschirmauflösung.
  static const double w = 320;
  static const double h = 200;

  /// Obere Leiste für die Anzeige; das Spielfeld beginnt darunter.
  static const double hud = 16;

  /// Breite einer Geländespalte.
  static const int col = 4;

  /// Spalten je Abschnitt und Zahl der Abschnitte.
  static const int sectionCols = 300;
  static const int sections = 12;

  static const double scrollSpeed = 58;
  static const double shipSpeed = 115;
  static const double shipW = 34;
  static const double shipH = 13;
  static const double laserSpeed = 250;
  static const double gravity = 170;
  static const int maxBombs = 2;
  static const int extraLifeEvery = 10000;

  /// Mindestens so viel Flugraum (Höhe) lassen die Abschnitte frei, sonst käme kein Schiff durch.
  static const minRoom = [100, 76, 90, 46, 48, 62, 60, 66, 58, 44, 42, 62];

  static const sectionNames = [
    'Gebirge',
    'Höhle',
    'Meteorfeld',
    'Hochhäuser',
    'Labyrinth',
    'Raffinerie',
    'Eisfeld',
    'Vulkan',
    'Schlucht',
    'Megastadt',
    'Tiefes Labyrinth',
    'Festung',
  ];
}

/// Schwierigkeitsgrad: mehr Gegner, weniger Tanks, schnellerer Flug.
enum PyDifficulty {
  easy('Leicht', 0.6, 60, 0.5, 0.88, 0.85, 50),
  normal('Normal', 1.0, 85, 0.4, 1.0, 1.0, 40),
  hard('Schwer', 1.5, 120, 0.3, 1.1, 1.1, 40),
  extreme('Extrem', 2.2, 170, 0.2, 1.2, 1.2, 40);

  const PyDifficulty(this.label, this.enemies, this.fuelGap, this.fuelChance, this.speed, this.burn, this.tankGain);

  final String label;

  /// Faktor für die Zahl der Gegner.
  final double enemies;

  /// Spätestens nach so vielen Spalten (je 4 Einheiten) steht wieder ein Tank.
  final int fuelGap;

  /// Anteil der Ziele, die Tanks sind.
  final double fuelChance;
  final double speed;
  final double burn;
  final int tankGain;
}

enum PyTargetKind { rocket, fuel, secret, base, turret, vent }

enum PyEnemyKind { ufo, raider, hunter, fireball, meteor, mine }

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

  /// Nur Geschütze: Zeit bis zum nächsten Schuss.
  double reload = 1.2;

  double get width => switch (kind) {
    PyTargetKind.base => 54,
    PyTargetKind.rocket => 15,
    PyTargetKind.turret => 21,
    PyTargetKind.vent => 15,
    _ => 30,
  };
  double get height => switch (kind) {
    PyTargetKind.base => 27,
    PyTargetKind.rocket => 21,
    PyTargetKind.fuel => 15,
    PyTargetKind.secret => 21,
    PyTargetKind.turret => 15,
    PyTargetKind.vent => 6,
  };

  bool get shootable => kind != PyTargetKind.vent;
}

/// Fliegende Gegner (Bildschirmkoordinaten).
class PyEnemy {
  PyEnemy(this.kind, this.x, this.y, this.vx)
      : baseY = y,
        hp = kind == PyEnemyKind.meteor ? 3 : 1;
  final PyEnemyKind kind;
  double x;
  double y;
  final double baseY;
  double vx;
  double age = 0;
  int hp;
  bool alive = true;
  double reload = 1.0;

  /// Minen stehen in der Welt und ziehen mit dem Bildlauf vorbei.
  bool get anchored => kind == PyEnemyKind.mine;

  double get width => switch (kind) {
    PyEnemyKind.ufo => 27,
    PyEnemyKind.raider => 27,
    PyEnemyKind.hunter => 27,
    PyEnemyKind.fireball => 24,
    PyEnemyKind.meteor => 36,
    PyEnemyKind.mine => 18,
  };
  double get height => switch (kind) {
    PyEnemyKind.ufo => 12,
    PyEnemyKind.raider => 11,
    PyEnemyKind.hunter => 13,
    PyEnemyKind.fireball => 9,
    PyEnemyKind.meteor => 24,
    PyEnemyKind.mine => 18,
  };

  int get points => switch (kind) {
    PyEnemyKind.ufo => 100,
    PyEnemyKind.raider => 150,
    PyEnemyKind.hunter => 150,
    PyEnemyKind.fireball => 50,
    PyEnemyKind.meteor => 200,
    PyEnemyKind.mine => 80,
  };
}

/// Geschoss eines Gegners.
class PyEShot {
  PyEShot(this.x, this.y, this.vx, this.vy);
  double x;
  double y;
  final double vx;
  final double vy;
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

enum PyPhase { ready, playing, dying, over, won }

class PyGame {
  PyGame({int seed = 7, this.classic = true, this.difficulty = PyDifficulty.normal}) : _seed = seed {
    _build();
    reset();
  }

  final int _seed;
  final PyDifficulty difficulty;

  /// Klassisch: eine Taste feuert Laser und Bombe. Sonst getrennte Tasten.
  bool classic;

  late final List<int> _floor;
  late final List<int> _ceil;
  late final List<PyTarget> _targets;
  late final List<_Spawn> _spawns;
  int _spawnIdx = 0;
  double _lowT = 0;
  double _clock = 0;
  final List<PyEnemy> enemies = [];
  final List<PyEShot> enemyShots = [];

  /// Zahl der geplanten Gegner-Auftritte im ganzen Level (für Tests und Balance).
  int get plannedEnemies => _spawns.fold(0, (a, e) => a + e.count);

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
  int _lastSection = -1;

  /// Restzeit der Einblendung des Abschnittsnamens.
  double banner = 0;
  double _dyingFor = 0;
  double _checkpoint = 0;
  bool _fireHeld = false;
  bool _bombHeld = false;
  double _extraNext = PyConst.extraLifeEvery.toDouble();
  final List<PyShot> shots = [];
  final List<PyBomb> bombs = [];
  final List<PyBang> bangs = [];

  /// Ereignisse seit dem letzten Abholen (für Töne und Rüttler).
  final List<String> events = [];

  /// Läuft mindestens ein UFO im Bild (für das Dauergeräusch)?
  bool get ufosOnScreen => enemies.any((e) => e.alive && (e.kind == PyEnemyKind.ufo || e.kind == PyEnemyKind.raider) && e.x < PyConst.w && e.x > -e.width);

  /// 0-basierter Abschnitt an der aktuellen Bildschirmmitte.
  int get section => ((scroll + shipX) / PyConst.col ~/ PyConst.sectionCols).clamp(0, PyConst.sections - 1).toInt();

  String get sectionName => PyConst.sectionNames[section];

  /// Fortschritt über alle Abschnitte und Runden: Grundlage für Tempo und Härte.
  int get stage => round * PyConst.sections + section;

  /// Aktuelle Bildlaufgeschwindigkeit: wird mit jedem Abschnitt schneller.
  double get speed => PyConst.scrollSpeed * difficulty.speed * min(2.1, 1 + 0.05 * stage);

  /// Treibstoffverbrauch je Sekunde.
  double get burn => 2.6 * difficulty.burn * (1 + 0.02 * stage);

  double get _foe => min(2.4, 1 + 0.12 * stage);

  void reset() {
    phase = PyPhase.ready;
    scroll = 0;
    round = 0;
    lives = 3;
    score = 0;
    bestSection = 0;
    basesDown = 0;
    _clock = 0;
    _lastSection = -1;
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

  /// Nach dem Sieg weiterspielen: mit dem Punktestand in die nächste, schnellere Runde.
  void continueRun() {
    if (phase != PyPhase.won) return;
    round++;
    scroll = 0;
    _checkpoint = 0;
    for (final t in _targets) {
      t.alive = true;
      t.launched = false;
      t.rise = 0;
    }
    _respawn();
    phase = PyPhase.playing;
  }

  void _respawn() {
    shots.clear();
    bombs.clear();
    bangs.clear();
    enemies.clear();
    enemyShots.clear();
    fuel = 100;
    shipX = 60;
    shipY = 90;
    _dyingFor = 0;
    _fireHeld = false;
    _bombHeld = false;
    _lowT = 0;
    for (final t in _targets) {
      if (t.alive && t.launched) {
        t.launched = false;
        t.rise = 0;
      }
    }
    final i = _spawns.indexWhere((e) => e.x >= scroll + PyConst.w);
    _spawnIdx = i < 0 ? _spawns.length : i;
    _lastSection = -1;
  }

  // ---- Gelände ----

  /// Höhe des Bodens in Einheiten, gemessen vom unteren Bildrand.
  int floorAt(int c) => _floor[((c % totalCols) + totalCols) % totalCols];

  /// Höhe der Decke, gemessen vom oberen Rand des Spielfelds (0 = keine Decke).
  int ceilAt(int c) => _ceil[((c % totalCols) + totalCols) % totalCols];

  double groundY(int c) => PyConst.h - floorAt(c).toDouble();
  double ceilingY(int c) => PyConst.hud + ceilAt(c).toDouble();

  List<PyTarget> get targets => _targets;

  /// Ist der Flammenstrahl dieses Auslasses gerade an?
  bool ventOn(PyTarget t) => (_clock + t.x * 0.013) % 2.6 < 0.9;

  /// Kurz vor dem Ausbruch flackert der Auslass.
  bool ventWarn(PyTarget t) => (_clock + t.x * 0.013) % 2.6 > 2.2;

  static const double ventFlame = 46;

  bool _isCity(int s) => s == 3 || s == 9;

  void _build() {
    final r = Random(_seed);
    final n = totalCols;
    _floor = List<int>.filled(n, 0);
    _ceil = List<int>.filled(n, 0);
    final free = (PyConst.h - PyConst.hud).toInt();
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
        case 2: // Meteorfeld, offener Himmel
          f = 18 + 9 * sin(x / 21) + 5 * sin(x / 6.2);
        case 3 || 9: // Städte: Hochhäuser, nach je drei Türmen eine niedrige Lücke
          final block = c ~/ 11;
          final rr = Random(_seed + block * 31 + s);
          final dip = block % 4 == 3;
          final cap = free - PyConst.minRoom[s];
          f = dip ? 26 + rr.nextInt(22).toDouble() : (cap - (s == 9 ? 20 : 34) + rr.nextInt(s == 9 ? 21 : 35)).toDouble();
        case 4: // Labyrinth
          f = 30 + 22 * sin(x / 11) + 8 * sin(x / 4.3);
          d = 36 + 22 * sin(x / 13 + 1.7) + 6 * sin(x / 5.5);
        case 5: // Raffinerie: Stufen am Boden, Rohre an der Decke
          f = 26.0 + 14 * ((c ~/ 14) % 3) + 4 * sin(x / 6);
          d = 18.0 + 16 * (((c + 7) ~/ 18) % 3);
        case 6: // Eisfeld: Eiszapfen an der Decke
          f = 18 + 12 * sin(x / 17) + 5 * sin(x / 5.2);
          final saw = (c % 14) / 14.0;
          d = 14 + 36 * (saw < 0.5 ? saw * 2 : (1 - saw) * 2) + 10 * sin(x / 31);
        case 7: // Vulkan: hoher, zackiger Boden
          f = 38 + 22 * sin(x / 12) + 14 * sin(x / 4.7) + 8 * sin(x / 2.9);
        case 8: // Schlucht: abwechselnd Säulen von unten und oben
          final blk = c ~/ 13;
          final up = blk.isEven;
          final hh = 34.0 + Random(_seed + blk * 7).nextInt(34);
          f = up ? hh : 14.0;
          d = up ? 0.0 : hh;
        case 10: // Tiefes Labyrinth
          f = 34 + 26 * sin(x / 9) + 10 * sin(x / 3.7);
          d = 40 + 26 * sin(x / 10.5 + 2.1) + 10 * sin(x / 4.1);
        default: // Festung: der Gang öffnet sich vor der Basis
          f = 26 + 10 * sin(x / 17) + (t > 0.8 ? 0 : 12 * sin(x / 6));
          d = t < 0.7 ? 14 + 22 * sin(t * pi / 0.7) : 0;
      }
      final room = PyConst.minRoom[s];
      var fl = f.round().clamp(8, free - room).toInt();
      var ce = d.round().clamp(0, 90).toInt();
      final gap = free - fl - ce;
      if (gap < room) ce = max(0, ce - (room - gap));
      if (free - fl - ce < room) fl = free - room - ce;
      _floor[c] = fl;
      _ceil[c] = ce;
    }

    _targets = [];
    var sinceFuel = 0;
    final enemyK = difficulty.enemies;
    for (var s = 0; s < PyConst.sections; s++) {
      final base = s * PyConst.sectionCols;
      sinceFuel += 40; // Der Abschnittswechsel lässt eine Lücke.
      // Im letzten Abschnitt bleibt vor der Hauptbasis Platz.
      final end = s == PyConst.sections - 1 ? n - 80 : base + PyConst.sectionCols - 14;
      var c = base + 26;
      if (_isCity(s)) {
        // In den Städten stehen die Ziele in den niedrigen Lücken zwischen den Hochhäusern.
        c = ((base + 26) ~/ 11) * 11;
        while ((c ~/ 11) % 4 != 3) {
          c += 11;
        }
      }
      while (c < end) {
        final isFuel = r.nextDouble() < difficulty.fuelChance || sinceFuel >= difficulty.fuelGap;
        final kind = isFuel ? PyTargetKind.fuel : _groundKind(s, r);
        final plateau = _isCity(s) ? 0 : 11;
        final level = floorAt(c + 4);
        for (var k = 0; k < plateau; k++) {
          final i = c + k;
          _floor[i] = level;
          final room = free - level - _ceil[i];
          final need = PyConst.minRoom[s];
          if (room < need) _ceil[i] = max(0, _ceil[i] - (need - room));
        }
        final tg = PyTarget(kind, (c + 1) * PyConst.col.toDouble(), (1 + r.nextInt(3)) * 100);
        tg.mobile = kind == PyTargetKind.rocket && r.nextInt(3) != 0;
        _targets.add(tg);
        final step = _isCity(s) ? 44 : ((18 + r.nextInt(14)) / sqrt(enemyK)).round().clamp(13, 60).toInt();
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

    // Fliegende Gegner: je Abschnitt eine eigene Mischung, nach hinten dichter.
    _spawns = [];
    const weights = [
      [6, 0, 0, 2, 0, 0],
      [6, 0, 2, 1, 0, 0],
      [1, 0, 1, 6, 3, 2],
      [2, 0, 4, 2, 0, 1],
      [1, 2, 3, 1, 0, 4],
      [3, 3, 3, 2, 1, 1],
      [3, 3, 3, 2, 2, 2],
      [1, 2, 2, 5, 4, 1],
      [2, 3, 4, 2, 2, 4],
      [2, 4, 4, 3, 1, 2],
      [1, 3, 4, 2, 0, 6],
      [3, 4, 5, 3, 3, 3],
    ];
    for (var s = 0; s < PyConst.sections; s++) {
      final base = s * PyConst.sectionCols;
      final gap = max(11, ((46 - 2.6 * s) / enemyK).round());
      var c = base + 36;
      while (c < base + PyConst.sectionCols - 20) {
        final w = weights[s];
        var roll = r.nextInt(w.reduce((a, b) => a + b));
        var k = 0;
        while (roll >= w[k]) {
          roll -= w[k];
          k++;
        }
        final kind = PyEnemyKind.values[k];
        final cc = c + 80;
        final top = ceilingY(cc) + 8;
        final bottom = groundY(cc) - 34;
        final y = bottom > top + 16 ? top + r.nextDouble() * (bottom - top) : (top + bottom) / 2;
        final count = switch (kind) {
          PyEnemyKind.ufo => min(6, 3 + s ~/ 4),
          PyEnemyKind.raider || PyEnemyKind.hunter => s >= 6 && enemyK >= 1 ? 2 : 1,
          _ => 1,
        };
        _spawns.add(_Spawn(c * PyConst.col.toDouble(), kind, y, count));
        c += gap + r.nextInt(max(4, gap ~/ 2));
      }
    }
    _spawns.sort((a, b) => a.x.compareTo(b.x));
  }

  PyTargetKind _groundKind(int s, Random r) {
    const rocket = [5, 4, 3, 5, 2, 3, 2, 1, 2, 4, 2, 3];
    const turret = [0, 0, 0, 2, 1, 3, 3, 2, 3, 4, 4, 4];
    const vent = [0, 0, 0, 0, 0, 0, 2, 5, 2, 0, 2, 2];
    const secret = 2;
    final total = rocket[s] + turret[s] + vent[s] + secret;
    var roll = r.nextInt(total);
    if ((roll -= rocket[s]) < 0) return PyTargetKind.rocket;
    if ((roll -= turret[s]) < 0) return PyTargetKind.turret;
    if ((roll -= vent[s]) < 0) return PyTargetKind.vent;
    return PyTargetKind.secret;
  }

  // ---- Schritt ----

  void step(double dt, PyInput inp) {
    for (final b in bangs) {
      b.age += dt;
    }
    bangs.removeWhere((b) => b.age > 0.6);
    if (phase == PyPhase.ready || phase == PyPhase.over || phase == PyPhase.won) return;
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

    _clock += dt;
    if (banner > 0) banner = max(0, banner - dt);
    final sp = speed;
    scroll += sp * dt;
    if (scroll >= levelLength) {
      // Ende der Karte ohne Sieg über die Basis: nächste Runde, etwas härter.
      scroll -= levelLength;
      round++;
      _checkpoint = 0;
      for (final t in _targets) {
        t.alive = true;
        t.launched = false;
        t.rise = 0;
      }
      enemies.clear();
      enemyShots.clear();
      _spawnIdx = 0;
      _lastSection = -1;
    }
    final sec = section;
    if (sec != _lastSection) {
      _lastSection = sec;
      banner = 2.6;
      events.add('section');
    }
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
      bombs.add(PyBomb(shipX + 12, shipY + PyConst.shipH, sp + 30));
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

    _enemies(dt, sp);
    _hits();
    _terrainHits();
    shots.removeWhere((s) => s.x > PyConst.w);
    bombs.removeWhere((b) => b.y > PyConst.h + 8 || b.x > PyConst.w + 8);

    // Schiff gegen Gelände, Gegner und Geschosse
    if (_shipCrashed()) _die();
  }

  void _enemies(double dt, double sp) {
    // Neue Gegner erscheinen am rechten Rand, sobald ihre Stelle im Level erreicht ist.
    final foe = _foe;
    while (_spawnIdx < _spawns.length && _spawns[_spawnIdx].x <= scroll + PyConst.w) {
      final s = _spawns[_spawnIdx++];
      switch (s.kind) {
        case PyEnemyKind.ufo:
          for (var i = 0; i < s.count; i++) {
            enemies.add(PyEnemy(PyEnemyKind.ufo, PyConst.w + 14 + i * 34.0, s.y, -(85 * foe)));
          }
          events.add('ufo');
        case PyEnemyKind.raider:
          for (var i = 0; i < s.count; i++) {
            enemies.add(PyEnemy(PyEnemyKind.raider, PyConst.w + 14 + i * 60.0, s.y, -(62 * foe)));
          }
          events.add('ufo');
        case PyEnemyKind.hunter:
          for (var i = 0; i < s.count; i++) {
            enemies.add(PyEnemy(PyEnemyKind.hunter, PyConst.w + 14 + i * 50.0, s.y, -(70 * foe)));
          }
          events.add('fireball');
        case PyEnemyKind.fireball:
          enemies.add(PyEnemy(PyEnemyKind.fireball, PyConst.w + 10, s.y, -(235 * foe)));
          events.add('fireball');
        case PyEnemyKind.meteor:
          enemies.add(PyEnemy(PyEnemyKind.meteor, PyConst.w + 20, s.y, -(150 * foe)));
          events.add('fireball');
        case PyEnemyKind.mine:
          enemies.add(PyEnemy(PyEnemyKind.mine, PyConst.w + 10, s.y, 0));
      }
    }
    final shipCy = shipY + PyConst.shipH / 2;
    for (final e in enemies) {
      e.age += dt;
      switch (e.kind) {
        case PyEnemyKind.mine:
          e.x -= sp * dt;
          e.y = e.baseY + 6 * sin(e.age * 2.2);
        case PyEnemyKind.ufo:
          e.x += e.vx * dt;
          e.y = (e.baseY + 26 * sin(e.age * 2.6 + e.x / 40)).clamp(PyConst.hud + 8, PyConst.h - 40);
        case PyEnemyKind.raider:
          e.x += e.vx * dt;
          e.y = (e.baseY + 12 * sin(e.age * 2.0)).clamp(PyConst.hud + 8, PyConst.h - 40);
          e.reload -= dt;
          if (e.reload <= 0 && e.x < PyConst.w - 30 && e.x > shipX + 50) {
            e.reload = max(0.8, 1.9 - 0.08 * stage);
            _aimedShot(e.x + 4, e.y + e.height / 2, 95 + 4.0 * min(stage, 20));
          }
        case PyEnemyKind.hunter:
          e.x += e.vx * dt;
          // Verfolgt das Schiff in der Höhe, bis es vorbeigeflogen ist.
          if (e.x > shipX) {
            final dy = shipCy - (e.y + e.height / 2);
            final v = 55 + 5.0 * min(stage, 20);
            e.y += dy.clamp(-v * dt, v * dt).toDouble();
          }
        case PyEnemyKind.fireball:
        case PyEnemyKind.meteor:
          e.x += e.vx * dt;
      }
    }
    enemies.removeWhere((e) => !e.alive || e.x < -60);

    // Raketen starten, Geschütze schießen
    for (final t in _targets) {
      if (!t.alive) continue;
      final tx = screenX(t.x);
      if (t.kind == PyTargetKind.rocket && t.mobile) {
        if (!t.launched && tx > shipX && tx - shipX < 150) t.launched = true;
        if (t.launched) {
          t.rise += (85 + 8.0 * min(stage, 20)) * dt;
          if (t.rise > PyConst.h) t.alive = false;
        }
      } else if (t.kind == PyTargetKind.turret && tx < PyConst.w - 10 && tx > 20) {
        t.reload -= dt;
        if (t.reload <= 0) {
          t.reload = max(1.0, 2.5 - 0.1 * stage);
          final ty = groundY(_colAt(tx)) - t.height;
          _aimedShot(tx + t.width / 2, ty, 80 + 4.0 * min(stage, 20));
        }
      }
    }

    for (final s in enemyShots) {
      s.x += s.vx * dt;
      s.y += s.vy * dt;
    }
    enemyShots.removeWhere((s) => s.x < -10 || s.x > PyConst.w + 10 || s.y < 0 || s.y > PyConst.h || _solid(s.x, s.y));
  }

  void _aimedShot(double x, double y, double speed) {
    final dx = shipX + PyConst.shipW / 2 - x;
    final dy = shipY + PyConst.shipH / 2 - y;
    final len = max(1.0, sqrt(dx * dx + dy * dy));
    enemyShots.add(PyEShot(x, y, dx / len * speed, dy / len * speed));
    events.add('eshot');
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
      if (tx > PyConst.w || tx + t.width < 0) continue;
      final gy = groundY(_colAt(tx));
      if (t.kind == PyTargetKind.vent) {
        // Der Flammenstrahl brennt nur, wenn er an ist.
        final top = ventOn(t) ? gy - t.height - ventFlame : gy - t.height;
        if (shipX + PyConst.shipW > tx + 2 && shipX < tx + t.width - 2 && shipY + PyConst.shipH > top && shipY < gy) return true;
        continue;
      }
      final ty = gy - t.height - t.rise;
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
    for (final s in enemyShots) {
      if (s.x > shipX + 2 && s.x < shipX + PyConst.shipW - 2 && s.y > shipY && s.y < shipY + PyConst.shipH) return true;
    }
    return false;
  }

  void _terrainHits() {
    shots.removeWhere((s) => _solid(s.x, s.y));
    final gone = <PyBomb>[];
    for (final b in bombs) {
      if (_solid(b.x, b.y)) {
        bangs.add(PyBang(b.x, b.y));
        events.add('thud');
        gone.add(b);
      }
    }
    bombs.removeWhere(gone.contains);
  }

  void _hits() {
    for (final e in enemies) {
      if (!e.alive) continue;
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
        e.hp--;
        if (e.hp <= 0) {
          e.alive = false;
          bangs.add(PyBang(e.x + e.width / 2, e.y + e.height / 2, big: e.kind == PyEnemyKind.meteor));
          events.add('bang');
          _add(e.points);
        } else {
          events.add('hit');
        }
      }
    }
    for (final t in _targets) {
      if (!t.alive || !t.shootable) continue;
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
        fuel = min(100, fuel + difficulty.tankGain);
        events.add('fuelbang');
      case PyTargetKind.secret:
        _add(t.bonus);
      case PyTargetKind.turret:
        _add(200);
      case PyTargetKind.vent:
        break;
      case PyTargetKind.base:
        _add(800);
        basesDown++;
        events.add('clear');
        if (section >= PyConst.sections - 1) {
          // Sieg: übrige Leben zählen extra; danach lässt sich weiterspielen.
          _add(500 * lives);
          if (score > best) best = score;
          phase = PyPhase.won;
          events.add('won');
        } else {
          scroll = levelLength - 1;
        }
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
