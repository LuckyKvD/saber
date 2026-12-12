import 'package:flutter_test/flutter_test.dart';
import 'package:saber/data/pdf_library/epub_tap.dart';

void main() {
  int? z(double dx, double dy, double ux, double uy, {double w = 1000, double h = 800}) =>
      EpubTap.zone(downX: dx, downY: dy, upX: ux, upY: uy, width: w, height: h);

  test('EPUB-Tipp: Zonen links, Mitte, rechts (Bildpunkte und Anteil)', () {
    expect(z(100, 400, 102, 401), -1);
    expect(z(900, 400, 899, 400), 1);
    expect(z(500, 400, 500, 400), 0);
    expect(z(0.1, 0.5, 0.1, 0.5), -1);
    expect(z(0.9, 0.5, 0.9, 0.5), 1);
    expect(z(0.5, 0.5, 0.5, 0.5), 0);
  });

  test('EPUB-Tipp: Wischen und Verschieben sind kein Tipp', () {
    expect(z(800, 400, 300, 400), isNull);
    expect(z(0.8, 0.5, 0.3, 0.5), isNull);
    expect(z(100, 100, 100, 500), isNull);
  });
}
