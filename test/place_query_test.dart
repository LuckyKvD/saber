import 'package:flutter_test/flutter_test.dart';
import 'package:saber/data/weather/weather_places.dart';

void main() {
  test('Zusätze zum Ortsnamen fallen nacheinander weg', () {
    expect(PlaceQuery.variants('Musterdorf'), ['Musterdorf']);
    expect(PlaceQuery.variants('Musterdorf Musterland'), contains('Musterdorf'));
    expect(PlaceQuery.variants('Musterdorf / Musterland')[1], 'Musterdorf');
    expect(PlaceQuery.variants('Musterdorf, Musterland')[1], 'Musterdorf');
    expect(PlaceQuery.variants('Musterdorf (Musterland)')[1], 'Musterdorf');
    expect(PlaceQuery.variants('12345 Musterdorf')[1], 'Musterdorf');
    expect(PlaceQuery.variants('Gemeinde Musterdorf'), contains('Musterdorf'));
    // Halbe Namen wie „Bad“ oder „Gemeinde“ werden nie allein gesucht.
    expect(PlaceQuery.variants('Bad Musterdorf'), isNot(contains('Bad')));
    expect(PlaceQuery.variants('Gemeinde Musterdorf'), isNot(contains('Gemeinde')));
    expect(PlaceQuery.variants('12345'), ['12345']);
  });

  test('Passende Region steht oben, sonst bleibt die Reihenfolge', () {
    const a = WxPlace(name: 'Musterdorf', detail: 'Kreis Eins, Nordland', lat: 50, lon: 8);
    const b = WxPlace(name: 'Musterdorf', detail: 'Kreis Zwei, Südland', lat: 49, lon: 9);
    expect(PlaceQuery.ranked([a, b], 'Musterdorf Südland').first, b);
    expect(PlaceQuery.ranked([a, b], 'Musterdorf').first, a);
  });
}
