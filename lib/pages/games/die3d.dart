import 'dart:async';
import 'dart:math';
import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';

/// Drehung als Quaternion (nur was der Würfel braucht).
class _Q {
  const _Q(this.w, this.x, this.y, this.z);

  static const id = _Q(1, 0, 0, 0);

  factory _Q.axis(double x, double y, double z, double a) {
    final s = sin(a / 2);
    return _Q(cos(a / 2), x * s, y * s, z * s);
  }

  final double w, x, y, z;

  _Q operator *(_Q o) => _Q(
    w * o.w - x * o.x - y * o.y - z * o.z,
    w * o.x + x * o.w + y * o.z - z * o.y,
    w * o.y - x * o.z + y * o.w + z * o.x,
    w * o.z + x * o.y - y * o.x + z * o.w,
  );

  _Q norm() {
    final n = sqrt(w * w + x * x + y * y + z * z);
    return _Q(w / n, x / n, y / n, z / n);
  }

  _Q slerp(_Q b, double t) {
    var d = w * b.w + x * b.x + y * b.y + z * b.z;
    var bw = b.w, bx = b.x, by = b.y, bz = b.z;
    if (d < 0) {
      d = -d;
      bw = -bw;
      bx = -bx;
      by = -by;
      bz = -bz;
    }
    if (d > 0.9995) return _Q(w + (bw - w) * t, x + (bx - x) * t, y + (by - y) * t, z + (bz - z) * t).norm();
    final th = acos(d);
    final s = sin(th);
    final a = sin((1 - t) * th) / s;
    final c = sin(t * th) / s;
    return _Q(a * w + c * bw, a * x + c * bx, a * y + c * by, a * z + c * bz);
  }

  /// Dreht den Vektor (vx, vy, vz).
  (double, double, double) rot(double vx, double vy, double vz) {
    final tx = 2 * (y * vz - z * vy), ty = 2 * (z * vx - x * vz), tz = 2 * (x * vy - y * vx);
    return (vx + w * tx + (y * tz - z * ty), vy + w * ty + (z * tx - x * tz), vz + w * tz + (x * ty - y * tx));
  }
}

/// Eine Würfelfläche: Augenzahl, Blickrichtung (Normale) und die beiden Kantenrichtungen.
class _Face {
  const _Face(this.value, this.n, this.u, this.v);

  final int value;
  final (double, double, double) n, u, v;
}

const _faces = <_Face>[
  _Face(1, (0, 0, 1), (1, 0, 0), (0, 1, 0)),
  _Face(6, (0, 0, -1), (-1, 0, 0), (0, 1, 0)),
  _Face(2, (0, 1, 0), (1, 0, 0), (0, 0, -1)),
  _Face(5, (0, -1, 0), (1, 0, 0), (0, 0, 1)),
  _Face(3, (1, 0, 0), (0, 0, -1), (0, 1, 0)),
  _Face(4, (-1, 0, 0), (0, 0, 1), (0, 1, 0)),
];

/// Drehung, die die Fläche [v] dem Betrachter zuwendet.
_Q _facing(int v) => switch (v) {
  6 => _Q.axis(1, 0, 0, pi),
  2 => _Q.axis(1, 0, 0, pi / 2),
  5 => _Q.axis(1, 0, 0, -pi / 2),
  3 => _Q.axis(0, 1, 0, -pi / 2),
  4 => _Q.axis(0, 1, 0, pi / 2),
  _ => _Q.id,
};

/// Fester Blickwinkel: von schräg oben, damit man drei Flächen sieht.
final _view = _Q.axis(1, 0, 0, -0.3) * _Q.axis(0, 1, 0, 0.18);

const _pips = <int, List<(int, int)>>{
  1: [(1, 1)],
  2: [(0, 0), (2, 2)],
  3: [(0, 0), (1, 1), (2, 2)],
  4: [(0, 0), (2, 0), (0, 2), (2, 2)],
  5: [(0, 0), (2, 0), (1, 1), (0, 2), (2, 2)],
  6: [(0, 0), (2, 0), (0, 1), (2, 1), (0, 2), (2, 2)],
};

/// Ein richtiger 3D-Würfel. Solange [rolling] gilt, springt und taumelt er; sobald es endet,
/// dreht er weich auf die Augenzahl [value] aus.
class Die3D extends StatefulWidget {
  const Die3D({super.key, required this.value, required this.size, required this.rolling, required this.color, this.ring = false, this.dim = false, this.body});

  final int value;
  final double size;
  final bool rolling;

  /// Farbe der Kanten (Sitzfarbe).
  final Color color;

  /// Goldener Ring: dieser Würfel darf jetzt geworfen werden.
  final bool ring;
  final bool dim;

  /// Körperfarbe des Würfels; ohne Angabe elfenbeinfarben.
  final Color? body;

  @override
  State<Die3D> createState() => _Die3DState();
}

class _Die3DState extends State<Die3D> with TickerProviderStateMixin {
  late final AnimationController _roll = AnimationController(vsync: this, duration: const Duration(milliseconds: 1000));
  late final AnimationController _settle = AnimationController(vsync: this, duration: const Duration(milliseconds: 520));
  _Q _snap = _Q.id;

  _Q _spin(double t) {
    // ganze Umdrehungen je Durchlauf, damit die Schleife nahtlos ist
    return _Q.axis(1, 0, 0, t * 2 * pi * 2) * _Q.axis(0, 1, 0, t * 2 * pi * 3) * _Q.axis(0, 0, 1, t * 2 * pi);
  }

  @override
  void initState() {
    super.initState();
    if (widget.rolling) _roll.repeat();
  }

  @override
  void didUpdateWidget(Die3D old) {
    super.didUpdateWidget(old);
    if (widget.rolling && !old.rolling) {
      _settle.reset();
      _roll.repeat();
    } else if (!widget.rolling && old.rolling) {
      _snap = _spin(_roll.value);
      _roll.stop();
      unawaited(_settle.forward(from: 0));
    }
  }

  @override
  void dispose() {
    _roll.dispose();
    _settle.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final end = _facing(widget.value.clamp(1, 6));
    return Opacity(
      opacity: widget.dim ? 0.3 : 1,
      child: SizedBox.square(
        dimension: widget.size,
        child: AnimatedBuilder(
          animation: Listenable.merge([_roll, _settle]),
          builder: (context, _) {
            _Q q;
            var lift = 0.0;
            if (widget.rolling) {
              q = _spin(_roll.value);
              lift = sin(_roll.value * 2 * pi * 2).abs() * 0.28;
            } else if (_settle.isAnimating) {
              final s = Curves.easeOutCubic.transform(_settle.value);
              q = _snap.slerp(end, s);
              lift = sin(_settle.value * pi) * (1 - _settle.value) * 0.18;
            } else {
              q = end;
            }
            return CustomPaint(
              key: const Key('die3d'),
              painter: _DiePainter(_view * q, widget.color, widget.ring, lift, widget.body),
            );
          },
        ),
      ),
    );
  }
}

class _DiePainter extends CustomPainter {
  _DiePainter(this.q, this.color, this.ring, this.lift, this.body);

  final Color? body;
  final _Q q;
  final Color color;
  final bool ring;
  final double lift;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final a = w * 0.28; // halbe Kantenlänge
    final cx = w / 2, cy = w / 2 - lift * w * 0.5;
    // Schatten auf dem Tisch
    final sh = 1 - lift * 1.2;
    canvas.drawOval(
      Rect.fromCenter(center: Offset(w / 2, w * 0.86), width: w * 0.62 * sh, height: w * 0.16 * sh),
      Paint()
        ..color = const Color(0x66000000)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 4),
    );
    if (ring) {
      canvas.drawCircle(Offset(w / 2, w / 2), w * 0.5 - 1.5, Paint()
        ..color = Colors.amber
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3);
    }
    const light = (-0.35, 0.6, 0.72);
    final vis = <(double, _Face, (double, double, double), (double, double, double), (double, double, double))>[];
    for (final f in _faces) {
      final n = q.rot(f.n.$1, f.n.$2, f.n.$3);
      if (n.$3 <= 0.02) continue;
      vis.add((n.$3, f, n, q.rot(f.u.$1, f.u.$2, f.u.$3), q.rot(f.v.$1, f.v.$2, f.v.$3)));
    }
    for (final e in vis) {
      final f = e.$2, n = e.$3, u = e.$4, v = e.$5;
      final lum = (n.$1 * light.$1 + n.$2 * light.$2 + n.$3 * light.$3).clamp(0.0, 1.0);
      final b = body;
      final shade = b == null
          ? Color.lerp(const Color(0xFFB9B2A0), const Color(0xFFFFFDF5), 0.35 + 0.65 * lum)!
          : Color.lerp(Color.lerp(b, const Color(0xFF000000), 0.45)!, Color.lerp(b, const Color(0xFFFFFFFF), 0.25)!, 0.35 + 0.65 * lum)!;
      final ox = cx + a * (n.$1 - u.$1 - v.$1);
      final oy = cy - a * (n.$2 - u.$2 - v.$2);
      final m = Float64List.fromList([
        2 * a * u.$1, -2 * a * u.$2, 0, 0,
        2 * a * v.$1, -2 * a * v.$2, 0, 0,
        0, 0, 1, 0,
        ox, oy, 0, 1,
      ]);
      canvas.save();
      canvas.transform(m);
      final rr = RRect.fromRectAndRadius(const Rect.fromLTWH(0, 0, 1, 1), const Radius.circular(0.16));
      canvas.drawRRect(rr, Paint()..color = shade);
      canvas.drawRRect(rr, Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = 0.05);
      final pip = Paint()..color = (body != null && body!.computeLuminance() < 0.45) ? const Color(0xFFFFFFFF) : const Color(0xFF222222);
      for (final p in _pips[f.value]!) {
        canvas.drawCircle(Offset(0.24 + 0.26 * p.$1, 0.24 + 0.26 * p.$2), 0.085, pip);
      }
      canvas.restore();
    }
  }

  @override
  bool shouldRepaint(_DiePainter old) => old.q != q || old.ring != ring || old.lift != lift || old.color != color || old.body != body;
}
