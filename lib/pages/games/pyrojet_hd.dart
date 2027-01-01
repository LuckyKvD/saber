import 'dart:math';

import 'package:material_ui/material_ui.dart';
import 'package:saber/data/games/pyrojet.dart';

/// Hochauflösende Darstellung von Pyrojet: Vektorformen mit Verläufen und Leuchten,
/// aber dieselbe Spielwelt (320 × 200 Einheiten) wie der Pixel-Stil.
class PyHdPainter extends CustomPainter {
  PyHdPainter(this.g, this.tick);

  final PyGame g;
  final int tick;

  // Himmel oben / unten, Boden oben / unten, Kante, Decke
  static const _sky = [
    [Color(0xFF0B1B3A), Color(0xFF3A6EA5)],
    [Color(0xFF120A1E), Color(0xFF2B1B3D)],
    [Color(0xFF04040C), Color(0xFF1B1840)],
    [Color(0xFF0A1030), Color(0xFFE08A4A)],
    [Color(0xFF0B0F18), Color(0xFF20283A)],
    [Color(0xFF1A1208), Color(0xFF6B4A22)],
    [Color(0xFF0A2A44), Color(0xFFBFE6F5)],
    [Color(0xFF200604), Color(0xFFB8380E)],
    [Color(0xFF1B0F2E), Color(0xFF6A4C93)],
    [Color(0xFF060818), Color(0xFF2A1F5C)],
    [Color(0xFF05070C), Color(0xFF151D2B)],
    [Color(0xFF12060A), Color(0xFF4A1A24)],
  ];
  static const _gnd = [
    [Color(0xFF3F8F3A), Color(0xFF16361A)],
    [Color(0xFF8A5A2B), Color(0xFF2E1B0C)],
    [Color(0xFF6A6A72), Color(0xFF26262C)],
    [Color(0xFF2B3A66), Color(0xFF0C1230)],
    [Color(0xFF5A6678), Color(0xFF1C222E)],
    [Color(0xFF9A6A2E), Color(0xFF3A2610)],
    [Color(0xFFDDF3FF), Color(0xFF6FA8C8)],
    [Color(0xFF8E2A12), Color(0xFF2A0A04)],
    [Color(0xFF7A5A4A), Color(0xFF2A1C16)],
    [Color(0xFF5B3FA0), Color(0xFF1A1040)],
    [Color(0xFF4C5668), Color(0xFF141922)],
    [Color(0xFF7A7F8C), Color(0xFF22252E)],
  ];
  static const _rim = [
    Color(0xFFB8F5A0), Color(0xFFF2B26B), Color(0xFFD0D0D8), Color(0xFF8FB7FF),
    Color(0xFFB8C8E0), Color(0xFFFFD27A), Color(0xFFFFFFFF), Color(0xFFFFB050),
    Color(0xFFE8C0A0), Color(0xFFC8A8FF), Color(0xFF9AA8C0), Color(0xFFE0E4F0),
  ];

  @override
  void paint(Canvas canvas, Size size) {
    final sc = size.width / PyConst.w;
    canvas.save();
    canvas.scale(sc, sc);
    canvas.clipRect(const Rect.fromLTWH(0, 0, PyConst.w, PyConst.h));
    final sec = g.section;
    final all = const Rect.fromLTWH(0, 0, PyConst.w, PyConst.h);

    // Himmel mit Verlauf
    canvas.drawRect(
      all,
      Paint()..shader = LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: _sky[sec]).createShader(all),
    );
    // Sterne
    final star = Paint()..color = const Color(0xCCFFFFFF);
    for (var i = 0; i < 40; i++) {
      final sx = (i * 97 - g.scroll * (0.08 + (i % 3) * 0.05)) % PyConst.w;
      final sy = PyConst.hud + 3 + (i * 53) % 110;
      final tw = 0.4 + 0.6 * (0.5 + 0.5 * sin(tick * 0.08 + i));
      star.color = Color.fromRGBO(255, 255, 255, 0.35 * tw + (sec == 6 || sec == 3 ? 0 : 0.2));
      canvas.drawCircle(Offset(sx, sy.toDouble()), 0.5 + (i % 4) * 0.2, star);
    }
    // Ferne Berge (Parallaxe)
    _far(canvas, 0.25, 120, 38, Color.lerp(_sky[sec][1], const Color(0xFF000000), 0.45)!.withValues(alpha: 0.75), 1.0);
    _far(canvas, 0.5, 140, 30, Color.lerp(_sky[sec][1], const Color(0xFF000000), 0.62)!.withValues(alpha: 0.85), 2.1);

    // Gelände
    final c0 = (g.scroll / PyConst.col).floor();
    final off = g.scroll - c0 * PyConst.col;
    const cols = PyConst.w ~/ PyConst.col + 2;
    final floor = Path()..moveTo(-off, PyConst.h);
    final ceil = Path()..moveTo(-off, PyConst.hud);
    for (var i = 0; i < cols; i++) {
      final c = c0 + i;
      final x = i * PyConst.col - off;
      final gy = g.groundY(c);
      floor.lineTo(x, gy);
      floor.lineTo(x + PyConst.col, gy);
      ceil.lineTo(x, g.ceilAt(c) > 0 ? g.ceilingY(c) : PyConst.hud);
      ceil.lineTo(x + PyConst.col, g.ceilAt(c) > 0 ? g.ceilingY(c) : PyConst.hud);
    }
    floor
      ..lineTo(cols * PyConst.col - off, PyConst.h)
      ..close();
    ceil
      ..lineTo(cols * PyConst.col - off, PyConst.hud)
      ..close();
    final gp = Paint()..shader = LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: _gnd[sec]).createShader(all);
    canvas.drawPath(floor, gp);
    final cp = Paint()..shader = LinearGradient(begin: Alignment.bottomCenter, end: Alignment.topCenter, colors: _gnd[sec]).createShader(all);
    canvas.drawPath(ceil, cp);
    // Leuchtende Kante
    final rim = Paint()
      ..color = _rim[sec]
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.4
      ..strokeJoin = StrokeJoin.round;
    final edge = Path();
    final edgeC = Path();
    var started = false;
    var startedC = false;
    for (var i = 0; i < cols; i++) {
      final c = c0 + i;
      final x = i * PyConst.col - off;
      final gy = g.groundY(c);
      if (!started) {
        edge.moveTo(x, gy);
        started = true;
      } else {
        edge.lineTo(x, gy);
      }
      edge.lineTo(x + PyConst.col, gy);
      if (g.ceilAt(c) > 0) {
        final cy = g.ceilingY(c);
        if (!startedC) {
          edgeC.moveTo(x, cy);
          startedC = true;
        } else {
          edgeC.lineTo(x, cy);
        }
        edgeC.lineTo(x + PyConst.col, cy);
      } else {
        startedC = false;
      }
    }
    canvas.drawPath(edge, rim);
    canvas.drawPath(edgeC, rim);
    // Fenster in den Städten
    if (sec == 3 || sec == 9) {
      final w = Paint();
      for (var i = 0; i < cols; i += 2) {
        final c = c0 + i;
        final x = i * PyConst.col - off + 1;
        final gy = g.groundY(c);
        for (var y = gy + 5; y < min(PyConst.h - 2, gy + 70); y += 7) {
          final h = (c * 31 + (y ~/ 7) * 17) % 7;
          if (h < 3) continue;
          w.color = h == 6 ? const Color(0xFFFFE9A0) : const Color(0x66A8C4FF);
          canvas.drawRect(Rect.fromLTWH(x, y, 3, 3), w);
        }
      }
    }

    // Ziele
    for (final t in g.targets) {
      if (!t.alive) continue;
      final tx = g.screenX(t.x);
      if (tx > PyConst.w || tx + t.width < 0) continue;
      final gy = g.groundY(((g.scroll + tx) / PyConst.col).floor());
      _target(canvas, t, tx, gy - t.height - t.rise);
    }

    for (final e in g.enemies) {
      if (!e.alive || g.buried(e)) continue;
      _enemy(canvas, e);
    }

    // Schüsse
    for (final s in g.shots) {
      if (s.homing) {
        _flame(canvas, Offset(s.x - 1, s.y), 3.5, 11 + (tick % 3) * 2.0, left: true);
        final body = Path()
          ..moveTo(s.x + 11, s.y)
          ..lineTo(s.x + 6, s.y - 2.4)
          ..lineTo(s.x - 1, s.y - 2.4)
          ..lineTo(s.x - 1, s.y + 2.4)
          ..lineTo(s.x + 6, s.y + 2.4)
          ..close();
        canvas.drawPath(body, Paint()..color = const Color(0xFFE8ECF4));
        canvas.drawPath(Path()..moveTo(s.x + 11, s.y)..lineTo(s.x + 6, s.y - 2.4)..lineTo(s.x + 6, s.y + 2.4)..close(), Paint()..color = const Color(0xFFE8452C));
        continue;
      }
      final r = Rect.fromLTWH(s.x - 4, s.y - 1.4, 18, 2.8);
      canvas.drawRRect(
        RRect.fromRectAndRadius(r.inflate(2.2), const Radius.circular(3)),
        Paint()..color = const Color(0x4400E5FF),
      );
      canvas.drawRRect(
        RRect.fromRectAndRadius(r, const Radius.circular(2)),
        Paint()..shader = const LinearGradient(colors: [Color(0x0000E5FF), Color(0xFF7FF3FF), Color(0xFFFFFFFF)]).createShader(r),
      );
    }
    for (final s in g.enemyShots) {
      final c = Offset(s.x, s.y);
      canvas.drawCircle(c, 5, Paint()..color = const Color(0x44FF5A1F));
      canvas.drawCircle(c, 2.6, Paint()..color = const Color(0xFFFFA040));
      canvas.drawCircle(c, 1.2, Paint()..color = const Color(0xFFFFFFFF));
    }
    for (final b in g.bombs) {
      final c = Offset(b.x, b.y);
      final rr = b.area ? 4.8 : 3.0;
      canvas.drawCircle(c, rr + 1.5, Paint()..color = b.area ? const Color(0x44FF4040) : const Color(0x33FFFFFF));
      canvas.drawCircle(c, rr, Paint()..shader = RadialGradient(colors: [const Color(0xFFFFFFFF), b.area ? const Color(0xFFC03030) : const Color(0xFF7A8294)]).createShader(Rect.fromCircle(center: c, radius: rr)));
    }

    // Schiff
    if (g.phase != PyPhase.dying && g.phase != PyPhase.over && (g.invuln <= 0 || tick % 6 < 3)) _ship(canvas);

    // Explosionen
    for (final b in g.bangs) {
      _bang(canvas, b);
    }

    _hud(canvas);
    if (g.banner > 0 && g.phase == PyPhase.playing) {
      final a = g.banner > 0.5 ? 1.0 : g.banner / 0.5;
      final tp = TextPainter(
        text: TextSpan(
          text: '${g.section + 1} · ${g.sectionName.toUpperCase()}',
          style: TextStyle(color: Colors.white.withValues(alpha: a), fontSize: 13, fontWeight: FontWeight.w800, letterSpacing: 3, shadows: const [Shadow(color: Color(0xFF000000), blurRadius: 4)]),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      tp.paint(canvas, Offset((PyConst.w - tp.width) / 2, PyConst.hud + 8));
    }
    if (g.powerBanner > 0 && g.phase == PyPhase.playing) {
      const cols = [Color(0xFF52E0FF), Color(0xFFFF9A3A), Color(0xFFFF6A6A), Color(0xFF7CFF8A), Color(0xFFFFFFFF)];
      final a = g.powerBanner > 0.5 ? 1.0 : g.powerBanner / 0.5;
      final tp = TextPainter(
        text: TextSpan(
          text: 'POWER-UP: ${PyGame.powerNames[g.powerKind]}',
          style: TextStyle(color: cols[g.powerKind].withValues(alpha: a), fontSize: 10, fontWeight: FontWeight.w800, letterSpacing: 1.5, shadows: const [Shadow(color: Color(0xFF000000), blurRadius: 4)]),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      tp.paint(canvas, Offset((PyConst.w - tp.width) / 2, PyConst.hud + 26));
    }
    canvas.restore();
  }

  void _far(Canvas canvas, double par, double base, double amp, Color color, double seed) {
    final path = Path()..moveTo(0, PyConst.h);
    for (var x = 0.0; x <= PyConst.w + 8; x += 8) {
      final wx = x + g.scroll * par;
      final y = base + amp * (0.5 + 0.5 * sin(wx / 37 + seed)) + amp * 0.4 * sin(wx / 13 + seed * 2);
      path.lineTo(x, y);
    }
    path
      ..lineTo(PyConst.w + 8, PyConst.h)
      ..close();
    canvas.drawPath(path, Paint()..color = color);
  }

  void _target(Canvas canvas, PyTarget t, double x, double y) {
    final w = t.width;
    final h = t.height;
    switch (t.kind) {
      case PyTargetKind.rocket:
        final body = Rect.fromLTWH(x + 3, y + 6, w - 6, h - 8);
        canvas.drawPath(
          Path()
            ..moveTo(x + w / 2, y)
            ..lineTo(x + w - 3, y + 8)
            ..lineTo(x + 3, y + 8)
            ..close(),
          Paint()..color = const Color(0xFFE8452C),
        );
        canvas.drawRRect(RRect.fromRectAndRadius(body, const Radius.circular(2)), Paint()..shader = const LinearGradient(colors: [Color(0xFFF2F4F8), Color(0xFF8E96A8)]).createShader(body));
        canvas.drawPath(
          Path()
            ..moveTo(x + 3, y + h - 8)
            ..lineTo(x, y + h)
            ..lineTo(x + 4, y + h - 2)
            ..close()
            ..moveTo(x + w - 3, y + h - 8)
            ..lineTo(x + w, y + h)
            ..lineTo(x + w - 4, y + h - 2)
            ..close(),
          Paint()..color = const Color(0xFFE8452C),
        );
        canvas.drawCircle(Offset(x + w / 2, y + 12), 1.8, Paint()..color = const Color(0xFF52C8FF));
        if (t.launched) _flame(canvas, Offset(x + w / 2, y + h), 5, 14 + (tick % 3) * 2.0, down: true);
      case PyTargetKind.fuel:
        final r = Rect.fromLTWH(x, y, w, h);
        canvas.drawRRect(RRect.fromRectAndRadius(r.inflate(1.5), const Radius.circular(5)), Paint()..color = const Color(0x33FFD84A));
        canvas.drawRRect(RRect.fromRectAndRadius(r, const Radius.circular(4)), Paint()..shader = const LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0xFFFFE87A), Color(0xFFD08A10)]).createShader(r));
        canvas.drawRect(Rect.fromLTWH(x + 3, y + h / 2 - 1, w - 6, 2), Paint()..color = const Color(0xFF6B4306));
        final tp = TextPainter(text: const TextSpan(text: 'FUEL', style: TextStyle(color: Color(0xFF5A3604), fontSize: 5.5, fontWeight: FontWeight.w900)), textDirection: TextDirection.ltr)..layout();
        tp.paint(canvas, Offset(x + (w - tp.width) / 2, y + 1.2));
      case PyTargetKind.secret:
        final dome = Rect.fromLTWH(x, y, w, h * 1.5);
        canvas.save();
        canvas.clipRect(Rect.fromLTWH(x, y, w, h));
        canvas.drawOval(dome, Paint()..shader = const LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0xFFC77DFF), Color(0xFF4A1D7A)]).createShader(dome));
        canvas.restore();
        final win = Paint()..color = (tick ~/ 10) % 2 == 0 ? const Color(0xFFFFF176) : const Color(0xFFFFB300);
        for (var i = 0; i < 3; i++) {
          canvas.drawRect(Rect.fromLTWH(x + 6 + i * 8, y + h * 0.5, 4, 5), win);
        }
      case PyTargetKind.base:
        final r = Rect.fromLTWH(x, y + 8, w, h - 8);
        canvas.drawRRect(RRect.fromRectAndRadius(r, const Radius.circular(2)), Paint()..shader = const LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0xFF9AA3B5), Color(0xFF434958)]).createShader(r));
        final dome = Rect.fromLTWH(x + 14, y, w - 28, 22);
        canvas.save();
        canvas.clipRect(Rect.fromLTWH(x, y, w, y + 12 - y + 8));
        canvas.drawOval(dome, Paint()..shader = const RadialGradient(center: Alignment(-0.3, -0.4), colors: [Color(0xFFFF8A80), Color(0xFF8E1B1B)]).createShader(dome));
        canvas.restore();
        canvas.drawLine(Offset(x + w - 8, y + 8), Offset(x + w - 8, y - 2), Paint()..color = const Color(0xFFCFD4E0)..strokeWidth = 1);
        canvas.drawCircle(Offset(x + w - 8, y - 2), 1.6, Paint()..color = tick % 20 < 10 ? const Color(0xFFFF3030) : const Color(0xFF601010));
        for (var i = 0; i < 6; i++) {
          canvas.drawRect(Rect.fromLTWH(x + 5 + i * 8, y + 16, 4, 4), Paint()..color = const Color(0xFF52C8FF));
        }
      case PyTargetKind.turret:
        final base = Rect.fromLTWH(x, y + 7, w, h - 7);
        canvas.drawRRect(RRect.fromRectAndRadius(base, const Radius.circular(2)), Paint()..shader = const LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0xFF8A93A6), Color(0xFF3B4150)]).createShader(base));
        final ang = atan2(g.shipY - y, g.shipX - x - w / 2).clamp(-pi * 0.95, -0.15).toDouble();
        final pivot = Offset(x + w / 2, y + 6);
        canvas.drawLine(pivot, pivot + Offset(cos(ang) * 13, sin(ang) * 13), Paint()..color = const Color(0xFFCFD4E0)..strokeWidth = 3..strokeCap = StrokeCap.round);
        canvas.drawCircle(pivot, 5, Paint()..shader = const RadialGradient(colors: [Color(0xFFFF7A7A), Color(0xFF8E1B1B)]).createShader(Rect.fromCircle(center: pivot, radius: 5)));
      case PyTargetKind.vent:
        final base = Rect.fromLTWH(x, y, w, h);
        canvas.drawRRect(RRect.fromRectAndRadius(base, const Radius.circular(2)), Paint()..color = const Color(0xFF3B4150));
        canvas.drawRect(Rect.fromLTWH(x + 2, y, w - 4, 2), Paint()..color = g.ventWarn(t) && tick % 4 < 2 ? const Color(0xFFFF5A1F) : const Color(0xFF6B7488));
        if (g.ventOn(t)) {
          final fh = PyGame.ventFlame - (tick % 3) * 2;
          final r = Rect.fromLTWH(x + 1, y - fh, w - 2, fh);
          canvas.drawRRect(RRect.fromRectAndRadius(r.inflate(2), const Radius.circular(6)), Paint()..color = const Color(0x44FF6A1F));
          canvas.drawRRect(RRect.fromRectAndRadius(r, const Radius.circular(5)), Paint()..shader = const LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0x00FF3A00), Color(0xFFFF8A1F), Color(0xFFFFF3A0)]).createShader(r));
        }
    }
  }

  void _flame(Canvas canvas, Offset at, double w, double len, {bool down = false, bool left = false}) {
    final path = Path();
    if (left) {
      path
        ..moveTo(at.dx, at.dy - w / 2)
        ..quadraticBezierTo(at.dx - len * 0.6, at.dy - w * 0.3, at.dx - len, at.dy)
        ..quadraticBezierTo(at.dx - len * 0.6, at.dy + w * 0.3, at.dx, at.dy + w / 2)
        ..close();
    } else {
      path
        ..moveTo(at.dx - w / 2, at.dy)
        ..quadraticBezierTo(at.dx - w * 0.3, at.dy + len * 0.6, at.dx, at.dy + len)
        ..quadraticBezierTo(at.dx + w * 0.3, at.dy + len * 0.6, at.dx + w / 2, at.dy)
        ..close();
    }
    canvas.drawPath(path, Paint()..color = const Color(0xCCFF8A1F));
    canvas.save();
    canvas.translate(at.dx, at.dy);
    canvas.scale(0.55);
    canvas.translate(-at.dx, -at.dy);
    canvas.drawPath(path, Paint()..color = const Color(0xFFFFF3A0));
    canvas.restore();
  }

  void _ship(Canvas canvas) {
    final x = g.shipX;
    final y = g.shipY;
    if (g.fuel > 0) {
      final f = 8 + (tick % 3) * 3.0;
      canvas.drawCircle(Offset(x + 1, y + 6.5), 7, Paint()..color = const Color(0x33FF8A1F));
      _flame(canvas, Offset(x + 2, y + 6.5), 5, f + 6, left: true);
    }
    // Flügel
    final wing = Path()
      ..moveTo(x + 8, y + 6.5)
      ..lineTo(x + 2, y - 2)
      ..lineTo(x + 14, y + 3)
      ..close()
      ..moveTo(x + 8, y + 6.5)
      ..lineTo(x + 2, y + 15)
      ..lineTo(x + 14, y + 10)
      ..close();
    canvas.drawPath(wing, Paint()..color = const Color(0xFF3A4CC0));
    // Rumpf
    final hull = Path()
      ..moveTo(x + 34, y + 6.5)
      ..quadraticBezierTo(x + 24, y + 1, x + 10, y + 1.5)
      ..lineTo(x + 4, y + 4)
      ..lineTo(x + 4, y + 9)
      ..lineTo(x + 10, y + 11.5)
      ..quadraticBezierTo(x + 24, y + 12, x + 34, y + 6.5)
      ..close();
    final hr = Rect.fromLTWH(x + 4, y + 1, 30, 11);
    canvas.drawPath(hull, Paint()..shader = const LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0xFFF4F8FF), Color(0xFF8FA0D8), Color(0xFF3A4CC0)]).createShader(hr));
    // Kanzel
    final can = Rect.fromLTWH(x + 17, y + 2.2, 11, 5.4);
    canvas.drawOval(can, Paint()..shader = const RadialGradient(center: Alignment(-0.3, -0.5), colors: [Color(0xFFD8FFFF), Color(0xFF1AA3D8)]).createShader(can));
    // Streifen und Spitze
    canvas.drawLine(Offset(x + 8, y + 6.5), Offset(x + 17, y + 6.5), Paint()..color = const Color(0xFFE8452C)..strokeWidth = 1.2);
    canvas.drawCircle(Offset(x + 33, y + 6.5), 1.1, Paint()..color = const Color(0xFFFFE066));
  }

  void _enemy(Canvas canvas, PyEnemy e) {
    if (e.kind == PyEnemyKind.boss) return pyDrawBoss(canvas, e, tick, g.bossMax);
    final x = e.x;
    final y = e.y;
    final w = e.width;
    final h = e.height;
    switch (e.kind) {
      case PyEnemyKind.ufo:
        final body = Rect.fromLTWH(x, y + h * 0.4, w, h * 0.6);
        canvas.drawOval(body, Paint()..shader = const LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0xFFE8ECF4), Color(0xFF6A7390)]).createShader(body));
        final dome = Rect.fromLTWH(x + w * 0.25, y, w * 0.5, h * 0.7);
        canvas.drawOval(dome, Paint()..shader = const RadialGradient(center: Alignment(-0.3, -0.5), colors: [Color(0xFFCFFFF6), Color(0xFF20B5A0)]).createShader(dome));
        for (var i = 0; i < 4; i++) {
          canvas.drawCircle(Offset(x + 5 + i * (w - 10) / 3, y + h * 0.75), 1.3, Paint()..color = (tick ~/ 6 + i) % 2 == 0 ? const Color(0xFFFFF176) : const Color(0xFFFF5252));
        }
      case PyEnemyKind.raider:
        final p = Path()
          ..moveTo(x, y + h / 2)
          ..lineTo(x + w * 0.35, y)
          ..lineTo(x + w, y + h * 0.3)
          ..lineTo(x + w * 0.8, y + h)
          ..lineTo(x + w * 0.3, y + h)
          ..close();
        final r = Rect.fromLTWH(x, y, w, h);
        canvas.drawPath(p, Paint()..shader = const LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0xFF8A4AD0), Color(0xFF2E1050)]).createShader(r));
        canvas.drawCircle(Offset(x + 3, y + h / 2), 2.2, Paint()..color = (tick ~/ 5) % 2 == 0 ? const Color(0xFFFF3030) : const Color(0xFFFFAAAA));
        canvas.drawRect(Rect.fromLTWH(x + w * 0.45, y + h * 0.35, w * 0.3, 2.4), Paint()..color = const Color(0xFF9CFF7A));
      case PyEnemyKind.hunter:
        canvas.drawCircle(Offset(x + w, y + h / 2), 5, Paint()..color = const Color(0x44FF5A1F));
        _flame(canvas, Offset(x + w - 3, y + h / 2), 6, 12 + (tick % 3) * 2.0, left: false);
        final p = Path()
          ..moveTo(x, y + h / 2)
          ..lineTo(x + w * 0.45, y + 1)
          ..lineTo(x + w * 0.35, y + h / 2 - 2)
          ..lineTo(x + w, y + h / 2)
          ..lineTo(x + w * 0.35, y + h / 2 + 2)
          ..lineTo(x + w * 0.45, y + h - 1)
          ..close();
        final r = Rect.fromLTWH(x, y, w, h);
        canvas.drawPath(p, Paint()..shader = const LinearGradient(colors: [Color(0xFFFFE066), Color(0xFFD83A1C), Color(0xFF6A0E0E)]).createShader(r));
        canvas.drawCircle(Offset(x + w * 0.28, y + h / 2), 2.2, Paint()..color = const Color(0xFFFFFFFF));
        canvas.drawCircle(Offset(x + w * 0.26, y + h / 2), 1.0, Paint()..color = const Color(0xFF101010));
      case PyEnemyKind.fireball:
        _flame(canvas, Offset(x + w * 0.4, y + h / 2), h, 24, left: false);
        final c = Offset(x + 5, y + h / 2);
        canvas.drawCircle(c, 9, Paint()..color = const Color(0x44FF6A1F));
        canvas.drawCircle(c, 5.5, Paint()..shader = const RadialGradient(colors: [Color(0xFFFFFFFF), Color(0xFFFFD34A), Color(0xFFE8421C)]).createShader(Rect.fromCircle(center: c, radius: 5.5)));
        // Schweif nach rechts
        final tail = Path()
          ..moveTo(x + 5, y + 1)
          ..quadraticBezierTo(x + 14, y + 2, x + w, y + h / 2)
          ..quadraticBezierTo(x + 14, y + h - 2, x + 5, y + h - 1)
          ..close();
        canvas.drawPath(tail, Paint()..shader = const LinearGradient(colors: [Color(0xCCFF9A2F), Color(0x00FF3A00)]).createShader(Rect.fromLTWH(x, y, w, h)));
      case PyEnemyKind.meteor:
        final c = Offset(x + w / 2, y + h / 2);
        final path = Path();
        for (var i = 0; i < 10; i++) {
          final a = i * pi / 5 + e.age * 0.6;
          final rr = (i.isEven ? 1.0 : 0.82) * (0.9 + 0.1 * sin(i * 1.7));
          final pt = c + Offset(cos(a) * w / 2 * rr, sin(a) * h / 2 * rr);
          if (i == 0) {
            path.moveTo(pt.dx, pt.dy);
          } else {
            path.lineTo(pt.dx, pt.dy);
          }
        }
        path.close();
        final r = Rect.fromLTWH(x, y, w, h);
        canvas.drawPath(path, Paint()..shader = const RadialGradient(center: Alignment(-0.4, -0.5), colors: [Color(0xFFD08A5A), Color(0xFF5A3A28), Color(0xFF241810)]).createShader(r));
        canvas.drawCircle(c + const Offset(-5, 2), 3, Paint()..color = const Color(0x55000000));
        canvas.drawCircle(c + const Offset(6, -4), 2.2, Paint()..color = const Color(0x55000000));
        if (e.hp < 3) canvas.drawLine(c + const Offset(-2, -10), c + const Offset(3, 8), Paint()..color = const Color(0xFFFF9A3A)..strokeWidth = 1.2);
        if (e.hp < 2) canvas.drawLine(c + const Offset(-12, 1), c + const Offset(10, 4), Paint()..color = const Color(0xFFFF9A3A)..strokeWidth = 1.2);
      case PyEnemyKind.satellite:
        const cols = [Color(0xFF52E0FF), Color(0xFFFF9A3A), Color(0xFFFF6A6A), Color(0xFF7CFF8A), Color(0xFFFFFFFF)];
        const letters = ['S', 'R', 'F', 'D', '+'];
        final col = cols[e.power];
        final c = Offset(x + w / 2, y + h / 2);
        final glow = 0.25 + 0.2 * sin(tick * 0.2);
        canvas.drawCircle(c, 13, Paint()..color = col.withValues(alpha: glow));
        for (final sx in [x, x + w - 9]) {
          final r = Rect.fromLTWH(sx, y + 2, 9, h - 4);
          canvas.drawRect(r, Paint()..shader = const LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0xFF4A78FF), Color(0xFF16205A)]).createShader(r));
          canvas.drawLine(Offset(sx + 4.5, y + 2), Offset(sx + 4.5, y + h - 2), Paint()..color = const Color(0x66FFFFFF)..strokeWidth = 0.6);
        }
        canvas.drawLine(Offset(x + 9, y + h / 2), Offset(x + w - 9, y + h / 2), Paint()..color = const Color(0xFFB0B8C8)..strokeWidth = 1.4);
        canvas.drawCircle(c, 5.5, Paint()..shader = const RadialGradient(center: Alignment(-0.4, -0.4), colors: [Color(0xFFF4F8FF), Color(0xFF6A7390)]).createShader(Rect.fromCircle(center: c, radius: 5.5)));
        final tp = TextPainter(text: TextSpan(text: letters[e.power], style: TextStyle(color: col == const Color(0xFFFFFFFF) ? const Color(0xFFD02020) : col, fontSize: 7, fontWeight: FontWeight.w900, height: 1)), textDirection: TextDirection.ltr)..layout();
        tp.paint(canvas, c - Offset(tp.width / 2, tp.height / 2));
        canvas.drawLine(c + const Offset(0, -5), c + const Offset(0, -10), Paint()..color = const Color(0xFFB0B8C8)..strokeWidth = 1);
        canvas.drawCircle(c + const Offset(0, -10), 1.3, Paint()..color = tick % 16 < 8 ? col : const Color(0xFF404858));
      case PyEnemyKind.boss:
        break;
      case PyEnemyKind.mine:
        final c = Offset(x + w / 2, y + h / 2);
        for (var i = 0; i < 8; i++) {
          final a = i * pi / 4 + e.age;
          canvas.drawLine(c + Offset(cos(a) * 5, sin(a) * 5), c + Offset(cos(a) * 9, sin(a) * 9), Paint()..color = const Color(0xFFB0B8C8)..strokeWidth = 1.6..strokeCap = StrokeCap.round);
        }
        canvas.drawCircle(c, 6.5, Paint()..shader = const RadialGradient(center: Alignment(-0.4, -0.4), colors: [Color(0xFFB0B8C8), Color(0xFF30384A)]).createShader(Rect.fromCircle(center: c, radius: 6.5)));
        final on = tick % 24 < 12;
        canvas.drawCircle(c, 6.5 * (on ? 0.8 : 0.5), Paint()..color = const Color(0x33FF2020));
        canvas.drawCircle(c, 2.2, Paint()..color = on ? const Color(0xFFFF3030) : const Color(0xFF701010));
    }
  }

  void _bang(Canvas canvas, PyBang b) {
    final k = (b.age / 0.6).clamp(0.0, 1.0);
    final maxR = b.big ? 36.0 : 18.0;
    final r = maxR * sqrt(k).clamp(0.15, 1.0);
    final c = Offset(b.x, b.y);
    final fade = 1 - k * k;
    final rect = Rect.fromCircle(center: c, radius: r * 1.2);
    canvas.drawCircle(
      c,
      r * 1.2,
      Paint()
        ..shader = RadialGradient(colors: [
          Color.fromRGBO(255, 255, 255, fade),
          Color.fromRGBO(255, 220, 90, fade),
          Color.fromRGBO(240, 90, 20, fade * 0.8),
          const Color(0x00200000),
        ], stops: const [0, 0.3, 0.65, 1]).createShader(rect),
    );
    final sp = Paint()..color = Color.fromRGBO(255, 190, 80, fade);
    for (var i = 0; i < 12; i++) {
      final ang = i * pi / 6 + b.x * 0.37;
      final d = r * (1.0 + 0.9 * k);
      canvas.drawCircle(c + Offset(cos(ang) * d, sin(ang) * d), 1.6 * (1 - k) + 0.4, sp);
    }
  }

  void _hud(Canvas canvas) {
    canvas.drawRect(
      const Rect.fromLTWH(0, 0, PyConst.w, PyConst.hud),
      Paint()..shader = const LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0xFF000000), Color(0xCC000000)]).createShader(const Rect.fromLTWH(0, 0, PyConst.w, PyConst.hud)),
    );
    void text(String s, double x, Color c) {
      final tp = TextPainter(text: TextSpan(text: s, style: TextStyle(color: c, fontSize: 8, fontWeight: FontWeight.w800, height: 1, letterSpacing: 0.4)), textDirection: TextDirection.ltr)..layout();
      tp.paint(canvas, Offset(x, 3));
    }

    text('PUNKTE ${g.score.toString().padLeft(6, '0')}', 4, Colors.white);
    text('REKORD ${g.best.toString().padLeft(6, '0')}', 112, const Color(0xFFB8BEC8));
    text('x${g.lives}', 232, const Color(0xFF52E0FF));
    text('${g.round > 0 ? 'R${g.round + 1} ' : ''}${g.section + 1}/${PyConst.sections}', 262, const Color(0xFFFFE066));
    if (g.powerText.isNotEmpty) {
      final tp = TextPainter(text: TextSpan(text: g.powerText, style: const TextStyle(color: Color(0xFF52E0FF), fontSize: 6, fontWeight: FontWeight.w800, height: 1)), textDirection: TextDirection.ltr)..layout();
      tp.paint(canvas, const Offset(112, 11));
    }
    final bar = RRect.fromRectAndRadius(const Rect.fromLTWH(4, 11.5, 100, 3), const Radius.circular(1.5));
    canvas.drawRRect(bar, Paint()..color = const Color(0xFF30343C));
    final low = g.fuel < 25;
    final fw = g.fuel.clamp(0, 100).toDouble();
    if (fw > 0) {
      canvas.drawRRect(
        RRect.fromRectAndRadius(Rect.fromLTWH(4, 11.5, fw, 3), const Radius.circular(1.5)),
        Paint()..color = low && tick % 6 < 3 ? const Color(0xFFFF4040) : const Color(0xFF7CFF8A),
      );
    }
  }

  @override
  bool shouldRepaint(PyHdPainter old) => true;
}

/// Endgegner: gepanzertes Schiff mit glühendem Kern und Kraftbalken (für beide Grafikstile).
void pyDrawBoss(Canvas canvas, PyEnemy e, int tick, int max) {
  final x = e.x, y = e.y, w = e.width, h = e.height;
  final c = Offset(x + w / 2, y + h / 2);
  final hull = Path()
    ..moveTo(x, c.dy)
    ..lineTo(x + w * 0.35, y)
    ..lineTo(x + w, y + h * 0.18)
    ..lineTo(x + w * 0.82, c.dy)
    ..lineTo(x + w, y + h * 0.82)
    ..lineTo(x + w * 0.35, y + h)
    ..close();
  canvas.drawPath(hull, Paint()..color = const Color(0xFF6C3FB5));
  canvas.drawPath(
    hull,
    Paint()
      ..color = const Color(0xFFE0C8FF)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.4,
  );
  canvas.drawCircle(c, 7, Paint()..color = tick % 10 < 5 ? const Color(0xFFFF5252) : const Color(0xFFFFD34A));
  canvas.drawRect(Rect.fromLTWH(x - 5, c.dy - 2, 8, 4), Paint()..color = const Color(0xFFB0B8C8));
  canvas.drawRect(Rect.fromLTWH(x, y - 7, w, 3.5), Paint()..color = const Color(0xFF404858));
  canvas.drawRect(Rect.fromLTWH(x, y - 7, w * (max <= 0 ? 0 : (e.hp / max).clamp(0, 1)), 3.5), Paint()..color = const Color(0xFFFF5252));
}
