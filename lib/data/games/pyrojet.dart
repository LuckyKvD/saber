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

  static const double scrollSpeed = 62;
  static const double shipSpeed = 122;
  static const double shipW = 34;
  static const double shipH = 13;
  static const double laserSpeed = 250;
  static const double gravity = 170;
  static const int maxBombs = 2;
  static const int extraLifeEvery = 10000;

  /// Mindestens so viel Flugraum (Höhe) lassen die Abschnitte frei, sonst käme kein Schiff durch.
  static const minRoom = [100, 76, 90, 60, 56, 66, 62, 68, 60, 56, 54, 66];

  /// Tempo-Faktor je Abschnitt: in den Labyrinthen läuft das Spiel langsamer, damit Geschick reicht.
  static const sectionSpeed = [1.0, 1.0, 1.0, 1.0, 0.8, 1.0, 1.0, 1.0, 1.0, 1.0, 0.85, 1.0];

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
  easy('Leicht', 0.6, 60, 0.5, 0.88, 0.85, 50, 1.6),
  normal('Normal', 1.0, 85, 0.4, 1.0, 1.0, 40, 1.0),
  hard('Schwer', 1.5, 120, 0.3, 1.1, 1.1, 40, 0.65),
  extreme('Extrem', 2.2, 170, 0.2, 1.2, 1.2, 40, 0.45);

  const PyDifficulty(this.label, this.enemies, this.fuelGap, this.fuelChance, this.speed, this.burn, this.tankGain, this.powers);

  /// Häufigkeit der Power-Up-Satelliten (Normal = 1).
  final double powers;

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

enum PyEnemyKind { ufo, raider, hunter, fireball, meteor, mine, satellite, boss }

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

  /// Nur Satelliten: welches Power-Up sie tragen (siehe [PyGame.powerNames]).
  int power = 0;

  /// Minen stehen in der Welt und ziehen mit dem Bildlauf vorbei.
  bool get anchored => kind == PyEnemyKind.mine;

  double get width => switch (kind) {
    PyEnemyKind.ufo => 27,
    PyEnemyKind.raider => 27,
    PyEnemyKind.hunter => 27,
    PyEnemyKind.fireball => 24,
    PyEnemyKind.meteor => 36,
    PyEnemyKind.mine => 18,
    PyEnemyKind.satellite => 27,
    PyEnemyKind.boss => 46,
  };
  double get height => switch (kind) {
    PyEnemyKind.ufo => 12,
    PyEnemyKind.raider => 11,
    PyEnemyKind.hunter => 13,
    PyEnemyKind.fireball => 9,
    PyEnemyKind.meteor => 24,
    PyEnemyKind.mine => 18,
    PyEnemyKind.satellite => 12,
    PyEnemyKind.boss => 30,
  };

  int get points => switch (kind) {
    PyEnemyKind.ufo => 100,
    PyEnemyKind.raider => 150,
    PyEnemyKind.hunter => 150,
    PyEnemyKind.fireball => 50,
    PyEnemyKind.meteor => 200,
    PyEnemyKind.mine => 80,
    PyEnemyKind.satellite => 50,
    PyEnemyKind.boss => 1500,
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
  _Spawn(this.x, this.kind, this.y, this.count, [this.power = 0]);
  final int power;
  final double x;
  final PyEnemyKind kind;
  final double y;
  final int count;
}

class PyShot {
  PyShot(this.x, this.y, {this.vx = PyConst.laserSpeed, this.vy = 0, this.dmg = 1, this.homing = false});
  double x;
  double y;
  double vx;
  double vy;

  /// Schaden gegen Gegner mit mehreren Treffern (Rakete: 2).
  final int dmg;

  /// Raketen steuern auf das nächste Ziel vor ihnen zu.
  final bool homing;
}

class PyBomb {
  PyBomb(this.x, this.y, this.vx, {this.area = false});

  /// Flächenbombe: reißt beim Aufschlag alles im Umkreis mit.
  final bool area;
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
  PyGame({int seed = 7, int powerSeed = 7, this.classic = true, this.difficulty = PyDifficulty.normal}) : _seed = seed, _powerRandom = Random(powerSeed) {
    _build();
    reset();
  }

  final int _seed;

  /// Eigener Zufall für die Power-Ups: So liegen sie bei jedem Flug anders, das Gelände bleibt gleich.
  final Random _powerRandom;

  /// Cheats: unverletzlich (Wände stoßen nur weg) und alle Waffen.
  bool god = false, allWeapons = false;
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

  /// Zahl der Power-Up-Satelliten im ganzen Level.
  int get plannedPowerUps => _spawns.where((e) => e.kind == PyEnemyKind.satellite).length;

  /// Steckt der Gegner im Gelände? Dann ist er unsichtbar und wirkungslos (er fliegt „hinter“ dem Fels).
  bool buried(PyEnemy e) => e.kind != PyEnemyKind.boss && _solid(e.x + e.width / 2, e.y + e.height / 2);

  /// Zahl der geplanten Gegner-Auftritte im ganzen Level (für Tests und Balance).
  int get plannedEnemies => _spawns.where((e) => e.kind != PyEnemyKind.satellite).fold(0, (a, e) => a + e.count);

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

  /// Power-Ups: Streuschuss und Steilbomben laufen über die Zeit, Raketen und Flächenbomben über Vorrat.
  double spreadT = 0;
  double dropT = 0;
  int missiles = 0;
  int areaBombs = 0;
  double powerBanner = 0;
  int powerKind = 0;

  /// Kurzer Schutz nach dem Wiedereinstieg, damit man nicht sofort vor einer Wand stirbt.
  double invuln = 0;

  static const powerNames = ['STREUSCHUSS', 'RAKETEN', 'FLÄCHENBOMBEN', 'STEILBOMBEN', 'EXTRALEBEN'];

  /// Kurztext der aktiven Waffen für die Anzeige.
  String get powerText => [
    if (spreadT > 0) 'STREU ${spreadT.ceil()}',
    if (missiles > 0) 'RAKETE $missiles',
    if (areaBombs > 0) 'FLÄCHE $areaBombs',
    if (dropT > 0) 'STEIL ${dropT.ceil()}',
  ].join(' ');

  void _resetPowers() {
    spreadT = 0;
    dropT = 0;
    missiles = 0;
    areaBombs = 0;
    powerBanner = 0;
  }

  void _award(int p) {
    powerKind = p;
    powerBanner = 2.0;
    switch (p) {
      case 0:
        spreadT = 20;
      case 1:
        missiles = min(12, missiles + 8);
      case 2:
        areaBombs = min(6, areaBombs + 3);
      case 3:
        dropT = 25;
      default:
        lives++;
    }
    events.add(p == 4 ? 'extra' : 'power');
  }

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
  double get speed => PyConst.scrollSpeed * difficulty.speed * PyConst.sectionSpeed[section] * min(2.1, 1 + 0.05 * stage);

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
    _beaten.clear();
    _resetPowers();
    _placePowers();
    for (final t in _targets) {
      t.alive = true;
      t.launched = false;
      t.rise = 0;
    }
    _respawn();
  }

  /// Endgegner am Ende jedes Abschnitts: solange er lebt, steht das Bild.
  PyEnemy? boss;
  int bossMax = 0;
  final _beaten = <int>{};

  void _summonBoss(int s) {
    bossMax = ((6 + s * 2) * difficulty.enemies).round().clamp(4, 60).toInt();
    final e = PyEnemy(PyEnemyKind.boss, PyConst.w + 10, 90, -70)..hp = bossMax
      ..power = s;
    boss = e;
    enemies.add(e);
    events.add('ufo');
  }

  /// An welcher Stelle des Bildlaufs der Endgegner des Abschnitts [s] wartet.
  double _bossGate(int s) => (s + 1) * PyConst.sectionCols * PyConst.col - PyConst.w - (s == PyConst.sections - 1 ? 20.0 : 0.0);

  void _bossDown() {
    final s = ((boss!.power) % PyConst.sections);
    boss = null;
    _beaten.add(s);
    enemyShots.clear();
    events.add('clear');
    if (s == PyConst.sections - 1) _win();
  }

  /// Sieg: übrige Leben zählen extra; danach lässt sich weiterspielen.
  void _win() {
    _add(500 * lives);
    if (score > best) best = score;
    phase = PyPhase.won;
    events.add('won');
  }

  void start() {
    if (phase == PyPhase.ready) phase = PyPhase.playing;
  }

  /// Cheat: an den Anfang des Abschnitts [s] springen.
  void jumpTo(int s) {
    scroll = max(0, (s.clamp(0, PyConst.sections - 1) * PyConst.sectionCols * PyConst.col).toDouble() - 40);
    _checkpoint = scroll;
    _respawn();
    invuln = 1.8;
    phase = PyPhase.playing;
  }

  /// Nach dem Sieg weiterspielen: mit dem Punktestand in die nächste, schnellere Runde.
  void continueRun() {
    if (phase != PyPhase.won) return;
    round++;
    scroll = 0;
    _checkpoint = 0;
    _beaten.clear();
    for (final t in _targets) {
      t.alive = true;
      t.launched = false;
      t.rise = 0;
    }
    _respawn();
    phase = PyPhase.playing;
  }

  /// Höhe in der Mitte des freien Raums vor dem Schiff.
  double _safeY() {
    var lo = PyConst.hud + 2.0;
    var hi = PyConst.h - PyConst.shipH - 2;
    final c0 = _colAt(shipX);
    final c1 = _colAt(shipX + PyConst.shipW + 90);
    for (var c = c0; c <= c1; c++) {
      lo = max(lo, ceilingY(c) + 3);
      hi = min(hi, groundY(c) - PyConst.shipH - 3);
    }
    return hi > lo ? (lo + hi) / 2 : 90;
  }

  void _respawn() {
    shots.clear();
    bombs.clear();
    bangs.clear();
    enemies.clear();
    enemyShots.clear();
    boss = null;
    fuel = 100;
    shipX = 60;
    shipY = _safeY();
    invuln = 0;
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
          final dip = block % 4 >= 2;
          final cap = free - PyConst.minRoom[s];
          f = dip ? (s == 9 ? 64 : 62) + rr.nextInt(s == 9 ? 14 : 16).toDouble() : (cap - (s == 9 ? 20 : 34) + rr.nextInt(s == 9 ? 21 : 35)).toDouble();
        case 4: // Labyrinth: offene Stücke mit Zielen, dazwischen Tore, die abwechselnd oben und unten liegen
          final cell = (c - s * PyConst.sectionCols) ~/ 36;
          final off = (c - s * PyConst.sectionCols) % 36;
          if (off < 24) {
            f = 24;
            d = 10;
          } else {
            final rr = Random(_seed + cell * 53 + 4);
            final topOff = cell.isEven ? 4 + rr.nextInt(14) : 100 + rr.nextInt(20);
            d = topOff.toDouble();
            f = (free - topOff - PyConst.minRoom[s]).toDouble();
          }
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
      var ce = d.round().clamp(0, 130).toInt();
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
      if (s == 4) c = base + 3;
      if (_isCity(s)) {
        // In den Städten stehen die Ziele in den niedrigen Lücken zwischen den Hochhäusern.
        c = ((base + 26) ~/ 11) * 11;
        while ((c ~/ 11) % 4 != 2) {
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
        final step = _isCity(s) ? 44 : s == 4 ? 36 : ((18 + r.nextInt(14)) / sqrt(enemyK)).round().clamp(13, 60).toInt();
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
    _openNarrows(free);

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
      final gap = max(11, ((46 - 2.6 * s) * (s == 4 ? 1.6 : 1.0) / enemyK).round());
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

  /// Überall, wo Bodenerhebung und Decke dicht hintereinander liegen (etwa am Übergang von den
  /// Hochhäusern ins Labyrinth), bleibt mindestens eine Schiffslänge weit genug Platz.
  void _openNarrows(int free) {
    const span = 10, need = 44;
    for (var c = 0; c < totalCols; c++) {
      var floor = 0;
      for (var i = c; i < c + span; i++) {
        floor = max(floor, floorAt(i));
      }
      final most = max(0, free - floor - need);
      for (var i = c; i < c + span; i++) {
        final at = i % totalCols;
        if (_ceil[at] > most) _ceil[at] = most;
      }
    }
  }

  /// Satelliten mit Power-Ups: harmlos, langsam, je Abschnitt ein paar, bei jedem Flug neu verteilt.
  void _placePowers() {
    final r = _powerRandom;
    _spawns.removeWhere((e) => e.kind == PyEnemyKind.satellite);
    const powerWeights = [3, 3, 2, 3, 1];
    for (var s = 0; s < PyConst.sections; s++) {
      final base = s * PyConst.sectionCols;
      var c = base + 60 + (r.nextInt(30) / difficulty.powers).round();
      while (c < base + PyConst.sectionCols - 40) {
        var roll = r.nextInt(12);
        var k = 0;
        while (roll >= powerWeights[k]) {
          roll -= powerWeights[k];
          k++;
        }
        final cc = c + 80;
        final top = ceilingY(cc) + 8;
        final bottom = groundY(cc) - 34;
        final y = bottom > top + 16 ? top + r.nextDouble() * (bottom - top) : (top + bottom) / 2;
        _spawns.add(_Spawn(c * PyConst.col.toDouble(), PyEnemyKind.satellite, y, 1, k));
        c += ((85 + r.nextInt(40)) / difficulty.powers).round();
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
          invuln = 1.8;
          phase = PyPhase.playing;
        }
      }
      return;
    }

    _clock += dt;
    if (god) fuel = 100;
    if (god || allWeapons) {
      spreadT = max(spreadT, 2);
      dropT = 0;
      missiles = max(missiles, 12);
      areaBombs = max(areaBombs, 6);
    }
    if (banner > 0) banner = max(0, banner - dt);
    if (powerBanner > 0) powerBanner = max(0, powerBanner - dt);
    if (invuln > 0) invuln = max(0, invuln - dt);
    if (spreadT > 0) spreadT = max(0, spreadT - dt);
    if (dropT > 0) dropT = max(0, dropT - dt);
    var sp = speed;
    if (boss == null) {
      final here = ((scroll + PyConst.w - 1) / PyConst.col ~/ PyConst.sectionCols).clamp(0, PyConst.sections - 1).toInt();
      final gate = _bossGate(here);
      // Nur beim Überschreiten, damit Sprünge keinen Endgegner auslösen.
      if (!_beaten.contains(here) && scroll < gate && scroll + sp * dt >= gate) {
        scroll = gate;
        _summonBoss(here);
      }
    }
    if (boss == null) {
      scroll += sp * dt;
    } else {
      sp = 0;
      // Während des Kampfes geht der Treibstoff nicht aus.
      fuel = max(fuel, 30);
    }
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
      _beaten.clear();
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
      final sx = shipX + PyConst.shipW;
      final sy = shipY + PyConst.shipH / 2;
      shots.add(PyShot(sx, sy));
      if (spreadT > 0) {
        shots.add(PyShot(sx, sy, vy: -60));
        shots.add(PyShot(sx, sy, vy: 60));
      }
      events.add('shoot');
      if (missiles > 0 && shots.where((s) => s.homing).length < 2) {
        missiles--;
        shots.add(PyShot(shipX + 14, sy, vx: 170, dmg: 2, homing: true));
        events.add('missile');
      }
    }
    if (powered && wantBomb && !_bombHeld && bombs.length < PyConst.maxBombs) {
      final area = areaBombs > 0;
      if (area) areaBombs--;
      bombs.add(PyBomb(shipX + 12, shipY + PyConst.shipH, dropT > 0 ? 0 : sp * 0.8 + 10, area: area));
      events.add('bomb');
    }
    _fireHeld = wantLaser;
    _bombHeld = wantBomb;

    for (final s in shots) {
      if (s.homing) _steer(s, dt);
      s.x += s.vx * dt;
      s.y += s.vy * dt;
    }
    for (final b in bombs) {
      b.vy += PyConst.gravity * dt;
      b.x += b.vx * dt;
      b.y += b.vy * dt;
    }

    _enemies(dt, sp);
    _hits();
    _terrainHits();
    shots.removeWhere((s) => s.x > PyConst.w || s.y < PyConst.hud - 6 || s.y > PyConst.h);
    bombs.removeWhere((b) => b.y > PyConst.h + 8 || b.x > PyConst.w + 8);

    // Schiff gegen Gelände, Gegner und Geschosse
    if (god) {
      _bounce();
    } else if (invuln <= 0 && _shipCrashed()) {
      _die();
    }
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
        case PyEnemyKind.satellite:
          enemies.add(PyEnemy(PyEnemyKind.satellite, PyConst.w + 14, s.y, -42)..power = s.power);
        case PyEnemyKind.boss:
          break; // erscheint am Abschnittsende, nicht aus der Karte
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
          if (e.reload <= 0 && e.x < PyConst.w - 30 && e.x > shipX + 50 && !buried(e)) {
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
        case PyEnemyKind.satellite:
          e.x += e.vx * dt;
          e.y = (e.baseY + 14 * sin(e.age * 1.6)).clamp(PyConst.hud + 8, PyConst.h - 40);
        case PyEnemyKind.fireball:
        case PyEnemyKind.meteor:
          e.x += e.vx * dt;
        case PyEnemyKind.boss:
          e.x = max(PyConst.w - e.width - 14, e.x + e.vx * dt);
          e.y = (86 + 52 * sin(e.age * 1.3)).clamp(PyConst.hud + 6, PyConst.h - e.height - 24).toDouble();
          e.reload -= dt;
          if (e.reload <= 0 && e.x < PyConst.w - e.width) {
            e.reload = max(0.7, 1.7 - 0.08 * stage);
            _aimedShot(e.x, e.y + e.height / 2, 90 + 4.0 * min(stage, 20));
            // Ab der Hälfte der Kraft kommt ein Fächer dazu.
            if (e.hp * 2 <= bossMax) {
              enemyShots.add(PyEShot(e.x, e.y + 6, -95, -32));
              enemyShots.add(PyEShot(e.x, e.y + e.height - 6, -95, 32));
            }
          }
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
      if (!e.alive || e.kind == PyEnemyKind.satellite || buried(e)) continue;
      if (shipX + PyConst.shipW > e.x + 2 && shipX < e.x + e.width - 2 && shipY + PyConst.shipH > e.y + 1 && shipY < e.y + e.height - 1) {
        return true;
      }
    }
    for (final s in enemyShots) {
      if (s.x > shipX + 2 && s.x < shipX + PyConst.shipW - 2 && s.y > shipY && s.y < shipY + PyConst.shipH) return true;
    }
    return false;
  }

  /// Unverwundbar: aus dem Gelände zurück in den freien Raum schieben.
  void _bounce() {
    var lo = PyConst.hud.toDouble(), hi = PyConst.h - PyConst.shipH;
    for (var c = _colAt(shipX); c <= _colAt(shipX + PyConst.shipW); c++) {
      if (ceilAt(c) > 0) lo = max(lo, ceilingY(c) + 1);
      hi = min(hi, groundY(c) - PyConst.shipH - 1);
    }
    shipY = hi > lo ? shipY.clamp(lo, hi) : hi;
  }

  void _terrainHits() {
    shots.removeWhere((s) => _solid(s.x, s.y));
    final gone = <PyBomb>[];
    for (final b in bombs) {
      if (_solid(b.x, b.y)) {
        if (b.area) {
          _explode(b.x, b.y);
        } else {
          bangs.add(PyBang(b.x, b.y));
          events.add('thud');
        }
        gone.add(b);
      }
    }
    bombs.removeWhere(gone.contains);
  }

  /// Nimmt das erste Geschoss im Bereich weg und liefert seinen Schaden (0 = keines).
  int _take(bool Function(double x, double y) inside) {
    for (var i = 0; i < shots.length; i++) {
      if (inside(shots[i].x, shots[i].y)) return shots.removeAt(i).dmg;
    }
    for (var i = 0; i < bombs.length; i++) {
      if (inside(bombs[i].x, bombs[i].y)) {
        final b = bombs.removeAt(i);
        if (b.area) {
          _explode(b.x, b.y);
          return 0;
        }
        return 1;
      }
    }
    return 0;
  }

  void _hurt(PyEnemy e, int dmg) {
    e.hp -= dmg;
    if (e.hp <= 0) {
      e.alive = false;
      bangs.add(PyBang(e.x + e.width / 2, e.y + e.height / 2, big: e.kind == PyEnemyKind.meteor));
      events.add('bang');
      _add(e.points);
      if (e.kind == PyEnemyKind.satellite) _award(e.power);
      if (e.kind == PyEnemyKind.boss) _bossDown();
    } else {
      events.add('hit');
    }
  }

  /// Flächenbombe: alles im Umkreis nimmt Schaden, Bodenziele fallen.
  void _explode(double x, double y) {
    const r = 42.0;
    bangs.add(PyBang(x, y, big: true));
    events.add('blast');
    for (final e in enemies) {
      if (!e.alive || buried(e)) continue;
      final dx = e.x + e.width / 2 - x;
      final dy = e.y + e.height / 2 - y;
      if (sqrt(dx * dx + dy * dy) <= r + e.width / 2) _hurt(e, 3);
    }
    for (final t in _targets) {
      if (!t.alive || !t.shootable) continue;
      final tx = screenX(t.x);
      if (tx > PyConst.w || tx + t.width < 0) continue;
      final ty = groundY(_colAt(tx)) - t.height - t.rise;
      final dx = tx + t.width / 2 - x;
      final dy = ty + t.height / 2 - y;
      if (sqrt(dx * dx + dy * dy) <= r + t.width / 2) _destroy(t, tx, ty);
    }
  }

  /// Raketen steuern auf das nächste Ziel vor ihnen zu (Gegner oder Bodenziel).
  void _steer(PyShot s, double dt) {
    double? ty;
    var best = 1e9;
    for (final e in enemies) {
      if (!e.alive || e.kind == PyEnemyKind.satellite || e.x < s.x || buried(e)) continue;
      if (e.x - s.x < best) {
        best = e.x - s.x;
        ty = e.y + e.height / 2;
      }
    }
    for (final t in _targets) {
      if (!t.alive || !t.shootable) continue;
      final tx = screenX(t.x);
      if (tx < s.x || tx > PyConst.w) continue;
      if (tx - s.x < best) {
        best = tx - s.x;
        ty = groundY(_colAt(tx)) - t.height / 2 - t.rise;
      }
    }
    s.vx = min(270.0, s.vx + 220 * dt);
    if (ty != null) {
      final want = ((ty - s.y) * 6).clamp(-150.0, 150.0).toDouble();
      s.vy += (want - s.vy).clamp(-500 * dt, 500 * dt).toDouble();
    }
  }

  void _hits() {
    for (final e in enemies) {
      if (!e.alive || buried(e)) continue;
      final dmg = _take((x, y) => x >= e.x && x <= e.x + e.width && y >= e.y && y <= e.y + e.height);
      if (dmg > 0 && e.alive) _hurt(e, dmg);
    }
    for (final t in _targets) {
      if (!t.alive || !t.shootable) continue;
      final tx = screenX(t.x);
      if (tx > PyConst.w || tx + t.width < 0) continue;
      final ty = groundY(_colAt(tx)) - t.height - t.rise;
      final dmg = _take((x, y) => x >= tx && x <= tx + t.width && y >= ty && y <= ty + t.height);
      if (dmg > 0 && t.alive) _destroy(t, tx, ty);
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
          boss?.alive = false;
          boss = null;
          _win();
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
    _resetPowers();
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
