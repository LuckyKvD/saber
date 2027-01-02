import 'package:flutter_test/flutter_test.dart';
import 'package:saber/data/flight_path.dart';

void main() {
  test('Entfernung, Bogen und Beschriftung', () {
    // Ein Grad am Äquator sind rund 111 km.
    expect(FlightPath.km((0, 0), (0, 1)), closeTo(111.2, 0.5));
    final arc = FlightPath.arc((50, 0), (50, 90));
    expect(arc.first.$1, closeTo(50, 1e-6));
    expect(arc.last.$2, closeTo(90, 1e-6));
    // Der Großkreis wölbt sich nach Norden.
    expect(arc[arc.length ~/ 2].$1, greaterThan(55));
    // Über die Datumsgrenze ohne Sprung.
    final east = FlightPath.arc((0, 170), (0, -170));
    expect(east.last.$2, closeTo(190, 1e-6));
    expect(FlightPath.label(8.4), '8 km');
    expect(FlightPath.label(12345), '12.345 km');
  });
}
