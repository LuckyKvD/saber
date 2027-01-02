import 'package:flutter_test/flutter_test.dart';
import 'package:saber/data/flight_path.dart';

void main() {
  test('Entfernung, Bogen und Beschriftung', () {
    // Ein Grad am Äquator sind rund 111 km.
    expect(FlightPath.km((0, 0), (0, 1)), closeTo(111.2, 0.5));
    final bow = FlightPath.bow((50, 0), (50, 2));
    expect(bow.first.$1, closeTo(50, 1e-6));
    expect(bow.last.$2, closeTo(2, 1e-6));
    // Auch eine kurze Strecke ist sichtbar nach Norden gebogen, in beide Richtungen.
    expect(bow[bow.length ~/ 2].$1, greaterThan(50.2));
    expect(FlightPath.bow((50, 2), (50, 0))[24].$1, greaterThan(50.2));
    // Über die Datumsgrenze ohne Sprung.
    final east = FlightPath.bow((0, 170), (0, -170));
    expect(east.last.$2, closeTo(190, 1e-6));
    expect(FlightPath.label(8.4), '8 km');
    expect(FlightPath.label(12345), '12.345 km');
  });
}
