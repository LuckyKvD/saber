import 'package:flutter_test/flutter_test.dart';
import 'package:saber/data/weather/weather_service.dart';

void main() {
  final now = DateTime(2030, 5, 2, 15, 0);

  test('Frische Position: nur der Name', () {
    expect(Weather.placeLabel('Musterdorf', now.subtract(const Duration(minutes: 10)), now), 'Musterdorf');
    expect(Weather.placeLabel('Musterdorf', null, now), 'Musterdorf');
    expect(Weather.placeLabel('', null, now), 'Aktueller Standort');
  });

  test('Alte Position nennt ihren Stand', () {
    expect(Weather.placeLabel('Musterdorf', DateTime(2030, 5, 2, 9, 5), now), 'Musterdorf · Stand 09:05');
    expect(Weather.placeLabel('Musterdorf', DateTime(2030, 5, 1, 9, 5), now), 'Musterdorf · Stand 1.5.');
  });

  test('Neuer Name weit unter Dorfabstand', () {
    expect(Weather.renameKm, lessThan(0.5));
    expect(Weather.keepNameKm, greaterThan(Weather.renameKm));
  });
}
