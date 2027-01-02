import 'dart:math';

/// Luftlinie (Großkreis) zwischen zwei Orten, Koordinaten als (Breite, Länge) in Grad.
abstract class FlightPath {
  static const _earthKm = 6371.0;

  static double _rad(double deg) => deg * pi / 180;
  static double _deg(double rad) => rad * 180 / pi;

  static double km((double, double) a, (double, double) b) {
    final dLat = _rad(b.$1 - a.$1), dLon = _rad(b.$2 - a.$2);
    final h = pow(sin(dLat / 2), 2) + cos(_rad(a.$1)) * cos(_rad(b.$1)) * pow(sin(dLon / 2), 2);
    return 2 * _earthKm * asin(min(1, sqrt(h)));
  }

  /// Punkte für die gezeichnete Linie: ein deutlicher Bogen von [a] nach [b], auf der
  /// Karte (Mercator) immer nach oben gewölbt, auch bei kurzen Strecken. Nur Zeichnung,
  /// die Entfernung kommt aus [km]. Die Länge läuft ohne Sprung an der Datumsgrenze weiter.
  static List<(double, double)> bow((double, double) a, (double, double) b, {int steps = 48, double bulge = 0.22}) {
    final x1 = a.$2, y1 = _mercator(a.$1);
    var dx = b.$2 - x1;
    while (dx > 180) {
      dx -= 360;
    }
    while (dx < -180) {
      dx += 360;
    }
    final dy = _mercator(b.$1) - y1;
    // Senkrecht zur Strecke, nach Norden (bei Nord-Süd-Strecken nach Westen).
    var nx = -dy, ny = dx;
    if (ny < 0 || (ny == 0 && nx > 0)) {
      nx = -nx;
      ny = -ny;
    }
    // Stützpunkt der Bezierkurve: doppelt so weit wie die gewünschte Wölbung.
    final cx = x1 + dx / 2 + nx * bulge * 2, cy = y1 + dy / 2 + ny * bulge * 2;
    return [
      for (var i = 0; i <= steps; i++)
        () {
          final t = i / steps, u = 1 - t;
          final x = u * u * x1 + 2 * u * t * cx + t * t * (x1 + dx);
          final y = u * u * y1 + 2 * u * t * cy + t * t * (y1 + dy);
          return (_latitude(y).clamp(-85.0, 85.0), x);
        }(),
    ];
  }

  /// Breite als Höhe auf der Karte, in denselben Einheiten wie die Länge.
  static double _mercator(double lat) => _deg(log(tan(pi / 4 + _rad(lat.clamp(-85.0, 85.0)) / 2)));
  static double _latitude(double y) => _deg(2 * atan(exp(_rad(y))) - pi / 2);

  /// „8 km“, „1.234 km“.
  static String label(double km) {
    final s = km.round().toString();
    final b = StringBuffer();
    for (var i = 0; i < s.length; i++) {
      if (i > 0 && (s.length - i) % 3 == 0) b.write('.');
      b.write(s[i]);
    }
    return '$b km';
  }
}
