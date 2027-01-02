import 'dart:math';

import 'package:flutter/painting.dart';
import 'package:material_ui/material_ui.dart';

/// Welches Spiel das Symbol zeigt.
enum GameIconKind { solitaer, maumau, skat, offiziersskat, schach, dame, ludo, schebulon, backgammon, sperrstein, pyrojet, tiefenlicht }

/// Selbst gezeichnetes Symbol je Spiel (eigene Formen, keine fremden Bilder).
class GameIcon extends StatelessWidget {
  const GameIcon(this.kind, {super.key, this.size = 80});

  final GameIconKind kind;
  final double size;

  @override
  Widget build(BuildContext context) => SizedBox(width: size, height: size, child: CustomPaint(painter: GameIconPainter(kind)));
}

class GameIconPainter extends CustomPainter {
  GameIconPainter(this.kind);

  final GameIconKind kind;

  static const _red = Color(0xFFD32F2F);
  static const _ink = Color(0xFF263238);

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.scale(size.width / 100, size.height / 100);
    switch (kind) {
      case GameIconKind.solitaer:
        _solitaer(canvas);
      case GameIconKind.maumau:
        _fan(canvas, const ['7', '♥', '8'], small: false);
      case GameIconKind.skat:
        _skat(canvas);
      case GameIconKind.offiziersskat:
        _offiziersskat(canvas);
      case GameIconKind.schach:
        _pawn(canvas);
      case GameIconKind.dame:
        _checkers(canvas);
      case GameIconKind.ludo:
        _ludo(canvas);
      case GameIconKind.schebulon:
        _dice(canvas);
      case GameIconKind.backgammon:
        _backgammon(canvas);
      case GameIconKind.sperrstein:
        _sperrstein(canvas);
      case GameIconKind.pyrojet:
        _pyrojet(canvas);
      case GameIconKind.tiefenlicht:
        _tiefenlicht(canvas);
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(GameIconPainter old) => old.kind != kind;

  void _text(Canvas c, String t, Offset center, double fs, Color color) {
    final tp = TextPainter(text: TextSpan(text: t, style: TextStyle(fontSize: fs, color: color, fontWeight: FontWeight.bold, height: 1)), textDirection: TextDirection.ltr)..layout();
    tp.paint(c, center - Offset(tp.width / 2, tp.height / 2));
  }

  Color _glyphColor(String g) => (g == '♥' || g == '♦') ? _red : _ink;

  void _cardAt(Canvas c, Rect r, String glyph, {double fs = 26}) {
    final rr = RRect.fromRectAndRadius(r, const Radius.circular(5));
    c.drawShadow(Path()..addRRect(rr), Colors.black, 2, false);
    c.drawRRect(rr, Paint()..color = Colors.white);
    c.drawRRect(rr, Paint()..color = Colors.black26..style = PaintingStyle.stroke..strokeWidth = 1);
    _text(c, glyph, r.center, fs, _glyphColor(glyph));
  }

  void _fan(Canvas c, List<String> glyphs, {required bool small}) {
    const angles = [-0.4, 0.0, 0.4];
    for (var i = 0; i < glyphs.length; i++) {
      c.save();
      c.translate(50, 92);
      c.rotate(angles[i]);
      c.translate(-50, -92);
      _cardAt(c, const Rect.fromLTWH(30, 22, 40, 58), glyphs[i]);
      c.restore();
    }
  }

  void _solitaer(Canvas c) {
    const glyphs = ['♠', '♥', '♣', '♦'];
    for (var i = 0; i < 4; i++) {
      final r = Rect.fromLTWH(8 + i * 8.0, 8 + i * 10.0, 44, 62);
      final rr = RRect.fromRectAndRadius(r, const Radius.circular(5));
      c.drawRRect(rr, Paint()..color = Colors.white);
      c.drawRRect(rr, Paint()..color = Colors.black26..style = PaintingStyle.stroke..strokeWidth = 1);
      _text(c, glyphs[i], r.topLeft + const Offset(10, 11), 15, _glyphColor(glyphs[i]));
      if (i == 3) _text(c, glyphs[i], r.center + const Offset(0, 6), 30, _glyphColor(glyphs[i]));
    }
    // Ablagefelder rechts oben
    for (var i = 0; i < 2; i++) {
      c.drawRRect(RRect.fromRectAndRadius(Rect.fromLTWH(66, 10 + i * 24.0, 26, 20), const Radius.circular(3)), Paint()..color = Colors.white30..style = PaintingStyle.stroke..strokeWidth = 1.5);
    }
  }

  void _skat(Canvas c) {
    // Zwei Karten im Fächer und zwei verdeckte Karten (der Skat) darunter.
    const angles = [-0.3, 0.3];
    const glyphs = ['♣', '♦'];
    for (var i = 0; i < 2; i++) {
      c.save();
      c.translate(50, 70);
      c.rotate(angles[i]);
      c.translate(-50, -70);
      _cardAt(c, const Rect.fromLTWH(30, 8, 40, 54), glyphs[i], fs: 28);
      c.restore();
    }
    for (var i = 0; i < 2; i++) {
      final r = Rect.fromLTWH(34 + i * 14.0, 72, 18, 24);
      final rr = RRect.fromRectAndRadius(r, const Radius.circular(3));
      c.drawRRect(rr, Paint()..color = const Color(0xFF0D47A1));
      c.drawRRect(rr, Paint()..color = Colors.white..style = PaintingStyle.stroke..strokeWidth = 1.5);
    }
  }

  void _offiziersskat(Canvas c) {
    // Zwei Reihen Auslage: offene Karte auf verdeckter.
    const glyphs = ['♠', '♥'];
    for (var i = 0; i < 2; i++) {
      final under = RRect.fromRectAndRadius(Rect.fromLTWH(20 + i * 36.0, 30, 30, 44), const Radius.circular(3));
      c.drawRRect(under, Paint()..color = const Color(0xFF0D47A1));
      c.drawRRect(under, Paint()..color = Colors.white..style = PaintingStyle.stroke..strokeWidth = 1.5);
      _cardAt(c, Rect.fromLTWH(14 + i * 36.0, 22, 30, 44), glyphs[i], fs: 22);
    }
  }

  void _pawn(Canvas c) {
    final fill = Paint()..color = Colors.white;
    final line = Paint()
      ..color = _ink
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.5
      ..strokeJoin = StrokeJoin.round;
    final body = Path()
      ..moveTo(42, 44)
      ..quadraticBezierTo(38, 66, 28, 80)
      ..lineTo(72, 80)
      ..quadraticBezierTo(62, 66, 58, 44)
      ..close();
    c.drawPath(body, fill);
    c.drawPath(body, line);
    final base = RRect.fromRectAndRadius(const Rect.fromLTWH(24, 80, 52, 10), const Radius.circular(4));
    c.drawRRect(base, fill);
    c.drawRRect(base, line);
    final collar = RRect.fromRectAndRadius(const Rect.fromLTWH(36, 40, 28, 7), const Radius.circular(3));
    c.drawRRect(collar, fill);
    c.drawRRect(collar, line);
    c.drawCircle(const Offset(50, 28), 13, fill);
    c.drawCircle(const Offset(50, 28), 13, line);
  }

  void _checkers(Canvas c) {
    const o = Offset(12, 12);
    const cell = 19.0;
    for (var y = 0; y < 4; y++) {
      for (var x = 0; x < 4; x++) {
        c.drawRect(Rect.fromLTWH(o.dx + x * cell, o.dy + y * cell, cell, cell), Paint()..color = (x + y).isEven ? const Color(0xFFF5E6C8) : const Color(0xFF5D4037));
      }
    }
    void disc(int x, int y, Color col, {bool stack = false}) {
      final ctr = Offset(o.dx + x * cell + cell / 2, o.dy + y * cell + cell / 2);
      if (stack) c.drawCircle(ctr + const Offset(0, 2.5), 7.5, Paint()..color = Colors.black45);
      c.drawCircle(ctr, 7.5, Paint()..color = col);
      c.drawCircle(ctr, 7.5, Paint()..color = Colors.black54..style = PaintingStyle.stroke..strokeWidth = 1);
      c.drawCircle(ctr, 4.2, Paint()..color = Colors.black26..style = PaintingStyle.stroke..strokeWidth = 1);
    }
    disc(1, 0, const Color(0xFFEEEEEE));
    disc(3, 0, const Color(0xFFEEEEEE));
    disc(0, 3, const Color(0xFFC62828));
    disc(2, 3, const Color(0xFFC62828), stack: true);
  }

  void _ludo(Canvas c) {
    const cols = [Color(0xFFE53935), Color(0xFF43A047), Color(0xFFFDD835), Color(0xFF1E88E5)];
    const pos = [Offset(8, 8), Offset(56, 8), Offset(56, 56), Offset(8, 56)];
    for (var i = 0; i < 4; i++) {
      final r = Rect.fromLTWH(pos[i].dx, pos[i].dy, 36, 36);
      c.drawRRect(RRect.fromRectAndRadius(r, const Radius.circular(6)), Paint()..color = cols[i]);
      c.drawCircle(r.center, 10, Paint()..color = Colors.white);
      c.drawCircle(r.center, 5.5, Paint()..color = cols[i]);
    }
    // Weg in der Mitte
    c.drawRect(const Rect.fromLTWH(44, 8, 12, 84), Paint()..color = Colors.white);
    c.drawRect(const Rect.fromLTWH(8, 44, 84, 12), Paint()..color = Colors.white);
    final star = Path();
    for (var i = 0; i < 8; i++) {
      final r = i.isEven ? 9.0 : 4.0;
      final a = -pi / 2 + i * pi / 4;
      final p = Offset(50 + cos(a) * r, 50 + sin(a) * r);
      i == 0 ? star.moveTo(p.dx, p.dy) : star.lineTo(p.dx, p.dy);
    }
    star.close();
    c.drawPath(star, Paint()..color = const Color(0xFFFFB300));
  }

  void _pyrojet(Canvas c) {
    // Gebirge unten, darüber ein Flugzeug mit Flamme und ein Laserstrahl.
    final hill = Path()
      ..moveTo(6, 88)
      ..lineTo(6, 70)
      ..lineTo(24, 54)
      ..lineTo(38, 68)
      ..lineTo(56, 46)
      ..lineTo(74, 66)
      ..lineTo(94, 52)
      ..lineTo(94, 88)
      ..close();
    c.drawPath(hill, Paint()..color = const Color(0xFF56AC4D));
    c.drawPath(hill, Paint()..style = PaintingStyle.stroke..strokeWidth = 2..color = const Color(0xFFA9FF9F));
    final body = Path()
      ..moveTo(26, 34)
      ..lineTo(66, 30)
      ..lineTo(80, 36)
      ..lineTo(66, 44)
      ..lineTo(26, 42)
      ..close();
    c.drawPath(body, Paint()..color = const Color(0xFF706DEB));
    c.drawRect(const Rect.fromLTWH(48, 24, 12, 8), Paint()..color = const Color(0xFF75CEC8));
    c.drawRect(const Rect.fromLTWH(10, 36, 14, 4), Paint()..color = const Color(0xFFEDF171));
    c.drawRect(const Rect.fromLTWH(82, 34, 14, 3), Paint()..color = const Color(0xFFFFFFFF));
    c.drawCircle(const Offset(60, 60), 3, Paint()..color = const Color(0xFFFFFFFF));
  }

  void _tiefenlicht(Canvas c) {
    // Die Motte mit zwei Rotoren, darunter am Seil ein Glutkern.
    final beam = Path()
      ..moveTo(60, 40)
      ..lineTo(96, 24)
      ..lineTo(96, 62)
      ..close();
    c.drawPath(beam, Paint()..color = const Color(0x66FFF3C4));
    final line = Paint()..color = const Color(0xFFB0BEC5)..strokeWidth = 4;
    c.drawLine(const Offset(30, 36), const Offset(18, 26), line);
    c.drawLine(const Offset(58, 36), const Offset(70, 26), line);
    c.drawOval(const Rect.fromLTWH(4, 18, 28, 8), Paint()..color = const Color(0xFFCFEFFF));
    c.drawOval(const Rect.fromLTWH(56, 18, 28, 8), Paint()..color = const Color(0xFFCFEFFF));
    c.drawOval(const Rect.fromLTWH(26, 28, 36, 30), Paint()..color = const Color(0xFFE8964A));
    c.drawCircle(const Offset(44, 42), 7, Paint()..color = const Color(0xFF1C2B3A));
    c.drawLine(const Offset(44, 58), const Offset(52, 78), Paint()..color = const Color(0xFFD8CFC0)..strokeWidth = 2.5);
    c.drawCircle(const Offset(54, 82), 15, Paint()..color = const Color(0x55FF8A2A));
    c.drawCircle(const Offset(54, 82), 9, Paint()..color = const Color(0xFFFF9A3C));
  }

  void _sperrstein(Canvas c) {
    // Etwas kleiner als die übrigen Zeichen, weil helle Wege und Ziel sonst größer wirken.
    c.save();
    c.translate(50, 52);
    c.scale(0.96);
    c.translate(-50, -52);
    // Drei Bahnen mit Querwegen, oben das Ziel, auf einem Weg ein Sperrstein, unten eine Figur.
    final road = Paint()
      ..color = const Color(0xFFFFF6DF)
      ..strokeWidth = 7
      ..strokeCap = StrokeCap.round;
    c.drawLine(const Offset(16, 78), const Offset(84, 78), road);
    c.drawLine(const Offset(16, 52), const Offset(84, 52), road);
    c.drawLine(const Offset(16, 28), const Offset(84, 28), road);
    c.drawLine(const Offset(30, 78), const Offset(30, 52), road);
    c.drawLine(const Offset(70, 52), const Offset(70, 28), road);
    c.drawLine(const Offset(50, 28), const Offset(50, 12), road);
    for (final p in const [Offset(30, 78), Offset(70, 78), Offset(30, 52), Offset(50, 52), Offset(70, 52), Offset(30, 28), Offset(50, 28), Offset(70, 28)]) {
      c.drawCircle(p, 4.5, Paint()..color = const Color(0xFFFFF6DF));
      c.drawCircle(p, 4.5, Paint()..style = PaintingStyle.stroke..strokeWidth = 1.2..color = Colors.black45);
    }
    // Ziel
    c.drawCircle(const Offset(50, 12), 8, Paint()..color = const Color(0xFFFFD54F));
    c.drawCircle(const Offset(50, 12), 8, Paint()..style = PaintingStyle.stroke..strokeWidth = 1.5..color = Colors.black54);
    // Sperrstein
    final stone = RRect.fromRectAndRadius(const Rect.fromLTWH(61, 36, 18, 26), const Radius.circular(5));
    c.drawShadow(Path()..addRRect(stone), Colors.black, 2, false);
    c.drawRRect(stone, Paint()..color = Colors.white);
    c.save();
    c.clipRRect(stone);
    final red = Paint()..color = const Color(0xFFD32F2F);
    for (var i = 0; i < 4; i++) {
      final x = 58.0 + i * 9;
      c.drawPath(Path()..moveTo(x, 62)..lineTo(x + 4.5, 62)..lineTo(x + 17, 36)..lineTo(x + 12.5, 36)..close(), red);
    }
    c.restore();
    c.drawRRect(stone, Paint()..style = PaintingStyle.stroke..strokeWidth = 1.4..color = const Color(0xFF5D1010));
    // Figur
    c.drawCircle(const Offset(30, 78), 7, Paint()..color = const Color(0xFFFDD835));
    c.drawCircle(const Offset(30, 78), 7, Paint()..style = PaintingStyle.stroke..strokeWidth = 1.5..color = Colors.black87);
    c.restore();
  }

  void _die(Canvas c, Rect r, double angle, List<Offset> pips) {
    c.save();
    c.translate(r.center.dx, r.center.dy);
    c.rotate(angle);
    c.translate(-r.center.dx, -r.center.dy);
    final rr = RRect.fromRectAndRadius(r, Radius.circular(r.width * 0.18));
    c.drawShadow(Path()..addRRect(rr), Colors.black, 2, false);
    c.drawRRect(rr, Paint()..color = Colors.white);
    c.drawRRect(rr, Paint()..color = Colors.black26..style = PaintingStyle.stroke..strokeWidth = 1);
    for (final p in pips) {
      c.drawCircle(Offset(r.left + p.dx * r.width, r.top + p.dy * r.height), r.width * 0.09, Paint()..color = _ink);
    }
    c.restore();
  }

  void _dice(Canvas c) {
    _die(c, const Rect.fromLTWH(10, 38, 44, 44), -0.25, const [Offset(0.25, 0.25), Offset(0.75, 0.25), Offset(0.5, 0.5), Offset(0.25, 0.75), Offset(0.75, 0.75)]);
    _die(c, const Rect.fromLTWH(50, 14, 40, 40), 0.3, const [Offset(0.25, 0.25), Offset(0.5, 0.5), Offset(0.75, 0.75)]);
  }

  void _backgammon(Canvas c) {
    const board = Rect.fromLTWH(8, 12, 84, 76);
    c.drawRRect(RRect.fromRectAndRadius(board, const Radius.circular(5)), Paint()..color = const Color(0xFF6D4C41));
    const w = 84 / 6;
    for (var i = 0; i < 6; i++) {
      final col = Paint()..color = i.isEven ? const Color(0xFFF5E6C8) : const Color(0xFFBF360C);
      final top = Path()
        ..moveTo(8 + i * w, 12)
        ..lineTo(8 + (i + 1) * w, 12)
        ..lineTo(8 + (i + 0.5) * w, 46)
        ..close();
      c.drawPath(top, col);
      final bottom = Path()
        ..moveTo(8 + i * w, 88)
        ..lineTo(8 + (i + 1) * w, 88)
        ..lineTo(8 + (i + 0.5) * w, 54)
        ..close();
      c.drawPath(bottom, Paint()..color = i.isEven ? const Color(0xFFBF360C) : const Color(0xFFF5E6C8));
    }
    void disc(double x, double y, Color col) {
      c.drawCircle(Offset(x, y), 6, Paint()..color = col);
      c.drawCircle(Offset(x, y), 6, Paint()..color = Colors.black54..style = PaintingStyle.stroke..strokeWidth = 1);
    }
    disc(8 + 0.5 * w, 82, const Color(0xFFEEEEEE));
    disc(8 + 0.5 * w, 70, const Color(0xFFEEEEEE));
    disc(8 + 5.5 * w, 18, const Color(0xFF263238));
    disc(8 + 5.5 * w, 30, const Color(0xFF263238));
  }
}
