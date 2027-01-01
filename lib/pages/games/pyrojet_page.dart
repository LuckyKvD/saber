import 'dart:async';
import 'dart:io';
import 'dart:math';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/data/games/game_stats.dart';
import 'package:path_provider/path_provider.dart';
import 'package:saber/data/games/pyro_audio.dart';
import 'package:saber/data/games/pyrojet.dart';
import 'package:saber/data/prefs.dart';
import 'package:saber/pages/games/pad_menu.dart';
import 'package:saber/pages/games/pyrojet_hd.dart';
import 'package:saber/pages/games/win_celebration.dart';

/// Farben des C64 (Colodore).
class C64 {
  C64._();
  static const black = Color(0xFF000000);
  static const white = Color(0xFFFFFFFF);
  static const red = Color(0xFF813338);
  static const cyan = Color(0xFF75CEC8);
  static const purple = Color(0xFF8E3C97);
  static const green = Color(0xFF56AC4D);
  static const blue = Color(0xFF2E2C9B);
  static const yellow = Color(0xFFEDF171);
  static const orange = Color(0xFF8E5029);
  static const brown = Color(0xFF553800);
  static const lightRed = Color(0xFFC46C71);
  static const darkGrey = Color(0xFF4A4A4A);
  static const grey = Color(0xFF7B7B7B);
  static const lightGreen = Color(0xFFA9FF9F);
  static const lightBlue = Color(0xFF706DEB);
  static const lightGrey = Color(0xFFB2B2B2);
}

/// Pixelbilder: je Zeichen eine Farbe, Leerzeichen = durchsichtig.
class PySprite {
  const PySprite(this.rows, this.colors);
  final List<String> rows;
  final Map<String, Color> colors;
}

const pyShip = PySprite([
  '         ww      ',
  '     d   wwcc    ',
  '   ddbbbbbbbbbc  ',
  ' dbbbbbbbbbbbbbbw',
  '   ddbbbbbbbbbc  ',
  '     rr  bbbb    ',
], {'w': C64.white, 'c': C64.cyan, 'b': C64.lightBlue, 'd': C64.blue, 'r': C64.lightRed});

const pyRocket = PySprite([
  '  w  ',
  ' www ',
  ' wrw ',
  ' wrw ',
  ' www ',
  'rwwwr',
  'r w r',
], {'w': C64.lightGrey, 'r': C64.red});

const pyFuel = PySprite([
  'yyyyyyyyyy',
  'yo yyyy oy',
  'yo yy   oy',
  'yo y    oy',
  'yyyyyyyyyy',
], {'y': C64.yellow, 'o': C64.orange});

const pySecret = PySprite([
  ' pppppppp ',
  'pp  pp  pp',
  'pp  pp  pp',
  'ppppp  ppp',
  'pp  pp  pp',
  'pp  pp  pp',
  'pp  ppp  p',
], {'p': C64.purple});

const pyBase = PySprite([
  '      rr          ',
  '     rrrr         ',
  '    rrrrrr        ',
  '  gggggggggggg    ',
  ' ggggggggggggggg  ',
  'gGgGgGgGgGgGgGgGg ',
  'ggggggggggggggggg ',
  'gGgggggGgggggGggg ',
  'ggggggggggggggggg ',
], {'r': C64.red, 'g': C64.grey, 'G': C64.darkGrey});

const pyTurret = PySprite([
  '    ww ',
  '   ww  ',
  ' ggggg ',
  'ggrrggg',
  'GGGGGGG',
], {'w': C64.lightGrey, 'g': C64.grey, 'G': C64.darkGrey, 'r': C64.lightRed});

const pyVent = PySprite([
  ' oyyyo ',
  'GGGGGGG',
], {'o': C64.orange, 'y': C64.yellow, 'G': C64.darkGrey});

const pyUfo = PySprite([
  '   cccc   ',
  ' cccwwccc ',
  'gggggggggg',
  ' g r  r g ',
], {'c': C64.cyan, 'w': C64.white, 'g': C64.lightGrey, 'r': C64.lightRed});

const pyRaider = PySprite([
  'pp      pp',
  'ppppppppp ',
  ' ggrggggg ',
  '  gggggg r',
], {'p': C64.purple, 'g': C64.lightGreen, 'r': C64.red});

const pyHunter = PySprite([
  'r       r ',
  'rrr   rrro',
  'rooyyyyyow',
  'rrr   rrro',
  'r       r ',
], {'r': C64.red, 'o': C64.orange, 'y': C64.yellow, 'w': C64.white});

const pyFire = PySprite([
  '  oyyyy ',
  'oyywwwyy',
  ' oyyyyy ',
], {'o': C64.red, 'y': C64.yellow, 'w': C64.white});

const pyMeteor = PySprite([
  '   bbbbbb   ',
  ' bbbdbbbbbb ',
  'bbbbbbbbdbbb',
  'bdbbbbbbbbbb',
  'bbbbbdbbbbbb',
  'bbbbbbbbbdbb',
  ' bbdbbbbbbb ',
  '   bbbbbb   ',
], {'b': C64.orange, 'd': C64.brown});

const pySat = PySprite([
  'bb  w  bb',
  'bbbgwgbbb',
  'bbbggggbb',
  'bb  g  bb',
], {'b': C64.lightBlue, 'g': C64.lightGrey, 'w': C64.white});

/// Farben der Power-Ups: Streuschuss, Raketen, Flächenbomben, Steilbomben, Extraleben.
const pyPowerColors = [C64.cyan, C64.orange, C64.lightRed, C64.lightGreen, C64.white];
const pyPowerLetters = ['S', 'R', 'F', 'D', '+'];

const pyMine = PySprite([
  '   g   ',
  ' g ggg ',
  ' ggrgg ',
  'ggrrrgg',
  ' ggrgg ',
  ' g ggg ',
  '   g   ',
], {'g': C64.grey, 'r': C64.red});

/// Zeichnet das Spiel im Pixel-Stil in der festen Auflösung 320 × 200.
class PyPainter extends CustomPainter {
  PyPainter(this.g, this.tick, this.scan);

  final PyGame g;
  final int tick;
  final bool scan;

  static const _ground = [C64.green, C64.orange, C64.darkGrey, C64.blue, C64.grey, C64.orange, C64.lightBlue, C64.red, C64.brown, C64.purple, C64.darkGrey, C64.grey];
  static const _top = [C64.lightGreen, C64.brown, C64.grey, C64.lightBlue, C64.lightGrey, C64.yellow, C64.white, C64.yellow, C64.orange, C64.lightBlue, C64.grey, C64.lightGrey];
  static const _rock = [C64.brown, C64.brown, C64.darkGrey, C64.darkGrey, C64.darkGrey, C64.grey, C64.lightBlue, C64.darkGrey, C64.brown, C64.darkGrey, C64.darkGrey, C64.darkGrey];

  @override
  void paint(Canvas canvas, Size size) {
    final sc = size.width / PyConst.w;
    canvas.save();
    canvas.scale(sc, sc);
    canvas.clipRect(const Rect.fromLTWH(0, 0, PyConst.w, PyConst.h));
    final p = Paint()..isAntiAlias = false;
    p.color = C64.black;
    canvas.drawRect(const Rect.fromLTWH(0, 0, PyConst.w, PyConst.h), p);

    // Sterne
    p.color = C64.darkGrey;
    for (var i = 0; i < 28; i++) {
      final sx = (i * 97 - g.scroll * (0.2 + (i % 3) * 0.1)) % PyConst.w;
      final sy = PyConst.hud + 4 + (i * 53) % 120;
      canvas.drawRect(Rect.fromLTWH(sx, sy.toDouble(), 1, 1), p);
    }

    // Gelände in Spalten
    final c0 = (g.scroll / PyConst.col).floor();
    final off = g.scroll - c0 * PyConst.col;
    const cols = PyConst.w ~/ PyConst.col + 2;
    final sec = g.section;
    final ground = _ground[sec];
    final top = _top[sec];
    final rock = _rock[sec];
    for (var i = 0; i < cols; i++) {
      final c = c0 + i;
      final x = i * PyConst.col - off;
      final gy = g.groundY(c);
      p.color = ground;
      canvas.drawRect(Rect.fromLTWH(x, gy, PyConst.col.toDouble(), PyConst.h - gy), p);
      p.color = top;
      canvas.drawRect(Rect.fromLTWH(x, gy, PyConst.col.toDouble(), 2), p);
      final ce = g.ceilAt(c);
      if (ce > 0) {
        p.color = rock;
        canvas.drawRect(Rect.fromLTWH(x, PyConst.hud, PyConst.col.toDouble(), ce.toDouble()), p);
        p.color = top;
        canvas.drawRect(Rect.fromLTWH(x, PyConst.hud + ce - 2, PyConst.col.toDouble(), 2), p);
      }
    }

    // Ziele
    for (final t in g.targets) {
      if (!t.alive) continue;
      final tx = g.screenX(t.x);
      if (tx > PyConst.w || tx + t.width < 0) continue;
      final ty = g.groundY(((g.scroll + tx) / PyConst.col).floor()) - t.height;
      final spr = switch (t.kind) {
        PyTargetKind.rocket => pyRocket,
        PyTargetKind.fuel => pyFuel,
        PyTargetKind.secret => pySecret,
        PyTargetKind.base => pyBase,
        PyTargetKind.turret => pyTurret,
        PyTargetKind.vent => pyVent,
      };
      _sprite(canvas, p, spr, tx, ty - t.rise, scale: spr == pyBase ? 3 : (t.width / spr.rows.first.length));
      if (t.kind == PyTargetKind.vent) {
        if (g.ventOn(t)) {
          for (var k = 0; k < 4; k++) {
            p.color = k.isEven ? C64.yellow : C64.orange;
            final hgt = PyGame.ventFlame * (1 - k * 0.14) - (tick % 4) * 2;
            canvas.drawRect(Rect.fromLTWH(tx + 3 + k, ty - hgt, t.width - 6 - k * 2, hgt), p);
          }
        } else if (g.ventWarn(t) && tick % 4 < 2) {
          p.color = C64.red;
          canvas.drawRect(Rect.fromLTWH(tx + 5, ty - 8, 5, 8), p);
        }
      }
      if (t.launched && t.kind == PyTargetKind.rocket) {
        p.color = tick % 4 < 2 ? C64.yellow : C64.orange;
        canvas.drawRect(Rect.fromLTWH(tx + 5, ty - t.rise + t.height, 5, 6), p);
      }
    }

    for (final e in g.enemies) {
      if (!e.alive || g.buried(e)) continue;
      switch (e.kind) {
        case PyEnemyKind.boss:
          pyDrawBoss(canvas, e, tick, g.bossMax);
        case PyEnemyKind.ufo:
          _sprite(canvas, p, pyUfo, e.x, e.y, scale: 2.7);
        case PyEnemyKind.raider:
          _sprite(canvas, p, pyRaider, e.x, e.y, scale: 2.7);
        case PyEnemyKind.hunter:
          p.color = tick % 4 < 2 ? C64.yellow : C64.orange;
          canvas.drawRect(Rect.fromLTWH(e.x + 27, e.y + 5, 8, 3), p);
          _sprite(canvas, p, pyHunter, e.x, e.y, scale: 2.7);
        case PyEnemyKind.fireball:
          p.color = C64.red;
          canvas.drawRect(Rect.fromLTWH(e.x + 22, e.y + 2, 26, 5), p);
          p.color = C64.orange;
          canvas.drawRect(Rect.fromLTWH(e.x + 22, e.y + 3, 18, 3), p);
          _sprite(canvas, p, pyFire, e.x, e.y, scale: 3);
        case PyEnemyKind.meteor:
          _sprite(canvas, p, pyMeteor, e.x, e.y, scale: 3);
          if (e.hp < 3) {
            p.color = C64.black;
            canvas.drawRect(Rect.fromLTWH(e.x + 10, e.y + 6, 2, 14), p);
            if (e.hp < 2) canvas.drawRect(Rect.fromLTWH(e.x + 10, e.y + 12, 16, 2), p);
          }
        case PyEnemyKind.satellite:
          _sprite(canvas, p, pySat, e.x, e.y, scale: 3);
          p.color = tick % 16 < 8 ? pyPowerColors[e.power] : C64.darkGrey;
          canvas.drawRect(Rect.fromLTWH(e.x + 11, e.y + 2, 5, 5), p);
          pyLetter(canvas, pyPowerLetters[e.power], e.x + 11.5, e.y + 12.5, pyPowerColors[e.power]);
        case PyEnemyKind.mine:
          _sprite(canvas, p, pyMine, e.x, e.y, scale: 2.6);
          if (tick % 20 < 10) {
            p.color = C64.yellow;
            canvas.drawRect(Rect.fromLTWH(e.x + 7, e.y + 7, 4, 4), p);
          }
      }
    }

    // Schüsse und Bomben
    p.color = C64.yellow;
    for (final s in g.shots) {
      if (s.homing) {
        p.color = tick % 4 < 2 ? C64.yellow : C64.orange;
        canvas.drawRect(Rect.fromLTWH(s.x - 6, s.y - 1, 6, 2), p);
        p.color = C64.orange;
        canvas.drawRect(Rect.fromLTWH(s.x, s.y - 2, 9, 4), p);
        p.color = C64.white;
        canvas.drawRect(Rect.fromLTWH(s.x + 9, s.y - 1, 3, 2), p);
        continue;
      }
      canvas.drawRect(Rect.fromLTWH(s.x, s.y - 1, 14, 2), p);
      canvas.drawRect(Rect.fromLTWH(s.x + 6, s.y - 2, 8, 4), Paint()..isAntiAlias = false..color = C64.white);
    }
    p.color = C64.lightRed;
    for (final s in g.enemyShots) {
      canvas.drawRect(Rect.fromCenter(center: Offset(s.x, s.y), width: 4, height: 4), p);
    }
    for (final b in g.bombs) {
      p.color = b.area ? C64.lightRed : C64.white;
      canvas.drawCircle(Offset(b.x, b.y), b.area ? 4.5 : 3, p);
    }

    // Schiff
    if (g.phase != PyPhase.dying && g.phase != PyPhase.over && (g.invuln <= 0 || tick % 6 < 3)) {
      _sprite(canvas, p, pyShip, g.shipX, g.shipY, scale: 2);
      if (g.fuel > 0) {
        p.color = tick % 4 < 2 ? C64.yellow : C64.orange;
        canvas.drawRect(Rect.fromLTWH(g.shipX - 8, g.shipY + 4, 8, 4), p);
        p.color = C64.red;
        canvas.drawRect(Rect.fromLTWH(g.shipX - 13, g.shipY + 5, 5, 2), p);
      }
    }

    // Explosionen: wachsende Kugeln mit Ring und Funken
    for (final b in g.bangs) {
      final k = (b.age / 0.6).clamp(0.0, 1.0);
      final maxR = b.big ? 34.0 : 17.0;
      final r = maxR * sqrt(k).clamp(0.15, 1.0);
      final c = Offset(b.x, b.y);
      p.color = k < 0.5 ? C64.red : C64.darkGrey;
      canvas.drawCircle(c, r, p);
      p.color = k < 0.65 ? C64.orange : C64.red;
      canvas.drawCircle(c, r * 0.8, p);
      p.color = k < 0.45 ? C64.yellow : C64.orange;
      canvas.drawCircle(c, r * 0.58, p);
      if (k < 0.3) {
        p.color = C64.white;
        canvas.drawCircle(c, r * 0.35, p);
      }
      p.color = k < 0.5 ? C64.yellow : C64.lightRed;
      for (var i = 0; i < 8; i++) {
        final ang = i * pi / 4 + (b.x * 0.37);
        final d = r * (1.15 + 0.5 * k);
        canvas.drawRect(Rect.fromCenter(center: c + Offset(cos(ang) * d, sin(ang) * d), width: 3 - k * 2, height: 3 - k * 2), p);
      }
    }

    _hud(canvas, p);
    pyBanner(canvas, g, retro: true);

    if (scan) {
      final sp = Paint()..color = const Color(0x33000000);
      for (var y = 1.0; y < PyConst.h; y += 2) {
        canvas.drawRect(Rect.fromLTWH(0, y, PyConst.w, 1), sp);
      }
    }
    canvas.restore();
  }

  void _sprite(Canvas canvas, Paint p, PySprite s, double x, double y, {double scale = 1}) {
    for (var r = 0; r < s.rows.length; r++) {
      final row = s.rows[r];
      for (var c = 0; c < row.length; c++) {
        final col = s.colors[row[c]];
        if (col == null) continue;
        p.color = col;
        canvas.drawRect(Rect.fromLTWH(x + c * scale, y + r * scale, scale + 0.5, scale + 0.5), p);
      }
    }
  }

  void _hud(Canvas canvas, Paint p) {
    p.color = C64.black;
    canvas.drawRect(const Rect.fromLTWH(0, 0, PyConst.w, PyConst.hud), p);
    pyHud(canvas, g, tick);
  }

  @override
  bool shouldRepaint(PyPainter old) => true;
}

/// Anzeige oben (Punkte, Rekord, Leben, Abschnitt, Treibstoff): in beiden Darstellungen gleich.
void pyHud(Canvas canvas, PyGame g, int tick) {
  void text(String s, double x, double y, Color c, {double size = 8}) {
    final tp = TextPainter(
      text: TextSpan(text: s, style: TextStyle(color: c, fontSize: size, fontFamily: 'monospace', fontWeight: FontWeight.bold, height: 1)),
      textDirection: TextDirection.ltr,
    )..layout();
    tp.paint(canvas, Offset(x, y));
  }

  final p = Paint()..isAntiAlias = false;
  text('PUNKTE ${g.score.toString().padLeft(6, '0')}', 4, 3, C64.white);
  text('REKORD ${g.best.toString().padLeft(6, '0')}', 112, 3, C64.lightGrey);
  text('x${g.lives}', 232, 3, C64.cyan);
  text('${g.round > 0 ? 'R${g.round + 1} ' : ''}${g.section + 1}/${PyConst.sections}', 262, 3, C64.yellow);
  if (g.powerText.isNotEmpty) text(g.powerText, 112, 11.5, C64.cyan, size: 6);
  final low = g.fuel < 25;
  p.color = C64.darkGrey;
  canvas.drawRect(const Rect.fromLTWH(4, 12, 100, 2), p);
  p.color = low && tick % 6 < 3 ? C64.red : C64.lightGreen;
  canvas.drawRect(Rect.fromLTWH(4, 12, g.fuel.clamp(0, 100).toDouble(), 2), p);
}

/// Kleiner Buchstabe als Kennzeichen eines Power-Ups.
void pyLetter(Canvas canvas, String ch, double x, double y, Color c) {
  final tp = TextPainter(
    text: TextSpan(text: ch, style: TextStyle(color: c, fontSize: 7, fontFamily: 'monospace', fontWeight: FontWeight.bold, height: 1)),
    textDirection: TextDirection.ltr,
  )..layout();
  tp.paint(canvas, Offset(x, y));
}

/// Blendet kurz den Namen des Abschnitts ein.
void pyBanner(Canvas canvas, PyGame g, {required bool retro}) {
  if (g.phase != PyPhase.playing) return;
  if (g.powerBanner > 0) {
    final a = g.powerBanner > 0.5 ? 1.0 : g.powerBanner / 0.5;
    final tp = TextPainter(
      text: TextSpan(text: 'POWER-UP: ${PyGame.powerNames[g.powerKind]}', style: TextStyle(color: pyPowerColors[g.powerKind].withValues(alpha: a), fontSize: 10, fontFamily: 'monospace', fontWeight: FontWeight.bold, height: 1)),
      textDirection: TextDirection.ltr,
    )..layout();
    tp.paint(canvas, Offset((PyConst.w - tp.width) / 2, PyConst.hud + 26));
  }
  if (g.banner <= 0) return;
  final a = g.banner > 0.5 ? 1.0 : g.banner / 0.5;
  final tp = TextPainter(
    text: TextSpan(
      text: '${g.section + 1}  ${g.sectionName.toUpperCase()}',
      style: TextStyle(color: C64.white.withValues(alpha: a), fontSize: 13, fontFamily: 'monospace', fontWeight: FontWeight.bold, height: 1, letterSpacing: retro ? 0 : 2),
    ),
    textDirection: TextDirection.ltr,
  )..layout();
  tp.paint(canvas, Offset((PyConst.w - tp.width) / 2, PyConst.hud + 8));
}

class PyrojetPage extends StatefulWidget {
  const PyrojetPage({super.key});

  @override
  State<PyrojetPage> createState() => _PyrojetPageState();
}

class _PyrojetPageState extends State<PyrojetPage> with SingleTickerProviderStateMixin {
  late PyGame _g;
  final _in = PyInput();
  final _touch = PyInput();
  final _keys = <LogicalKeyboardKey>{};
  final _focus = FocusNode();
  late final Ticker _ticker;
  Duration _last = Duration.zero;
  int _tick = 0;
  bool _paused = false;
  bool _counted = false;
  int _basesCounted = 0;

  /// Cheats; ein Flug damit zählt nicht in der Bestenliste.
  bool _god = false, _weapons = false, _cheated = false, _sheetOpen = false;

  /// Wurde schon ein Controller benutzt? Dann zeigen die Menüs ihre Auswahl.
  int _choice = 0;
  bool _levels = false;
  final _chosen = GlobalKey();
  bool _scan = false;
  double _ufoAcc = 0;

  @override
  void initState() {
    super.initState();
    _g = _newGame();
    _ticker = createTicker(_onTick)..start();
    HardwareKeyboard.instance.addHandler(_strayKey);
    unawaited(_padKeys(true));
    PyroAudio.preload();
    PyroAudio.musicStart();
  }

  PyGame _newGame() {
    final g = PyGame(seed: 7, powerSeed: Random().nextInt(1 << 30), classic: stows.pyroClassic.value, difficulty: PyDifficulty.values[stows.pyroDiff.value.clamp(0, PyDifficulty.values.length - 1)]);
    g.best = GameStats.parse(stows.gameStats.value).pyro.bestScore;
    return g;
  }

  void _setDiff(int d) {
    if (_g.phase != PyPhase.ready && _g.phase != PyPhase.over) return;
    stows.pyroDiff.value = d;
    _g = _newGame()
      ..god = _god
      ..allWeapons = _weapons;
    _counted = false;
    _basesCounted = 0;
    setState(() {});
  }

  @override
  void dispose() {
    _ticker.dispose();
    HardwareKeyboard.instance.removeHandler(_strayKey);
    unawaited(_padKeys(false));
    PyroAudio.musicStop();
    _focus.dispose();
    super.dispose();
  }

  void _onTick(Duration d) {
    final dt = _last == Duration.zero ? 0.0 : ((d - _last).inMicroseconds / 1e6).clamp(0.0, 0.05);
    _last = d;
    if (!_paused) {
      _applyKeys();
      _g.step(dt, _in);
      for (final ev in _g.takeEvents()) {
        final snd = PyroAudio.sounds[ev];
        if (snd != null) PyroAudio.sfx(snd, scale: PyroAudio.soundScale[ev] ?? 1);
        PyroAudio.rumble(ev);
      }
      _ufoAcc -= dt;
      if (_ufoAcc <= 0 && _g.ufosOnScreen && _g.phase == PyPhase.playing) {
        PyroAudio.sfx('pyro_ufo', scale: 0.45);
        _ufoAcc = 0.5;
      }
      _tick++;
      if ((_g.phase == PyPhase.over || _g.phase == PyPhase.won) && !_counted && !_cheated) {
        _counted = true;
        final s = GameStats.parse(stows.gameStats.value)..pyroDone(score: _g.score, section: _g.bestSection, bases: _g.basesDown - _basesCounted);
        _basesCounted = _g.basesDown;
        stows.gameStats.value = s.toJson();
      }
    }
    setState(() {});
  }

  void _applyKeys() {
    bool any(List<LogicalKeyboardKey> l) => l.any(_keys.contains);
    _in.left = _touch.left || any([LogicalKeyboardKey.arrowLeft, LogicalKeyboardKey.keyA]);
    _in.right = _touch.right || any([LogicalKeyboardKey.arrowRight, LogicalKeyboardKey.keyD]);
    _in.up = _touch.up || any([LogicalKeyboardKey.arrowUp, LogicalKeyboardKey.keyW]);
    _in.down = _touch.down || any([LogicalKeyboardKey.arrowDown, LogicalKeyboardKey.keyS]);
    _in.fire = _touch.fire || any([LogicalKeyboardKey.space, LogicalKeyboardKey.gameButtonA, LogicalKeyboardKey.enter, LogicalKeyboardKey.keyZ, if (_g.classic) ...[LogicalKeyboardKey.gameButtonB, LogicalKeyboardKey.keyX]]);
    _in.bomb = _touch.bomb || any([LogicalKeyboardKey.gameButtonB, LogicalKeyboardKey.keyX]);
  }

  static Future<void> _padKeys(bool on) async {
    try {
      await const MethodChannel('de.luckykvd.feder/stick').invokeMethod<Object?>('keys', {'on': on});
    } on MissingPluginException {
      // nur auf Android
    } on PlatformException {
      // ignorieren
    }
  }

  /// Fängt Controller-Tasten ab, wenn der Fokus vor dem Start woanders liegt.
  bool _strayKey(KeyEvent e) {
    if (!mounted || _focus.hasFocus || !(ModalRoute.of(context)?.isCurrent ?? false)) return false;
    final handled = _onKey(_focus, e) == KeyEventResult.handled;
    if (handled) _focus.requestFocus();
    return handled;
  }

  KeyEventResult _onKey(FocusNode n, KeyEvent e) {
    final k = e.logicalKey;
    // Lautstärke und Medientasten bleiben beim System.
    if (k.keyLabel.startsWith('Audio') || k.keyLabel.startsWith('Media')) return KeyEventResult.ignored;
    if (e is KeyDownEvent) {
      _keys.add(k);
      if (cheatCombo(_keys)) {
        unawaited(_cheats());
        return KeyEventResult.handled;
      }
      if (_menu) {
        final entries = _entries;
        final at = _choice.clamp(0, entries.length - 1);
        final side = k == LogicalKeyboardKey.arrowLeft ? -1 : (k == LogicalKeyboardKey.arrowRight ? 1 : 0);
        if (k == LogicalKeyboardKey.arrowUp || k == LogicalKeyboardKey.arrowDown) {
          setState(() => _choice = (at + (k == LogicalKeyboardKey.arrowUp ? -1 : 1)) % entries.length);
          WidgetsBinding.instance.addPostFrameCallback((_) {
            final chosen = _chosen.currentContext;
            if (chosen != null) unawaited(Scrollable.ensureVisible(chosen, alignment: 0.5));
          });
          return KeyEventResult.handled;
        }
        // Links/rechts wählt vor dem Start die Schwierigkeit, Y öffnet Ton und Rüttler.
        if (side != 0 && (_g.phase == PyPhase.ready || _g.phase == PyPhase.over)) {
          _setDiff((_g.difficulty.index + side) % PyDifficulty.values.length);
          return KeyEventResult.handled;
        }
        if (k == LogicalKeyboardKey.gameButtonY) {
          unawaited(_soundSheet());
          return KeyEventResult.handled;
        }
        if (k == LogicalKeyboardKey.gameButtonA || k == LogicalKeyboardKey.space || k == LogicalKeyboardKey.enter || k == LogicalKeyboardKey.select) {
          entries[at].$3();
          return KeyEventResult.handled;
        }
        if (k == LogicalKeyboardKey.gameButtonStart) {
          _paused ? _togglePause() : entries.first.$3();
          return KeyEventResult.handled;
        }
        if (k == LogicalKeyboardKey.gameButtonB) {
          if (_levels) {
            _showLevels(false);
          } else if (_paused) {
            _togglePause();
          } else if (_g.phase == PyPhase.won) {
            _toTitle();
          }
          return KeyEventResult.handled;
        }
      }
      if (k == LogicalKeyboardKey.gameButtonStart || k == LogicalKeyboardKey.gameButtonSelect || k == LogicalKeyboardKey.keyP) {
        _togglePause();
        return KeyEventResult.handled;
      }
    } else if (e is KeyUpEvent) {
      _keys.remove(k);
    }
    // Zurück bleibt Zurück; alle anderen Tasten gehören dem Spiel, sonst macht Android daraus „Zurück“ oder einen Klick.
    return k == LogicalKeyboardKey.goBack || k == LogicalKeyboardKey.escape ? KeyEventResult.ignored : KeyEventResult.handled;
  }

  bool get _menu => _paused || _g.phase == PyPhase.ready || _g.phase == PyPhase.over || _g.phase == PyPhase.won;

  List<(String, String, VoidCallback)> get _entries {
    final settings = ('settings', 'Einstellungen', () => unawaited(_settings()));
    final leave = ('leave', 'Verlassen', () => unawaited(Navigator.of(context).maybePop()));
    final title = ('title', 'Zum Hauptmenü', _toTitle);
    if (_levels) {
      final open = GameStats.parse(stows.gameStats.value).pyro.bestSection.clamp(1, PyConst.sections);
      return [
        for (var i = 0; i < open; i++) ('level$i', '${i + 1} · ${PyConst.sectionNames[i]}', () => _startAt(i)),
        ('back', 'Zurück', () => _showLevels(false)),
      ];
    }
    if (_paused) {
      return [('resume', 'Weiter', _togglePause), ('new', 'Neu anfangen', () {
        _togglePause();
        _restartFlight();
      }), settings, title, leave];
    }
    if (_g.phase == PyPhase.won) return [('continue', 'Weiterspielen', _continue), title, leave];
    return [
      ('start', _g.phase == PyPhase.over ? 'Noch einmal' : 'Neues Spiel', _begin),
      ('levels', 'Abschnitt wählen', () => _showLevels(true)),
      ('best', 'Bestenliste', () => unawaited(_statsSheet())),
      ('diff', 'Schwierigkeit: ${_g.difficulty.label}', () => _setDiff((_g.difficulty.index + 1) % PyDifficulty.values.length)),
      settings,
      leave,
    ];
  }

  void _showLevels(bool on) => setState(() {
    _levels = on;
    _choice = 0;
  });

  void _startAt(int section) {
    _levels = false;
    _restartFlight();
    _g.jumpTo(section);
    setState(() => _choice = 0);
  }

  void _toTitle() {
    if (_paused) _togglePause();
    _cheated = _god || _weapons;
    _g.reset();
    _counted = false;
    _basesCounted = 0;
    setState(() => _choice = 0);
  }

  Future<void> _settings() async {
    var next = '';
    await _sheet('Einstellungen', () => [
      PadRow('pyro-set-sound', 'Ton, Musik und Rüttler …', onSelect: () {
        next = 'sound';
        Navigator.of(context).pop();
      }),
      PadRow('pyro-set-view', 'Steuerung und Bild …', onSelect: () {
        next = 'view';
        Navigator.of(context).pop();
      }),
    ]);
    if (!mounted) return;
    if (next == 'sound') await _soundSheet();
    if (next == 'view') await _viewSheet();
  }

  void _restartFlight() {
    _cheated = _god || _weapons;
    _newFlight();
  }

  /// Menüblatt; das Spiel pausiert solange.
  Future<void> _sheet(String title, List<PadRow> Function() rows) async {
    if (_sheetOpen) return;
    _sheetOpen = true;
    _keys.clear();
    await showPadSheet(context, title, rows);
    _sheetOpen = false;
    if (!mounted) return;
    _keys.clear();
    _focus.requestFocus();
    setState(() {});
  }

  Future<void> _viewSheet() {
    String onOff(bool v) => v ? 'an' : 'aus';
    return _sheet('Steuerung und Bild', () => [
      PadRow('classic', _g.classic ? 'Eine Taste: Laser und Bombe' : 'Zwei Tasten: A Laser, B Bombe', onStep: (_) => _setClassic(!_g.classic)),
      PadRow('touch', 'Touch-Tasten zeigen: ${onOff(stows.pyroTouch.value)}', onStep: (_) => stows.pyroTouch.value = !stows.pyroTouch.value),
      PadRow('hd', 'Hochauflösend (HD-Retro): ${onOff(stows.pyroHd.value)}', onStep: (_) => stows.pyroHd.value = !stows.pyroHd.value),
      if (!stows.pyroHd.value) PadRow('scan', 'Zeilenraster: ${onOff(_scan)}', onStep: (_) => _scan = !_scan),
    ]);
  }

  Future<void> _statsSheet() {
    final s = GameStats.parse(stows.gameStats.value).pyro;
    return _sheet('Bestenliste', () => [
      PadRow('best', 'Rekord: ${s.bestScore} Punkte'),
      PadRow('section', 'Weitester Abschnitt: ${s.bestSection == 0 ? '–' : s.bestSection}'),
      PadRow('played', 'Flüge: ${s.played}'),
    ]);
  }

  /// Beide Sticks gedrückt: unverletzlich, alle Waffen, Abschnittsprung.
  Future<void> _cheats() async {
    if (_sheetOpen) return;
    final running = _g.phase == PyPhase.playing && !_paused;
    if (running) _togglePause();
    var target = _g.section;
    var jump = false;
    void apply() {
      if (_god || _weapons) _cheated = true;
      _g
        ..god = _god
        ..allWeapons = _weapons;
    }

    await _sheet('Cheatmenü', () => [
      PadRow('cheat-god', 'Godmode (unverletzlich, alle Waffen): ${_god ? 'an' : 'aus'}', onStep: (_) {
        _god = !_god;
        apply();
      }),
      PadRow('cheat-weapons', 'Alle Waffen: ${_weapons || _god ? 'an' : 'aus'}', onStep: (_) {
        _weapons = !_weapons;
        apply();
      }),
      PadRow('cheat-level', 'Zu Abschnitt ${target + 1}: ${PyConst.sectionNames[target]}', onStep: (d) => target = (target + d) % PyConst.sections, onSelect: () {
        jump = true;
        Navigator.of(context).pop();
      }),
    ]);
    if (!mounted) return;
    if (jump) {
      _cheated = true;
      _g.jumpTo(target);
    }
    if (_paused && (running || jump)) _togglePause();
  }

  void _continue() {
    if (_g.phase != PyPhase.won) return;
    _g.continueRun();
    _counted = false;
    setState(() {});
  }

  void _newFlight() {
    _cheated = _god || _weapons;
    _g.reset();
    _counted = false;
    _basesCounted = 0;
    _g.start();
    final s = GameStats.parse(stows.gameStats.value);
    s.pyro.played++;
    stows.gameStats.value = s.toJson();
    setState(() {});
  }

  void _begin() {
    _choice = 0;
    if (_g.phase == PyPhase.over) {
      _cheated = _god || _weapons;
      _g.reset();
      _counted = false;
      _basesCounted = 0;
    }
    if (_g.phase == PyPhase.ready) {
      _g.start();
      final s = GameStats.parse(stows.gameStats.value);
      s.pyro.played++;
      stows.gameStats.value = s.toJson();
    }
  }

  void _togglePause() {
    setState(() {
      _paused = !_paused;
      _choice = 0;
    });
    if (_paused) {
      PyroAudio.musicPause();
    } else {
      PyroAudio.musicResume();
    }
  }

  void _setClassic(bool v) {
    stows.pyroClassic.value = v;
    _g.classic = v;
    setState(() {});
  }

  Future<void> _pickMusic() async {
    try {
      final picked = await FilePicker.pickFiles(type: FileType.any);
      final f = picked == null || picked.isEmpty ? null : picked.first;
      final src = f?.path;
      if (f == null || src == null) return;
      final dir = await getApplicationSupportDirectory();
      final dot = src.lastIndexOf('.');
      final ext = dot > src.lastIndexOf('/') && dot >= 0 ? src.substring(dot) : '.mp3';
      final old = stows.pyroMusicPath.value;
      if (old.isNotEmpty) {
        try {
          await File(old).delete();
        } catch (_) {}
      }
      final dst = '${dir.path}/pyrojet_musik$ext';
      await File(src).copy(dst);
      stows.pyroMusicPath.value = dst;
      await PyroAudio.musicStart();
    } catch (_) {
      // Auswahl abgebrochen oder Datei nicht lesbar: alte Musik bleibt
    }
  }

  Future<void> _soundSheet() async {
    final pad = await PyroAudio.controllerPresent();
    if (!mounted) return;
    String onOff(bool v) => v ? 'an' : 'aus';
    PadRow volume(String id, String label, double value, ValueChanged<double> set) => PadRow(
      id,
      '$label: ${(value * 100).round()} %',
      onStep: (d) => set((value + d * 0.1).clamp(0.0, 1.0)),
      onSelect: () => set(value > 0.95 ? 0 : min(1, value + 0.1)),
    );
    await _sheet('Ton, Musik und Rüttler', () => [
      PadRow('pyro-set-music', 'Musik: ${onOff(stows.pyroMusic.value)}', onStep: (_) {
        stows.pyroMusic.value = !stows.pyroMusic.value;
        stows.pyroMusic.value ? PyroAudio.musicStart() : PyroAudio.musicStop();
      }),
      volume('pyro-vol-music', 'Lautstärke Musik', stows.pyroMusicVol.value.clamp(0.0, 1.0), (v) {
        stows.pyroMusicVol.value = v;
        PyroAudio.musicVolume();
      }),
      PadRow('pyro-music-pick', stows.pyroMusicPath.value.isEmpty ? 'Eigene Musik wählen …' : 'Eigene Musik: ${stows.pyroMusicPath.value.split('/').last}', onSelect: () => unawaited(_pickMusic())),
      if (stows.pyroMusicPath.value.isNotEmpty) PadRow('pyro-music-default', 'Zur mitgelieferten Schleife zurück', onSelect: () => unawaited(_defaultMusic())),
      PadRow('pyro-set-sfx', 'Geräusche: ${onOff(stows.pyroSfx.value)}', onStep: (_) => stows.pyroSfx.value = !stows.pyroSfx.value),
      volume('pyro-vol-sfx', 'Lautstärke Geräusche', stows.pyroSfxVol.value.clamp(0.0, 1.0), (v) {
        stows.pyroSfxVol.value = v;
        PyroAudio.sfx('pyro_bang');
      }),
      PadRow('pyro-set-rumble', 'Controller rüttelt: ${onOff(stows.pyroRumble.value)}${pad ? '' : ' (kein Controller erkannt)'}', onStep: (_) => stows.pyroRumble.value = !stows.pyroRumble.value),
      PadRow('pyro-rumble-test', 'Rüttler testen', onSelect: () => PyroAudio.rumbleNow(300, 255)),
    ]);
  }

  Future<void> _defaultMusic() async {
    final old = stows.pyroMusicPath.value;
    stows.pyroMusicPath.value = '';
    try {
      await File(old).delete();
    } catch (_) {}
    await PyroAudio.musicStart();
  }

  @override
  Widget build(BuildContext context) {
    final showPad = stows.pyroTouch.value;
    return Focus(
      focusNode: _focus,
      autofocus: true,
      onKeyEvent: _onKey,
      child: Scaffold(
        backgroundColor: C64.black,
        appBar: AppBar(
          title: const Text('Pyrojet'),
          actions: [
            IconButton(key: const Key('pyro-pause'), tooltip: _paused ? 'Weiter' : 'Pause', icon: Icon(_paused ? Icons.play_arrow : Icons.pause), onPressed: _togglePause),
            PopupMenuButton<String>(
              key: const Key('pyro-menu'),
              onCanceled: _focus.requestFocus,
              onSelected: (v) async {
                if (v == 'classic') _setClassic(true);
                if (v == 'modern') _setClassic(false);
                if (v == 'touch') stows.pyroTouch.value = !stows.pyroTouch.value;
                if (v == 'scan') _scan = !_scan;
                if (v == 'hd') stows.pyroHd.value = !stows.pyroHd.value;
                if (v.startsWith('diff')) _setDiff(int.parse(v.substring(4)));
                if (v == 'stats') await showGameStats(context);
                if (v == 'sound') await _soundSheet();
                _focus.requestFocus();
                setState(() {});
              },
              itemBuilder: (_) => [
                PopupMenuItem(value: 'classic', child: Text('${_g.classic ? '✓ ' : ''}Eine Taste: Laser und Bombe')),
                PopupMenuItem(value: 'modern', child: Text('${_g.classic ? '' : '✓ '}Zwei Tasten: A Laser, B Bombe')),
                PopupMenuItem(value: 'touch', child: Text('${stows.pyroTouch.value ? '✓ ' : ''}Touch-Tasten zeigen')),
                PopupMenuItem(value: 'hd', child: Text('${stows.pyroHd.value ? '✓ ' : ''}Hochauflösend (HD-Retro)')),
                if (!stows.pyroHd.value) PopupMenuItem(value: 'scan', child: Text('${_scan ? '✓ ' : ''}Zeilenraster')),
                for (final d in PyDifficulty.values)
                  PopupMenuItem(value: 'diff${d.index}', enabled: _g.phase == PyPhase.ready || _g.phase == PyPhase.over, child: Text('${_g.difficulty == d ? '✓ ' : ''}Schwierigkeit: ${d.label}')),
                const PopupMenuItem(value: 'sound', child: Text('Ton, Musik und Rüttler …')),
                const PopupMenuItem(value: 'stats', child: Text('Bestenliste …')),
              ],
            ),
          ],
        ),
        body: Stack(children: [LayoutBuilder(
          builder: (context, c) {
            final portrait = c.maxHeight > c.maxWidth;
            final field = _field();
            if (portrait) {
              return Column(
                children: [
                  AspectRatio(aspectRatio: PyConst.w / PyConst.h, child: field),
                  Expanded(child: _panel(showPad, true)),
                ],
              );
            }
            return Stack(
              children: [
                Center(child: AspectRatio(aspectRatio: PyConst.w / PyConst.h, child: field)),
                if (showPad) Positioned.fill(child: _panel(true, false)),
              ],
            );
          },
        ),
        // Dasselbe Menü wie in Tiefenlicht, über der ganzen Seite.
        if (_menu) Positioned.fill(child: _menuCard()),
        ]),
      ),
    );
  }

  Widget _menuCard() {
    const soft = TextStyle(color: Colors.white70);
    const bright = TextStyle(color: Colors.white);
    final r = GameStats.parse(stows.gameStats.value).pyro;
    final won = _g.phase == PyPhase.won;
    final title = _levels
        ? 'Abschnitt wählen'
        : _paused
        ? 'Pause'
        : switch (_g.phase) {
            PyPhase.won => 'SIEG! Die Festung ist gefallen',
            PyPhase.over => 'Game Over',
            _ => 'Pyrojet',
          };
    final card = GameMenuCard(
      title: title,
      texts: [
        if (won) ...[
          Text('${_g.score} Punkte', style: const TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.bold)),
          Text('Rekord ${_g.best} · ${_g.difficulty.label}', style: soft),
          const Text('Weiterspielen: schneller, mehr Gegner', style: soft),
        ] else if (_g.phase == PyPhase.over)
          Text('${_g.score} Punkte · Abschnitt ${_g.bestSection + 1} von ${PyConst.sections}', style: bright)
        else if (!_paused && !_levels)
          Text('Am Ende jedes Abschnitts wartet ein Endgegner.${r.bestScore > 0 ? '\nRekord ${r.bestScore}' : ''}', textAlign: TextAlign.center, style: soft),
      ],
      entries: _entries,
      selected: _choice,
      prefix: 'pyro-menu',
      chosen: _chosen,
    );
    return won ? KeyedSubtree(key: const Key('pyro-won'), child: card) : card;
  }

  Widget _field() {
    return GestureDetector(
      key: const Key('pyro-field'),
      behavior: HitTestBehavior.opaque,
      onTap: () {
        if (_g.phase == PyPhase.ready || _g.phase == PyPhase.over) _begin();
      },
      child: Stack(
        fit: StackFit.expand,
        children: [
          CustomPaint(painter: stows.pyroHd.value ? PyHdPainter(_g, _tick) : PyPainter(_g, _tick, _scan)),
          if (_g.phase == PyPhase.won) Positioned.fill(child: IgnorePointer(child: CustomPaint(painter: _Fireworks(_tick)))),
        ],
      ),
    );
  }

  Widget _panel(bool pad, bool portrait) {
    final best = GameStats.parse(stows.gameStats.value).pyro;
    final info = portrait
        ? Padding(
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('TREIBSTOFF', style: _mono(C64.lightGrey)),
                const SizedBox(height: 2),
                LinearProgressIndicator(value: (_g.fuel / 100).clamp(0, 1), minHeight: 10, color: _g.fuel < 25 ? C64.red : C64.lightGreen, backgroundColor: C64.darkGrey),
                const SizedBox(height: 6),
                Text('ABSCHNITT ${_g.section + 1} VON ${PyConst.sections} · ${_g.sectionName.toUpperCase()}', style: _mono(C64.yellow)),
                const SizedBox(height: 2),
                LinearProgressIndicator(value: ((_g.scroll / PyConst.col) / _g.totalCols).clamp(0, 1), minHeight: 6, color: C64.cyan, backgroundColor: C64.darkGrey),
                const SizedBox(height: 6),
                Text('${_g.difficulty.label.toUpperCase()}${_g.round > 0 ? ' · RUNDE ${_g.round + 1}' : ''}', style: _mono(C64.cyan)),
                const SizedBox(height: 2),
                Text('REKORD ${_g.best} · weitester Abschnitt ${best.bestSection == 0 ? '–' : best.bestSection}', style: _mono(C64.lightGrey)),
              ],
            ),
          )
        : const SizedBox.shrink();
    final controls = pad ? _controls() : const SizedBox.shrink();
    if (portrait) {
      return Column(children: [info, const Spacer(), controls, const SizedBox(height: 10)]);
    }
    return Align(alignment: Alignment.bottomCenter, child: Padding(padding: const EdgeInsets.only(bottom: 6), child: controls));
  }

  TextStyle _mono(Color c) => TextStyle(color: c, fontSize: 12, fontFamily: 'monospace', fontWeight: FontWeight.bold);

  Widget _controls() {
    Widget btn(Key k, IconData i, void Function(bool) set, {double size = 56, Color color = C64.darkGrey}) {
      return Listener(
        key: k,
        behavior: HitTestBehavior.opaque,
        onPointerDown: (_) => set(true),
        onPointerUp: (_) => set(false),
        onPointerCancel: (_) => set(false),
        child: Container(
          width: size,
          height: size,
          margin: const EdgeInsets.all(3),
          decoration: BoxDecoration(color: color.withValues(alpha: 0.75), borderRadius: BorderRadius.circular(10), border: Border.all(color: C64.grey, width: 2)),
          child: Icon(i, color: C64.white, size: size * 0.5),
        ),
      );
    }

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              btn(const Key('pyro-up'), Icons.keyboard_arrow_up, (v) => _touch.up = v),
              Row(mainAxisSize: MainAxisSize.min, children: [
                btn(const Key('pyro-left'), Icons.keyboard_arrow_left, (v) => _touch.left = v),
                btn(const Key('pyro-down'), Icons.keyboard_arrow_down, (v) => _touch.down = v),
                btn(const Key('pyro-right'), Icons.keyboard_arrow_right, (v) => _touch.right = v),
              ]),
            ],
          ),
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (!_g.classic) btn(const Key('pyro-bomb'), Icons.arrow_downward, (v) => _touch.bomb = v, color: C64.orange),
              btn(const Key('pyro-fire'), Icons.bolt, (v) {
                _touch.fire = v;
                if (v && (_g.phase == PyPhase.ready || _g.phase == PyPhase.over)) _begin();
              }, size: 72, color: C64.red),
            ],
          ),
        ],
      ),
    );
  }
}

/// Feuerwerk nach dem Sieg: wiederkehrende Sterne an wechselnden Stellen.
class _Fireworks extends CustomPainter {
  _Fireworks(this.tick);
  final int tick;

  @override
  void paint(Canvas canvas, Size size) {
    const colors = [C64.yellow, C64.orange, C64.cyan, C64.lightGreen, C64.red, C64.white];
    for (var burst = 0; burst < 6; burst++) {
      final time = tick + burst * 17;
      final age = (time % 80) / 80;
      final r = Random((time ~/ 80) * 31 + burst);
      final at = Offset(size.width * (0.12 + 0.76 * r.nextDouble()), size.height * (0.1 + 0.6 * r.nextDouble()));
      final reach = size.shortestSide * (0.12 + 0.16 * r.nextDouble()) * sqrt(age);
      final paint = Paint()..color = colors[r.nextInt(colors.length)].withValues(alpha: 1 - age);
      for (var i = 0; i < 18; i++) {
        final a = i * pi / 9;
        canvas.drawCircle(at + Offset(cos(a) * reach, sin(a) * reach + size.height * 0.06 * age * age), 2.6 * (1 - age) + 0.8, paint);
      }
    }
  }

  @override
  bool shouldRepaint(_Fireworks old) => old.tick != tick;
}
