import 'dart:math';

import 'package:material_ui/material_ui.dart';
import 'package:saber/data/games/tiefenlicht/tl_config.dart';
import 'package:saber/data/games/tiefenlicht/tl_game.dart';
import 'package:saber/data/games/tiefenlicht/tl_level.dart';

/// Funke oder Splitter; wird wiederverwendet statt neu angelegt.
class TlSpark {
  double x = 0, y = 0, vx = 0, vy = 0, life = 0;
  Color color = const Color(0xFFFFFFFF);
}

/// Was nur dem Bild gehört: Kamera, Funken, erkundete Karte, vorberechneter Fels.
class TlScene {
  TlScene(this.level) {
    _buildRock();
  }

  final TlLevel level;
  double camX = 0, camY = 0, shake = 0, clock = 0;
  var _placed = false;
  final sparks = List.generate(140, (_) => TlSpark(), growable: false);
  var _next = 0;
  final seen = <int>{};
  final _random = Random(7);

  static const chunk = 8;
  final _rock = <(int, int), (Path, Path)>{};

  /// Fels je Feld aus 8×8 Kacheln: rundliche Kanten, dahinter ein breiterer Moossaum.
  void _buildRock() {
    const t = TlConfig.tile;
    final jitter = Random(11);
    for (var y = 0; y < level.rows; y++) {
      for (var x = 0; x < level.cols; x++) {
        if (!level.rockTile(x, y)) continue;
        final (rim, body) = _rock.putIfAbsent((x ~/ chunk, y ~/ chunk), () => (Path(), Path()));
        final rect = Rect.fromLTWH(x * t - 0.5, y * t - 0.5, t + 1, t + 1);
        body.addRect(rect);
        rim.addRect(rect);
        for (final (dx, dy) in const [(1, 0), (-1, 0), (0, 1), (0, -1)]) {
          if (level.rockTile(x + dx, y + dy)) continue;
          for (var i = 0; i < 3; i++) {
            final along = (i + 0.5) / 3 * t - t / 2;
            final c = Offset((x + 0.5 + dx * 0.4) * t + (dy != 0 ? along : 0), (y + 0.5 + dy * 0.4) * t + (dx != 0 ? along : 0));
            final r = 5.0 + jitter.nextDouble() * 4;
            body.addOval(Rect.fromCircle(center: c, radius: r));
            rim.addOval(Rect.fromCircle(center: c, radius: r + 3));
          }
        }
      }
    }
  }

  void burst(double x, double y, Color color, int n, double speed) {
    for (var i = 0; i < n; i++) {
      final a = _random.nextDouble() * pi * 2, v = speed * (0.3 + _random.nextDouble() * 0.7);
      sparks[_next]
        ..x = x
        ..y = y
        ..vx = cos(a) * v
        ..vy = sin(a) * v
        ..life = 0.4 + _random.nextDouble() * 0.6
        ..color = color;
      _next = (_next + 1) % sparks.length;
    }
  }

  void update(TlGame g, double dt, double viewW, double viewH) {
    clock += dt;
    final tx = (g.x + g.vx * 0.35 - viewW / 2).clamp(0.0, max(0.0, level.width - viewW)).toDouble();
    final ty = (g.y + g.vy * 0.25 - viewH / 2).clamp(0.0, max(0.0, level.height - viewH)).toDouble();
    if (!_placed) {
      camX = tx;
      camY = ty;
      _placed = true;
    }
    final k = min(1.0, dt * 4);
    camX += (tx - camX) * k;
    camY += (ty - camY) * k;
    shake = max(0, shake - dt * 3);
    for (final s in sparks) {
      if (s.life <= 0) continue;
      s.life -= dt;
      s.vy += 160 * dt;
      s.x += s.vx * dt;
      s.y += s.vy * dt;
    }
    // Rotorwind.
    if (g.phase == TlPhase.flying && g.thrustNow > 0.3 && _random.nextDouble() < dt * 30) {
      final side = _random.nextBool() ? -18.0 : 18.0;
      sparks[_next]
        ..x = g.x + side
        ..y = g.y - 8
        ..vx = -g.vx * 0.2 + (_random.nextDouble() - 0.5) * 30
        ..vy = 40
        ..life = 0.35
        ..color = const Color(0x66CFEFFF);
      _next = (_next + 1) % sparks.length;
    }
    final cx = g.x ~/ TlConfig.tile, cy = g.y ~/ TlConfig.tile;
    for (var y = cy - 6; y <= cy + 6; y++) {
      for (var x = cx - 8; x <= cx + 8; x++) {
        if (x >= 0 && y >= 0 && x < level.cols && y < level.rows) seen.add(y * level.cols + x);
      }
    }
  }
}

class TlPainter extends CustomPainter {
  TlPainter(this.game, this.scene, {required this.shakeOn, required this.map}) : super();

  final TlGame game;
  final TlScene scene;
  final bool shakeOn, map;

  @override
  bool shouldRepaint(TlPainter old) => true;

  @override
  void paint(Canvas canvas, Size size) {
    final scale = size.height / TlConfig.viewHeight;
    final view = Size(size.width / scale, TlConfig.viewHeight);
    canvas
      ..save()
      ..clipRect(Offset.zero & size)
      ..scale(scale);
    _background(canvas, view);
    var ox = scene.camX, oy = scene.camY;
    if (shakeOn && scene.shake > 0) {
      ox += sin(scene.clock * 90) * scene.shake * 5;
      oy += cos(scene.clock * 77) * scene.shake * 5;
    }
    canvas.translate(-ox, -oy);
    _rock(canvas, view);
    _barriers(canvas, view);
    _wind(canvas, view);
    _gates(canvas, view);
    _places(canvas);
    _hazards(canvas);
    _depots(canvas);
    _people(canvas);
    _foes(canvas);
    _powers(canvas);
    _shots(canvas);
    if (game.phase != TlPhase.crashed) {
      _moth(canvas);
      if (game.shield > 0) {
        canvas.drawCircle(Offset(game.x, game.y), 24, Paint()..color = const Color(0xCC9B7CFF)..style = PaintingStyle.stroke..strokeWidth = 2.5);
      }
    }
    if (game.level.dark) _darkness(canvas, view, ox, oy);
    final paint = Paint();
    for (final s in scene.sparks) {
      if (s.life > 0) canvas.drawCircle(Offset(s.x, s.y), 1.8, paint..color = s.color.withValues(alpha: s.color.a * min(1, s.life * 2)));
    }
    canvas.translate(ox, oy);
    _arrow(canvas, view, ox, oy);
    canvas.restore();
    if (map) _map(canvas, size);
  }

  /// Verlauf und drei Ebenen ferner Zapfen, die sich langsamer bewegen als der Vordergrund.
  void _background(Canvas canvas, Size view) {
    canvas.drawRect(
      Offset.zero & view,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: const [Color(0xFF8FD0DE), Color(0xFF6FB3B8), Color(0xFF3F7F86)],
        ).createShader(Offset.zero & view),
    );
    for (final (depth, color, step, len) in const [(0.15, Color(0xFF5F9DA2), 130.0, 150.0), (0.3, Color(0xFF4C878D), 90.0, 110.0), (0.55, Color(0xFF3A7078), 70.0, 80.0)]) {
      final shift = scene.camX * depth, lift = scene.camY * depth * 0.4;
      final paint = Paint()..color = color;
      for (var i = (shift / step).floor() - 1; i * step - shift < view.width + step; i++) {
        final x = i * step - shift;
        final h = len * (0.5 + 0.5 * sin(i * 12.9898 + depth * 40).abs());
        canvas
          ..drawPath(Path()..moveTo(x - step * 0.5, -lift * 0.3)..quadraticBezierTo(x, h * 1.7 - lift * 0.3, x + step * 0.5, -lift * 0.3)..close(), paint)
          ..drawPath(Path()..moveTo(x, view.height)..quadraticBezierTo(x + step * 0.5, view.height - h * 1.4, x + step, view.height)..close(), paint);
      }
      // Nebelschleier zwischen den Ebenen.
      canvas.drawRect(Offset.zero & view, Paint()..color = const Color(0x107FB8A8));
    }
  }

  void _rock(Canvas canvas, Size view) {
    const size = TlConfig.tile * TlScene.chunk;
    final rim = Paint()..color = const Color(0xFF8CC152);
    final body = Paint()
      ..shader = LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: const [Color(0xFF8A6A50), Color(0xFF6B4F3E), Color(0xFF7D5E47)],
        tileMode: TileMode.mirror,
      ).createShader(const Rect.fromLTWH(0, 0, 420, 420));
    final chunks = <(Path, Path)>[];
    for (var y = (scene.camY / size).floor() - 1; y <= ((scene.camY + view.height) / size).floor() + 1; y++) {
      for (var x = (scene.camX / size).floor() - 1; x <= ((scene.camX + view.width) / size).floor() + 1; x++) {
        if (scene._rock[(x, y)] case final c?) chunks.add(c);
      }
    }
    for (final c in chunks) {
      canvas.drawPath(c.$1, rim);
    }
    for (final c in chunks) {
      canvas.drawPath(c.$2, body);
    }
  }

  Paint _glow(Offset at, double r, Color color) => Paint()..shader = RadialGradient(colors: [color, color.withValues(alpha: 0)]).createShader(Rect.fromCircle(center: at, radius: r));

  /// Sperren: gestreifte Blöcke, die man wegschießen kann.
  void _barriers(Canvas canvas, Size view) {
    const t = TlConfig.tile;
    final level = game.level;
    final block = Paint()..color = const Color(0xFFD9A62E);
    final stripe = Paint()
      ..color = const Color(0xFF4A3416)
      ..strokeWidth = 4;
    for (var y = (scene.camY / t).floor() - 1; y <= ((scene.camY + view.height) / t).floor() + 1; y++) {
      for (var x = (scene.camX / t).floor() - 1; x <= ((scene.camX + view.width) / t).floor() + 1; x++) {
        if (!level.barrierTile(x, y)) continue;
        canvas
          ..drawRect(Rect.fromLTWH(x * t + 1, y * t + 1, t - 2, t - 2), block)
          ..drawLine(Offset(x * t + 5, y * t + t - 5), Offset(x * t + t - 5, y * t + 5), stripe);
      }
    }
  }

  /// Alle sichtbaren Kacheln.
  Iterable<(int, int)> _tiles(Size view) sync* {
    const t = TlConfig.tile;
    for (var y = (scene.camY / t).floor() - 1; y <= ((scene.camY + view.height) / t).floor() + 1; y++) {
      for (var x = (scene.camX / t).floor() - 1; x <= ((scene.camX + view.width) / t).floor() + 1; x++) {
        yield (x, y);
      }
    }
  }

  /// Windkamine: wandernde Striche in Windrichtung.
  void _wind(Canvas canvas, Size view) {
    const t = TlConfig.tile;
    final line = Paint()
      ..color = const Color(0x77E8FFFF)
      ..strokeWidth = 2;
    for (final (x, y) in _tiles(view)) {
      final dir = game.level.windAt((x + 0.5) * t, (y + 0.5) * t);
      if (dir == 0) continue;
      final k = (scene.clock * 1.6 + x * 0.37 + y * 0.21) % 1;
      final from = Offset((x + 0.2 + (x * 7 % 3) * 0.3) * t, (y + (dir > 0 ? k : 1 - k)) * t);
      canvas.drawLine(from, from.translate(0, dir * 9.0), line);
    }
  }

  /// Hebetore: unten geschlossen, oben offen; vor dem Schließen blinken sie.
  void _gates(Canvas canvas, Size view) {
    const t = TlConfig.tile;
    final warn = game.gateWarning && (scene.clock * 8).floor().isEven;
    for (final (x, y) in _tiles(view)) {
      if (!game.level.gateTile(x, y)) continue;
      final rect = Rect.fromLTWH(x * t + 3, y * t, t - 6, t);
      if (game.level.gatesClosed) {
        canvas
          ..drawRect(rect, Paint()..color = const Color(0xFF7D8793))
          ..drawRect(Rect.fromLTWH(x * t + 3, y * t + t / 2 - 2, t - 6, 4), Paint()..color = const Color(0xFF3B424A));
      } else {
        canvas.drawRect(rect, Paint()..color = warn ? const Color(0x88FF5A3C) : const Color(0x22C8D2DC));
      }
    }
  }

  void _hazards(Canvas canvas) {
    final stone = Paint()..color = const Color(0xFFCBB89A);
    for (final d in game.drips) {
      if (d.gone) continue;
      final x = d.x + (d.shake > 0 ? sin(scene.clock * 70) * 2.5 : 0);
      canvas.drawPath(
        Path()
          ..moveTo(x - 7, d.y - 10)
          ..lineTo(x + 7, d.y - 10)
          ..lineTo(x, d.y + 13)
          ..close(),
        stone,
      );
    }
    for (final q in game.spores) {
      if (!q.alive) continue;
      final at = Offset(q.x, q.y);
      canvas
        ..drawRect(Rect.fromLTWH(at.dx - 3, at.dy - 4, 6, 12), Paint()..color = const Color(0xFFE8DCC0))
        ..drawArc(Rect.fromCircle(center: at.translate(0, -3), radius: 11), pi, pi, true, Paint()..color = const Color(0xFF9C4FB8));
      if (game.sporing) {
        final centre = at.translate(0, -26);
        canvas.drawCircle(centre, TlConfig.sporeRadius, _glow(centre, TlConfig.sporeRadius, const Color(0x99C86BE0)));
        for (var i = 0; i < 10; i++) {
          final a = i * 2.4 + scene.clock, r = (i * 13 + scene.clock * 20) % TlConfig.sporeRadius;
          canvas.drawCircle(centre.translate(cos(a) * r, sin(a) * r), 2, Paint()..color = const Color(0xCCF0B8FF));
        }
      }
    }
  }

  /// Dunkelheit unter der Erde: nur Scheinwerfer und Leuchtendes schneiden Löcher hinein.
  void _darkness(Canvas canvas, Size view, double ox, double oy) {
    final area = Rect.fromLTRB(ox - 8, max(oy - 8, TlConfig.ghostDepth - 5 * TlConfig.tile), ox + view.width + 8, oy + view.height + 8);
    if (area.height <= 0) return;
    canvas
      ..saveLayer(area, Paint())
      ..drawRect(area, Paint()..color = const Color(0xF2030608));
    final cut = Paint()..blendMode = BlendMode.dstOut;
    void hole(Offset at, double r, [double strength = 1]) =>
        canvas.drawCircle(at, r, cut..shader = RadialGradient(colors: [Color.fromRGBO(0, 0, 0, strength), const Color(0x00000000)], stops: const [0.5, 1]).createShader(Rect.fromCircle(center: at, radius: r)));
    final me = Offset(game.x, game.y);
    hole(me, 90);
    for (var i = 1; i <= 3; i++) {
      hole(me.translate(game.facing * 62.0 * i, 0), 42.0 + i * 12, 0.95);
    }
    for (final pad in game.level.pads) {
      hole(Offset(pad.x, pad.y - 8), 60, 0.85);
    }
    for (final s in game.enemyShots) {
      hole(Offset(s.x, s.y), 22);
    }
    for (final s in game.shots) {
      hole(Offset(s.x, s.y), 30, 0.9);
    }
    canvas.restore();
  }

  /// Tankstationen mit Zapfsäule, die Basis mit eigener Farbe.
  void _places(Canvas canvas) {
    final level = game.level;
    for (final pad in level.pads) {
      final base = (pad.x - level.start.x).abs() < 1 && (pad.y - level.start.y - TlConfig.mothRadius).abs() < 1;
      final used = game.lastPad == pad;
      final at = Offset(pad.x, pad.y);
      canvas
        ..drawRect(Rect.fromLTWH(at.dx - TlConfig.padHalf, at.dy - 1, TlConfig.padHalf * 2, 8), Paint()..color = base ? const Color(0xFF7FE0FF) : const Color(0xFFE5E9EE))
        ..drawRect(Rect.fromLTWH(at.dx - TlConfig.padHalf, at.dy + 7, TlConfig.padHalf * 2, 3), Paint()..color = const Color(0xFF39424B))
        ..drawRect(Rect.fromLTWH(at.dx + 26, at.dy - 22, 12, 21), Paint()..color = const Color(0xFFD14545))
        ..drawRect(Rect.fromLTWH(at.dx + 28, at.dy - 19, 8, 6), Paint()..color = used ? const Color(0xFF8CFF9A) : const Color(0xFFFFFFFF));
    }
    if (level.plant case final plant?) {
      if (level.boss) {
        _bossBody(canvas, Offset(plant.x, plant.y));
      } else if (game.plantDestroyed) {
        _plant(canvas, Offset(plant.x, plant.y));
      } else {
        // Wächter: der Endgegner in kleiner Ausführung.
        final k = game.plantSize / TlConfig.bossRadius;
        canvas.save();
        canvas.translate(plant.x, plant.y);
        canvas.scale(k);
        _bossBody(canvas, Offset.zero);
        canvas.restore();
      }
    }
  }

  /// Die Bohranlage: Gestell mit drehendem Rad; der Schild verschwindet, wenn niemand mehr wartet.
  void _plant(Canvas canvas, Offset at) {
    const r = TlConfig.plantRadius;
    if (game.plantDestroyed) {
      canvas.drawOval(Rect.fromCenter(center: at.translate(0, r - 5), width: r * 2.4, height: 10), Paint()..color = const Color(0xFF2B2B2B));
      for (var i = 0; i < 6; i++) {
        final k = (scene.clock * 0.7 + i / 6) % 1;
        canvas.drawCircle(at.translate(sin(i * 2.1) * 16, r - 10 - k * 60), 5 + k * 9, Paint()..color = Color.fromRGBO(60, 60, 60, 0.7 * (1 - k)));
      }
      return;
    }
    final steel = Paint()..color = const Color(0xFF55606B);
    canvas
      ..drawRRect(RRect.fromRectAndRadius(Rect.fromCenter(center: at.translate(0, 6), width: r * 2, height: r * 1.4), const Radius.circular(4)), steel)
      ..drawRect(Rect.fromCenter(center: at.translate(0, -r + 4), width: 10, height: 16), steel)
      ..save()
      ..translate(at.dx, at.dy + 4)
      ..rotate(scene.clock * 3);
    for (var i = 0; i < 4; i++) {
      canvas
        ..drawRect(const Rect.fromLTWH(-2.5, -13, 5, 26), Paint()..color = const Color(0xFFE0A030))
        ..rotate(pi / 4);
    }
    canvas
      ..restore()
      ..drawCircle(at.translate(0, 4), 5, Paint()..color = const Color(0xFFD14545))
      ..drawRect(Rect.fromLTWH(at.dx - r, at.dy - r - 14, r * 2, 4), Paint()..color = const Color(0x88000000))
      ..drawRect(Rect.fromLTWH(at.dx - r, at.dy - r - 14, r * 2 * max(0, game.plantHp) / TlConfig.plantHits, 4), Paint()..color = const Color(0xFFFF6A4A));
    if (game.shielded) {
      canvas.drawCircle(
        at,
        r + 10 + sin(scene.clock * 4) * 2,
        Paint()
          ..color = const Color(0xCC8FE8FF)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.5,
      );
    }
  }

  /// Der Schlund: ein Maul im Fels, das vor dem Spucken aufreißt.
  void _bossBody(Canvas canvas, Offset at) {
    const r = TlConfig.bossRadius;
    if (game.plantDestroyed) {
      canvas.drawOval(Rect.fromCenter(center: at.translate(0, r - 6), width: r * 2.4, height: 14), Paint()..color = const Color(0xFF2B1B24));
      return;
    }
    final open = game.bossWarn > 0 ? 18.0 : 7 + sin(scene.clock * 3) * 3;
    canvas
      ..drawCircle(at, r, Paint()..color = const Color(0xFF5A2438))
      ..drawOval(Rect.fromCenter(center: at.translate(0, 6), width: r * 1.4, height: open * 2), Paint()..color = const Color(0xFF16060C));
    final tooth = Paint()..color = const Color(0xFFF2E8D0);
    for (var i = -2; i <= 2; i++) {
      final x = at.dx + i * 8;
      canvas.drawPath(Path()..moveTo(x - 3, at.dy + 6 - open)..lineTo(x + 3, at.dy + 6 - open)..lineTo(x, at.dy + 14 - open)..close(), tooth);
    }
    for (final dx in const [-12.0, 12.0]) {
      canvas.drawCircle(at.translate(dx, -16), 4.5, Paint()..color = game.bossWarn > 0 ? const Color(0xFFFFFFFF) : const Color(0xFFFFC21A));
    }
    canvas
      ..drawRect(Rect.fromLTWH(at.dx - r, at.dy - r - 14, r * 2, 5), Paint()..color = const Color(0x88000000))
      ..drawRect(Rect.fromLTWH(at.dx - r, at.dy - r - 14, r * 2 * max(0, game.plantHp) / game.plantMax, 5), Paint()..color = const Color(0xFFFF6A4A));
    if (game.shielded) {
      canvas.drawCircle(at, r + 10 + sin(scene.clock * 4) * 2, Paint()..color = const Color(0xCC8FE8FF)..style = PaintingStyle.stroke..strokeWidth = 2.5);
    }
  }

  void _depots(Canvas canvas) {
    for (final d in game.level.depots) {
      final box = Rect.fromCenter(center: Offset(d.x, d.y), width: 22, height: 16);
      canvas
        ..drawRRect(RRect.fromRectAndRadius(box, const Radius.circular(3)), Paint()..color = const Color(0xFF6B7F3A))
        ..drawRRect(RRect.fromRectAndRadius(box, const Radius.circular(3)), Paint()..color = const Color(0xFFD7E89A)..style = PaintingStyle.stroke..strokeWidth = 1.5);
      for (final dx in const [-5.0, 0.0, 5.0]) {
        canvas.drawRRect(RRect.fromRectAndRadius(Rect.fromCenter(center: Offset(d.x + dx, d.y), width: 3, height: 9), const Radius.circular(1.5)), Paint()..color = const Color(0xFFFFD36B));
      }
    }
  }

  void _people(Canvas canvas) {
    for (final p in game.people) {
      if (!p.waiting) continue;
      // Winken, damit man sie sieht.
      final wave = sin(scene.clock * 6 + p.at.x);
      final skin = Paint()..color = const Color(0xFFFFD2A8);
      final suit = Paint()
        ..color = const Color(0xFFE5483B)
        ..strokeWidth = 2.6
        ..strokeCap = StrokeCap.round;
      final at = Offset(p.at.x, p.at.y);
      canvas
        ..drawCircle(at.translate(0, -6), 3.6, skin)
        ..drawLine(at.translate(0, -3), at.translate(0, 3), suit)
        ..drawLine(at.translate(0, -1), at.translate(-5, -3 - wave * 4), suit)
        ..drawLine(at.translate(0, -1), at.translate(5, -3 + wave * 4), suit)
        ..drawLine(at.translate(0, 3), at.translate(-2.5, 8), suit)
        ..drawLine(at.translate(0, 3), at.translate(2.5, 8), suit);
    }
  }

  void _foes(Canvas canvas) {
    for (final f in game.foes) {
      if (!f.alive) continue;
      final at = Offset(f.x, f.y);
      final blink = f.warn > 0 && (f.warn * 12).floor().isEven;
      final eye = Paint()..color = blink ? const Color(0xFFFFFFFF) : const Color(0xFFFF3B30);
      switch (f.kind) {
        case TlFoeKind.turret:
          final angle = atan2(min(0, game.y - f.y), game.x - f.x);
          canvas
            ..drawLine(at.translate(0, -4), at.translate(cos(angle) * 18, -4 + sin(angle) * 18), Paint()..color = const Color(0xFF3B3F45)..strokeWidth = 5)
            ..drawArc(Rect.fromCircle(center: at.translate(0, 8), radius: 14), pi, pi, true, Paint()..color = const Color(0xFF6B7480))
            ..drawCircle(at.translate(0, 1), 3.5, eye);
        case TlFoeKind.ghost:
          final a = 0.35 + 0.3 * sin(scene.clock * 7).abs();
          final body = Paint()..color = Color.fromRGBO(225, 240, 255, a);
          canvas
            ..drawOval(Rect.fromCenter(center: at, width: 28, height: 22), body)
            ..drawRect(Rect.fromLTWH(at.dx - (f.dir > 0 ? 26 : -14), at.dy - 3, 12, 5), body)
            ..drawRect(Rect.fromCenter(center: at.translate(0, -15), width: 22 + 14 * cos(scene.clock * 50).abs(), height: 3), body)
            ..drawCircle(at.translate(f.dir * 5, -2), 4, eye);
        case TlFoeKind.tank:
          canvas
            ..drawLine(at.translate(0, -4), at.translate(f.dir * 12, -14), Paint()..color = const Color(0xFF2F3B26)..strokeWidth = 5)
            ..drawRRect(RRect.fromRectAndRadius(Rect.fromCenter(center: at.translate(0, 1), width: 28, height: 10), const Radius.circular(3)), Paint()..color = const Color(0xFF5C7440))
            ..drawRRect(RRect.fromRectAndRadius(Rect.fromCenter(center: at.translate(0, 7), width: 32, height: 6), const Radius.circular(3)), Paint()..color = const Color(0xFF26261F))
            ..drawCircle(at.translate(0, -2), 3.5, eye);
        case TlFoeKind.mine:
          final bob = at.translate(0, sin(scene.clock * 2 + f.x) * 2);
          final spike = Paint()..color = const Color(0xFF2B2F36)..strokeWidth = 2.5;
          for (var i = 0; i < 8; i++) {
            canvas.drawLine(bob, bob.translate(cos(i * pi / 4) * 12, sin(i * pi / 4) * 12), spike);
          }
          canvas
            ..drawCircle(bob, 7, Paint()..color = const Color(0xFF4A515C))
            ..drawCircle(bob, 2.5, eye);
        case TlFoeKind.drone:
          canvas
            ..drawCircle(at, f.radius, Paint()..color = const Color(0xFF5B4A78))
            ..drawCircle(at, 5, eye)
            ..drawOval(Rect.fromCenter(center: at, width: 38, height: 9), Paint()..color = const Color(0xFFB7A6DA)..style = PaintingStyle.stroke..strokeWidth = 2);
        case TlFoeKind.bat:
          final flap = f.awake ? sin(scene.clock * 20 + f.x) * 7 : 3.0;
          final wing = Paint()..color = const Color(0xFF2E2238);
          canvas
            ..drawPath(Path()..moveTo(at.dx, at.dy)..lineTo(at.dx - 15, at.dy - flap)..lineTo(at.dx - 6, at.dy + 4)..close(), wing)
            ..drawPath(Path()..moveTo(at.dx, at.dy)..lineTo(at.dx + 15, at.dy - flap)..lineTo(at.dx + 6, at.dy + 4)..close(), wing)
            ..drawCircle(at, 5, wing)
            ..drawCircle(at.translate(-2, -1), 1.2, eye)
            ..drawCircle(at.translate(2, -1), 1.2, eye);
      }
    }
  }

  /// Power-Up-Kapseln mit ihrem Zeichen.
  void _powers(Canvas canvas) {
    for (final p in game.powers) {
      final at = Offset(p.x, p.y + sin(scene.clock * 4) * 3);
      final color = const [Color(0xFF39D6E8), Color(0xFF9B7CFF), Color(0xFF8CFF6A), Color(0xFFFF6A8A), Color(0xFFFFD36B)][p.kind.index];
      canvas
        ..drawCircle(at, 20, _glow(at, 20, color.withValues(alpha: 0.7)))
        ..drawCircle(at, 9, Paint()..color = color);
      final text = TextPainter(
        text: TextSpan(text: const ['S', 'O', 'T', '+', 'M'][p.kind.index], style: const TextStyle(color: Color(0xFF101820), fontSize: 12, fontWeight: FontWeight.w900)),
        textDirection: TextDirection.ltr,
      )..layout();
      text
        ..paint(canvas, at - Offset(text.width / 2, text.height / 2))
        ..dispose();
    }
  }

  void _shots(Canvas canvas) {
    final bolt = Paint()
      ..color = const Color(0xFFFFF27A)
      ..strokeWidth = 3
      ..strokeCap = StrokeCap.round;
    for (final s in game.shots) {
      if (s.bomb) {
        canvas
          ..drawCircle(Offset(s.x, s.y), 5.5, Paint()..color = const Color(0xFF222222))
          ..drawCircle(Offset(s.x, s.y - 6), 2, bolt);
      } else {
        canvas.drawLine(Offset(s.x, s.y), Offset(s.x - s.vx.sign * 10, s.y), bolt);
      }
    }
    for (final s in game.enemyShots) {
      final at = Offset(s.x, s.y);
      canvas
        ..drawCircle(at, 9, _glow(at, 9, const Color(0xCCFF5030)))
        ..drawCircle(at, 3.5, Paint()..color = const Color(0xFFFF2A10));
    }
  }

  /// Pfeil am Bildrand zum nächsten Ziel, solange es nicht zu sehen ist.
  void _arrow(Canvas canvas, Size view, double ox, double oy) {
    final goal = game.goal;
    final target = Offset(goal.x - ox, goal.y - oy);
    if ((Offset.zero & view).deflate(20).contains(target)) return;
    final centre = Offset(view.width / 2, view.height / 2);
    final d = target - centre;
    final k = min((view.width / 2 - 26) / max(1, d.dx.abs()), (view.height / 2 - 26) / max(1, d.dy.abs()));
    final at = centre + d * k;
    canvas
      ..save()
      ..translate(at.dx, at.dy)
      ..rotate(d.direction)
      ..drawPath(Path()..moveTo(14, 0)..lineTo(-8, -10)..lineTo(-3, 0)..lineTo(-8, 10)..close(), Paint()..color = const Color(0xFFFFE14D))
      ..restore();
  }

  /// Die Motte: rundlicher Rumpf, zwei kippende Rotoren, Scheinwerfer.
  void _moth(Canvas canvas) {
    canvas
      ..save()
      ..translate(game.x, game.y)
      ..rotate(game.tilt * TlConfig.tiltShow);
    // Bordkanone zeigt, wohin geschossen wird.
    canvas.drawRect(Rect.fromLTWH(game.facing > 0 ? 8 : -20, 2, 12, 4), Paint()..color = const Color(0xFF39424B));
    final arm = Paint()..color = const Color(0xFF7D8A96)..strokeWidth = 3;
    for (final side in const [-1.0, 1.0]) {
      canvas.drawLine(Offset(side * 9, -3), Offset(side * 19, -9), arm);
      canvas
        ..save()
        ..translate(side * 19, -10)
        ..rotate(game.tilt * 0.8);
      final blade = 13 * cos(scene.clock * 55 + side).abs() + 4;
      canvas
        ..drawOval(Rect.fromCenter(center: const Offset(0, -3), width: blade * 2, height: 4), Paint()..color = const Color(0xAACFEFFF))
        ..drawRRect(RRect.fromRectAndRadius(Rect.fromCenter(center: Offset.zero, width: 7, height: 7), const Radius.circular(3)), Paint()..color = const Color(0xFF5C6B78))
        ..restore();
    }
    const body = Rect.fromLTWH(-14, -12, 28, 25);
    canvas
      ..drawOval(body, Paint()..shader = const RadialGradient(center: Alignment(-0.4, -0.5), colors: [Color(0xFFFFE2A8), Color(0xFFD9853B), Color(0xFF7A3E20)]).createShader(body))
      ..drawCircle(const Offset(0, -1), 6, Paint()..color = const Color(0xFF1C2B3A))
      ..drawCircle(const Offset(-2, -3), 2, Paint()..color = const Color(0xFF9FE3FF))
      ..drawLine(const Offset(-7, 12), const Offset(-10, 16), arm)
      ..drawLine(const Offset(7, 12), const Offset(10, 16), arm)
      ..restore();
  }

  void _map(Canvas canvas, Size size) {
    final level = game.level;
    final cell = min(size.width * 0.8 / level.cols, size.height * 0.7 / level.rows);
    final origin = Offset((size.width - level.cols * cell) / 2, (size.height - level.rows * cell) / 2);
    canvas.drawRect((origin & Size(level.cols * cell, level.rows * cell)).inflate(10), Paint()..color = const Color(0xE6070D12));
    final air = Paint()..color = const Color(0xFF4F8A7A);
    for (final i in scene.seen) {
      final x = i % level.cols, y = i ~/ level.cols;
      if (!level.rockTile(x, y)) canvas.drawRect(Rect.fromLTWH(origin.dx + x * cell, origin.dy + y * cell, cell + 0.5, cell + 0.5), air);
    }
    void dot(double x, double y, Color c, double r) => canvas.drawCircle(origin + Offset(x / TlConfig.tile * cell, y / TlConfig.tile * cell), r, Paint()..color = c);
    for (final p in level.pads) {
      dot(p.x, p.y, const Color(0xFFE5E9EE), cell * 0.8);
    }
    for (final d in level.depots) {
      dot(d.x, d.y, const Color(0xFFD7E89A), cell * 0.7);
    }
    for (final p in game.people) {
      if (p.waiting) dot(p.at.x, p.at.y, const Color(0xFFFF5A4A), cell * 0.8);
    }
    if (level.plant case final plant? when !game.plantDestroyed) dot(plant.x, plant.y, const Color(0xFFE0A030), cell * 1.2);
    dot(level.start.x, level.start.y, const Color(0xFF7FE0FF), cell);
    dot(game.x, game.y, const Color(0xFFFFFFFF), cell * 0.8);
  }
}
