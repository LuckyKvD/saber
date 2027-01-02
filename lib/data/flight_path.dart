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

  /// Punkte auf dem Bogen von [a] nach [b]; die Länge läuft ohne Sprung an der Datumsgrenze weiter.
  static List<(double, double)> arc((double, double) a, (double, double) b, {int steps = 48}) {
    final d = km(a, b) / _earthKm;
    if (d < 1e-6 || d > pi - 1e-3) return [a, b];
    final la1 = _rad(a.$1), lo1 = _rad(a.$2), la2 = _rad(b.$1), lo2 = _rad(b.$2);
    final out = <(double, double)>[];
    var last = a.$2;
    for (var i = 0; i <= steps; i++) {
      final f = i / steps;
      final p = sin((1 - f) * d) / sin(d), q = sin(f * d) / sin(d);
      final x = p * cos(la1) * cos(lo1) + q * cos(la2) * cos(lo2);
      final y = p * cos(la1) * sin(lo1) + q * cos(la2) * sin(lo2);
      final z = p * sin(la1) + q * sin(la2);
      var lon = _deg(atan2(y, x));
      while (lon - last > 180) {
        lon -= 360;
      }
      while (lon - last < -180) {
        lon += 360;
      }
      last = lon;
      out.add((_deg(atan2(z, sqrt(x * x + y * y))), lon));
    }
    return out;
  }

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
