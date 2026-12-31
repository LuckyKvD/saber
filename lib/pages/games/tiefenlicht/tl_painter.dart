import 'dart:math';

import 'package:flutter/material.dart' show Colors;
import 'package:flutter/rendering.dart';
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
        if (!level.solidTile(x, y)) continue;
        final (rim, body) = _rock.putIfAbsent((x ~/ chunk, y ~/ chunk), () => (Path(), Path()));
        final rect = Rect.fromLTWH(x * t - 0.5, y * t - 0.5, t + 1, t + 1);
        body.addRect(rect);
        rim.addRect(rect);
        for (final (dx, dy) in const [(1, 0), (-1, 0), (0, 1), (0, -1)]) {
          if (level.solidTile(x + dx, y + dy)) continue;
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
    _places(canvas);
    _cores(canvas);
    if (game.phase != TlPhase.crashed) _moth(canvas);
    final paint = Paint();
    for (final s in scene.sparks) {
      if (s.life > 0) canvas.drawCircle(Offset(s.x, s.y), 1.8, paint..color = s.color.withValues(alpha: s.color.a * min(1, s.life * 2)));
    }
    canvas.translate(ox, oy);
    _darkness(canvas, view, ox, oy);
    _dust(canvas, view, ox, oy);
    canvas.restore();
    if (map) _map(canvas, size);
  }

  /// Verlauf und drei Ebenen ferner Zapfen, die sich langsamer bewegen als der Vordergrund.
  void _background(Canvas canvas, Size view) {
    canvas.drawRect(
      Offset.zero & view,
      Paint()..shader = const LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0xFF10262B), Color(0xFF1B3A34), Color(0xFF0C1A1C)]).createShader(Offset.zero & view),
    );
    for (final (depth, color, step, len) in const [(0.15, Color(0xFF1F403C), 130.0, 150.0), (0.3, Color(0xFF173330), 90.0, 110.0), (0.55, Color(0xFF10272A), 70.0, 80.0)]) {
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
    final rim = Paint()..color = const Color(0xFF4E7A45);
    final body = Paint()..shader = const LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [Color(0xFF3A3440), Color(0xFF221F2A), Color(0xFF38303A)], tileMode: TileMode.mirror).createShader(const Rect.fromLTWH(0, 0, 420, 420));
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

  void _places(Canvas canvas) {
    final level = game.level;
    final start = Offset(level.start.x, level.start.y);
    canvas.drawRRect(RRect.fromRectAndRadius(Rect.fromCenter(center: start.translate(0, 13), width: 52, height: 7), const Radius.circular(3)), Paint()..color = const Color(0xFF7FA8B8));
    for (var i = 0; i < level.towers.length; i++) {
      final at = Offset(level.towers[i].x, level.towers[i].y);
      final on = game.lit.contains(i);
      final stone = Paint()..color = const Color(0xFF8A7F72);
      canvas
        ..drawPath(Path()..moveTo(at.dx - 13, at.dy + 16)..lineTo(at.dx - 7, at.dy - 8)..lineTo(at.dx + 7, at.dy - 8)..lineTo(at.dx + 13, at.dy + 16)..close(), stone)
        ..drawRect(Rect.fromCenter(center: at.translate(0, -17), width: 18, height: 17), Paint()..color = const Color(0xFF4B4238))
        ..drawRect(Rect.fromCenter(center: at.translate(0, -17), width: 11, height: 11), Paint()..color = on ? const Color(0xFFFFD36B) : const Color(0xFF26313A))
        ..drawPath(Path()..moveTo(at.dx - 12, at.dy - 25)..lineTo(at.dx, at.dy - 37)..lineTo(at.dx + 12, at.dy - 25)..close(), stone);
      if (on) canvas.drawCircle(at.translate(0, -17), 40, _glow(at.translate(0, -17), 40, const Color(0x99FFC14D)));
    }
    for (final q in level.springs) {
      final at = Offset(q.x, q.y + 12);
      canvas.drawOval(Rect.fromCenter(center: at, width: 46, height: 12), Paint()..color = const Color(0xFF3FB6C9));
      for (var i = 0; i < 5; i++) {
        final k = (scene.clock * 0.6 + i / 5) % 1;
        canvas.drawCircle(at.translate(sin(i * 2.4 + scene.clock) * 12, -k * 40), 2 + k * 3, Paint()..color = Color.fromRGBO(190, 240, 255, 0.6 * (1 - k)));
      }
    }
    for (final s in level.secrets) {
      if (game.secretFound) continue;
      final at = Offset(s.x, s.y + sin(scene.clock * 2) * 3);
      canvas
        ..drawCircle(at, 18, _glow(at, 18, const Color(0x88C9A7FF)))
        ..drawPath(Path()..moveTo(at.dx, at.dy - 8)..lineTo(at.dx + 6, at.dy)..lineTo(at.dx, at.dy + 8)..lineTo(at.dx - 6, at.dy)..close(), Paint()..color = const Color(0xFFE5D4FF));
    }
    final exit = Offset(level.exit.x, level.exit.y);
    final open = game.allLit;
    canvas.drawOval(Rect.fromCenter(center: exit, width: 40, height: 56), Paint()..color = open ? const Color(0xFFBFF6E0) : const Color(0xFF151B22));
    canvas.drawOval(Rect.fromCenter(center: exit, width: 40, height: 56), Paint()..color = const Color(0xFF8A7F72)..style = PaintingStyle.stroke..strokeWidth = 5);
    if (open) canvas.drawCircle(exit, 55, _glow(exit, 55, const Color(0x8890FFD0)));
  }

  void _cores(Canvas canvas) {
    if (game.carried case final c?) {
      canvas.drawLine(Offset(game.x, game.y + 8), Offset(c.x, c.y), Paint()..color = const Color(0xFFD8CFC0)..strokeWidth = 1.6);
    }
    for (final c in game.cores) {
      if (c.delivered) continue;
      final at = Offset(c.x, c.y);
      final pulse = 1 + sin(scene.clock * 3 + c.home.x) * 0.08;
      canvas
        ..drawCircle(at, 26 * pulse, _glow(at, 26 * pulse, const Color(0xAAFF8A2A)))
        ..drawCircle(at, TlConfig.coreRadius, Paint()..color = Color.lerp(const Color(0xFF8A3B22), const Color(0xFFFF9A3C), c.health)!)
        ..drawCircle(at.translate(-2.5, -2.5), 3.5, Paint()..color = const Color(0xFFFFF0B0));
      // Risse zeigen, wie angeschlagen er ist.
      final crack = Paint()..color = const Color(0xFF3A1A10)..strokeWidth = 1.2;
      if (c.health < 0.7) canvas.drawLine(at.translate(-6, 1), at.translate(1, -2), crack);
      if (c.health < 0.4) canvas.drawLine(at.translate(0, -1), at.translate(4, 7), crack);
    }
  }

  /// Die Motte: rundlicher Rumpf, zwei kippende Rotoren, Scheinwerfer.
  void _moth(Canvas canvas) {
    canvas
      ..save()
      ..translate(game.x, game.y)
      ..rotate(game.tilt * 0.5);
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
    final lamp = Offset(game.x + cos(game.aim) * 13, game.y + 4 + sin(game.aim) * 9);
    canvas.drawCircle(lamp, 3, Paint()..color = game.bright ? const Color(0xFFFFFBE0) : const Color(0xFF9A957A));
  }

  /// Dunkelheit mit ausgestanzten Lichtern.
  void _darkness(Canvas canvas, Size view, double ox, double oy) {
    final all = Offset.zero & view;
    canvas.saveLayer(all, Paint());
    canvas.drawRect(all, Paint()..color = const Color(0xEB03070C));
    void hole(double x, double y, double r, [double strength = 1]) {
      final at = Offset(x - ox, y - oy);
      if (at.dx < -r || at.dy < -r || at.dx > view.width + r || at.dy > view.height + r) return;
      canvas.drawCircle(
        at,
        r,
        Paint()
          ..blendMode = BlendMode.dstOut
          ..shader = RadialGradient(colors: [Colors.black.withValues(alpha: strength), Colors.black.withValues(alpha: strength * 0.75), Colors.black.withValues(alpha: 0)], stops: const [0, 0.55, 1]).createShader(Rect.fromCircle(center: at, radius: r)),
      );
    }

    final level = game.level;
    hole(level.start.x, level.start.y, 130, 0.85);
    for (var i = 0; i < level.towers.length; i++) {
      final t = level.towers[i];
      game.lit.contains(i) ? hole(t.x, t.y - 16, 330) : hole(t.x, t.y - 16, 46, 0.5);
    }
    for (final q in level.springs) {
      hole(q.x, q.y, 90, 0.6);
    }
    for (final s in level.secrets) {
      if (!game.secretFound) hole(s.x, s.y, 40, 0.5);
    }
    hole(level.exit.x, level.exit.y, game.allLit ? 190 : 60, game.allLit ? 1 : 0.4);
    for (final c in game.cores) {
      if (!c.delivered) hole(c.x, c.y, 70, 0.8);
    }
    if (game.phase != TlPhase.crashed) {
      hole(game.x, game.y, game.bright ? 95 : 60, 0.85);
      final at = Offset(game.x - ox, game.y - oy);
      final long = game.bright ? 290.0 : 150.0;
      final half = game.bright ? 0.48 : 0.34;
      for (final (spread, strength) in [(half * 1.35, 0.45), (half, 0.9)]) {
        canvas.drawPath(
          Path()
            ..moveTo(at.dx, at.dy)
            ..arcTo(Rect.fromCircle(center: at, radius: long), game.aim - spread, spread * 2, false)
            ..close(),
          Paint()
            ..blendMode = BlendMode.dstOut
            ..shader = RadialGradient(colors: [Colors.black.withValues(alpha: strength), Colors.black.withValues(alpha: strength * 0.8), Colors.black.withValues(alpha: 0)], stops: const [0, 0.6, 1]).createShader(Rect.fromCircle(center: at, radius: long)),
        );
      }
    }
    canvas.restore();
    // Warmer Schimmer um entzündete Türme.
    for (final i in game.lit) {
      final at = Offset(level.towers[i].x - ox, level.towers[i].y - 16 - oy);
      canvas.drawCircle(at, 200, _glow(at, 200, const Color(0x22FFB347))..blendMode = BlendMode.plus);
    }
  }

  /// Staub, der nur im Lichtkegel zu sehen ist.
  void _dust(Canvas canvas, Size view, double ox, double oy) {
    final paint = Paint();
    final long = game.bright ? 270.0 : 140.0;
    for (var i = 0; i < 90; i++) {
      final x = (i * 137.0 + sin(scene.clock * 0.4 + i) * 20 - ox * 0.9) % view.width;
      final y = (i * 71.0 + scene.clock * (4 + i % 5) - oy * 0.9) % view.height;
      final dx = x - (game.x - ox), dy = y - (game.y - oy);
      final d = sqrt(dx * dx + dy * dy);
      var diff = (atan2(dy, dx) - game.aim) % (2 * pi);
      if (diff > pi) diff = 2 * pi - diff;
      if (d > long || diff > 0.45) continue;
      canvas.drawCircle(Offset(x, y), 0.8 + i % 3 * 0.4, paint..color = Color.fromRGBO(255, 244, 210, 0.5 * (1 - d / long)));
    }
  }

  void _map(Canvas canvas, Size size) {
    final level = game.level;
    final cell = min(size.width * 0.8 / level.cols, size.height * 0.7 / level.rows);
    final origin = Offset((size.width - level.cols * cell) / 2, (size.height - level.rows * cell) / 2);
    canvas.drawRect((origin & Size(level.cols * cell, level.rows * cell)).inflate(10), Paint()..color = const Color(0xE6070D12));
    final air = Paint()..color = const Color(0xFF4F8A7A);
    for (final i in scene.seen) {
      final x = i % level.cols, y = i ~/ level.cols;
      if (!level.solidTile(x, y)) canvas.drawRect(Rect.fromLTWH(origin.dx + x * cell, origin.dy + y * cell, cell + 0.5, cell + 0.5), air);
    }
    void dot(double x, double y, Color c, double r) => canvas.drawCircle(origin + Offset(x / TlConfig.tile * cell, y / TlConfig.tile * cell), r, Paint()..color = c);
    for (var i = 0; i < level.towers.length; i++) {
      dot(level.towers[i].x, level.towers[i].y, game.lit.contains(i) ? const Color(0xFFFFD36B) : const Color(0xFF8A7F72), cell * 0.9);
    }
    dot(game.x, game.y, const Color(0xFFFFFFFF), cell * 0.8);
  }
}
