import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:saber/data/phone_background.dart';

void main() {
  test('Großes Bild wird auf 1400 Pixel verkleinert, Seitenverhältnis bleibt', () {
    final big = img.Image(width: 3000, height: 2000);
    final out = PhoneBackground.shrinkToJpeg(Uint8List.fromList(img.encodePng(big)));
    final r = img.decodeJpg(out!)!;
    expect(r.width, 1400);
    expect(r.height, closeTo(933, 1));
  });

  test('Hochformat: Höhe wird begrenzt', () {
    final big = img.Image(width: 1000, height: 4000);
    final r = img.decodeJpg(PhoneBackground.shrinkToJpeg(Uint8List.fromList(img.encodePng(big)))!)!;
    expect(r.height, 1400);
    expect(r.width, 350);
  });

  test('Kleines Bild bleibt in der Größe; kaputte Datei ergibt null', () {
    final small = img.Image(width: 300, height: 200);
    final r = img.decodeJpg(PhoneBackground.shrinkToJpeg(Uint8List.fromList(img.encodePng(small)))!)!;
    expect(r.width, 300);
    expect(PhoneBackground.shrinkToJpeg(Uint8List.fromList([1, 2, 3])), isNull);
  });
}
