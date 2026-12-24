import 'dart:math';

import 'package:flutter/widgets.dart';
import 'package:saber/data/games/game_sound.dart';

enum WeatherFx {
  rain,
  snow,
  sun,
  moon,
  fog,
  clouds,
  storm;

  /// Zum Wettercode (WMO); nachts wird aus der Sonne der Mond.
  static WeatherFx of(int code, DateTime now) {
    if (code >= 95) return storm;
    if ((code >= 71 && code <= 77) || code == 85 || code == 86) return snow;
    if ((code >= 51 && code <= 67) || (code >= 80 && code <= 82)) return rain;
    if (code == 45 || code == 48) return fog;
    if (code <= 2) return now.hour >= 7 && now.hour < 19 ? sun : moon;
    return clouds;
  }
}

/// Spielt das Wetter einmal kurz über den ganzen Bildschirm. Berührungen gehen
/// hindurch, danach bleibt nichts zurück.
abstract class WeatherEffect {
  static const duration = Duration(milliseconds: 2400);
  static OverlayEntry? _current;

  static void play(BuildContext context, WeatherFx fx) {
    if (_current != null) return;
    final overlay = Overlay.of(context, rootOverlay: true);
    late final OverlayEntry entry;
    entry = OverlayEntry(
      builder: (_) => Positioned.fill(
        child: IgnorePointer(
          child: _Player(
            fx: fx,
            onDone: () {
              entry.remove();
              entry.dispose();
              _current = null;
            },
          ),
        ),
      ),
    );
    _current = entry;
    overlay.insert(entry);
    if (fx == WeatherFx.storm) GameSound.thunder();
  }
}

class _Player extends StatefulWidget {
  const _Player({required this.fx, required this.onDone});
  final WeatherFx fx;
  final VoidCallback onDone;

  @override
  State<_Player> createState() => _PlayerState();
}

class _PlayerState extends State<_Player> with SingleTickerProviderStateMixin {
  late final _c = AnimationController(vsync: this, duration: WeatherEffect.duration);

  @override
  void initState() {
    super.initState();
    _c.forward().whenComplete(widget.onDone);
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => CustomPaint(
    key: const Key('weather-effect'),
    painter: WeatherPainter(widget.fx, _c),
    size: Size.infinite,
  );
}

class WeatherPainter extends CustomPainter {
  WeatherPainter(this.fx, this.time) : super(repaint: time);
  final WeatherFx fx;
  final Animation<double> time;

  @override
  void paint(Canvas canvas, Size size) {
    final t = time.value;
    // Weich ein- und ausblenden.
    final fade = (min(t * 5, (1 - t) * 4)).clamp(0.0, 1.0);
    final random = Random(3);
    Paint fill(Color c, double alpha) => Paint()..color = c.withValues(alpha: alpha * fade);

    void drops(int n, double alpha) {
      final p = Paint()
        ..color = const Color(0xFF4A90D9).withValues(alpha: alpha * fade)
        ..strokeWidth = 2
        ..strokeCap = StrokeCap.round;
      for (var i = 0; i < n; i++) {
        final x = random.nextDouble() * size.width;
        final y = ((random.nextDouble() + t * (1.6 + random.nextDouble())) % 1) * (size.height + 40) - 20;
        canvas.drawLine(Offset(x, y), Offset(x - 3, y + 16), p);
      }
    }

    void cloud(Offset c, double r, double alpha) {
      final p = fill(const Color(0xFF9AA7B4), alpha);
      canvas
        ..drawCircle(c, r, p)
        ..drawCircle(c + Offset(r * 0.9, r * 0.2), r * 0.75, p)
        ..drawCircle(c - Offset(r * 0.9, -r * 0.25), r * 0.7, p);
    }

    switch (fx) {
      case WeatherFx.rain:
        drops(140, 0.55);
      case WeatherFx.storm:
        cloud(Offset(size.width * 0.3, 40), 60, 0.6);
        cloud(Offset(size.width * 0.75, 60), 70, 0.6);
        drops(180, 0.6);
        if ((t > 0.3 && t < 0.36) || (t > 0.42 && t < 0.45)) {
          canvas.drawRect(Offset.zero & size, Paint()..color = const Color(0xFFFFFFFF).withValues(alpha: 0.6));
        }
      case WeatherFx.snow:
        for (var i = 0; i < 90; i++) {
          final speed = 0.35 + random.nextDouble() * 0.45;
          final x = random.nextDouble() * size.width + sin(t * 6 + i) * 14;
          final y = ((random.nextDouble() + t * speed) % 1) * size.height;
          final r = 2 + random.nextDouble() * 3;
          // Dunkler Rand, damit die Flocken auch auf hellem Grund sichtbar sind.
          canvas
            ..drawCircle(Offset(x, y), r + 1, fill(const Color(0xFF7FA6C9), 0.7))
            ..drawCircle(Offset(x, y), r, fill(const Color(0xFFFFFFFF), 1));
        }
      case WeatherFx.sun:
        final rise = Curves.easeOutCubic.transform(min(1, t * 1.5));
        final c = Offset(size.width / 2, size.height * (1.05 - 0.75 * rise));
        const yellow = Color(0xFFFFC107);
        canvas
          ..drawCircle(c, size.shortestSide * 0.32, fill(yellow, 0.14))
          ..drawCircle(c, size.shortestSide * 0.22, fill(yellow, 0.22));
        final ray = Paint()
          ..color = yellow.withValues(alpha: 0.75 * fade)
          ..strokeWidth = 5
          ..strokeCap = StrokeCap.round;
        final r = size.shortestSide * 0.12;
        for (var i = 0; i < 12; i++) {
          final a = i * pi / 6 + t;
          final d = Offset(cos(a), sin(a));
          canvas.drawLine(c + d * (r * 1.3), c + d * (r * 1.8), ray);
        }
        canvas.drawCircle(c, r, fill(yellow, 0.95));
      case WeatherFx.moon:
        canvas.drawRect(Offset.zero & size, fill(const Color(0xFF0D1B3D), 0.35));
        final rise = Curves.easeOutCubic.transform(min(1, t * 1.5));
        final c = Offset(size.width * 0.6, size.height * (0.9 - 0.6 * rise));
        final r = size.shortestSide * 0.11;
        final moon = Path.combine(
          PathOperation.difference,
          Path()..addOval(Rect.fromCircle(center: c, radius: r)),
          Path()..addOval(Rect.fromCircle(center: c + Offset(r * 0.55, -r * 0.3), radius: r * 0.9)),
        );
        canvas.drawPath(moon, fill(const Color(0xFFFFF3C4), 1));
        for (var i = 0; i < 40; i++) {
          final s = Offset(random.nextDouble() * size.width, random.nextDouble() * size.height * 0.7);
          canvas.drawCircle(s, 1.5 + sin(t * 10 + i).abs(), fill(const Color(0xFFFFFFFF), 0.9));
        }
      case WeatherFx.fog:
        for (var i = 0; i < 7; i++) {
          final y = size.height * (i + 0.5) / 7;
          final dx = (i.isEven ? 1 : -1) * (t - 0.5) * size.width * 0.35;
          canvas.drawOval(
            Rect.fromCenter(center: Offset(size.width / 2 + dx, y), width: size.width * 1.4, height: size.height / 6),
            fill(const Color(0xFFB7BEC6), 0.55)..maskFilter = const MaskFilter.blur(BlurStyle.normal, 30),
          );
        }
      case WeatherFx.clouds:
        for (var i = 0; i < 6; i++) {
          final r = 36 + random.nextDouble() * 40;
          final x = random.nextDouble() * size.width + (t - 0.5) * size.width * 0.5;
          cloud(Offset(x, 60 + random.nextDouble() * size.height * 0.4), r, 0.5);
        }
    }
  }

  @override
  bool shouldRepaint(WeatherPainter old) => old.fx != fx;
}
