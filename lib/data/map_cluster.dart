import 'dart:math';

/// Eine Gruppe nahe beieinander liegender Punkte auf der Karte.
class MapCluster {
  MapCluster(this.indices, this.lat, this.lon);

  final List<int> indices;
  final double lat, lon;

  int get count => indices.length;
}

/// Fasst Punkte zusammen, die bei Zoomstufe [zoom] in dasselbe Feld von [cell] Bildpunkten fallen
/// (Web-Mercator, Kachelgröße 256). So bleibt die Karte auch mit tausenden Orten flüssig.
List<MapCluster> clusterPoints(List<(double lat, double lon)> points, double zoom, {double cell = 64}) {
  final scale = 256 * pow(2, zoom) / cell;
  final groups = <(int, int), List<int>>{};
  for (var i = 0; i < points.length; i++) {
    final (lat, lon) = points[i];
    final s = sin(lat.clamp(-85.0, 85.0) * pi / 180);
    final x = (lon + 180) / 360;
    final y = 0.5 - log((1 + s) / (1 - s)) / (4 * pi);
    groups.putIfAbsent(((x * scale).floor(), (y * scale).floor()), () => []).add(i);
  }
  return [
    for (final g in groups.values)
      MapCluster(
        g,
        g.fold(0.0, (v, i) => v + points[i].$1) / g.length,
        g.fold(0.0, (v, i) => v + points[i].$2) / g.length,
      ),
  ];
}
