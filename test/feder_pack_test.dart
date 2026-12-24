import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:saber/data/documents.dart';
import 'package:saber/data/feder_pack.dart';
import 'package:saber/data/pptx/pptx_model.dart';
import 'package:saber/data/pptx/pres_codec.dart';

void main() {
  final picture = Uint8List.fromList(List.generate(30000, (i) => i * 7 & 255));

  test('Dokument mit Bild: kleiner, gleich nach dem Lesen, alte Fassung bleibt lesbar', () {
    final doc = FederDoc(delta: [{'insert': 'Hallo Ärger\n'}], images: {'a': DocImage(data: picture, ext: 'jpg', wPt: 10, hPt: 20)});
    final packed = doc.toBytes();
    final old = doc.toJsonString();
    expect(FederPack.isPacked(packed), isTrue);
    expect(packed.length, lessThan(utf8.encode(old).length * 0.8));
    final back = FederDoc.fromBytes(packed);
    expect(back.images['a']!.data, picture);
    expect(back.delta, doc.delta);
    expect(FederDoc.fromBytes(Uint8List.fromList(utf8.encode(old))).images['a']!.data, picture);
    // Stellen, die mit Text arbeiten, sehen dasselbe wie früher.
    expect(FederDoc.fromJsonString(FederPack.text(packed)).images['a']!.data, picture);
    expect(FederPack.outline(packed), contains('Hallo Ärger'));
  });

  test('Ohne Bilder bleibt es reines JSON', () {
    final bytes = FederDoc(delta: [{'insert': 'x\n'}]).toBytes();
    expect(FederPack.isPacked(bytes), isFalse);
    expect(utf8.decode(bytes), startsWith('{'));
  });

  test('Präsentation mit Bild: Behälter, gleiches Ergebnis', () {
    final deck = PptxDeck(width: 960, height: 540, slides: [PptxSlide(backgroundImage: picture, shapes: [])]);
    final packed = PresCodec.encodeBytes(deck);
    expect(FederPack.isPacked(packed), isTrue);
    expect(PresCodec.decodeBytes(packed).slides.first.backgroundImage, picture);
    expect(PresCodec.decode(FederPack.text(packed)).slides.first.backgroundImage, picture);
    expect(PresCodec.decodeBytes(Uint8List.fromList(utf8.encode(PresCodec.encode(deck)))).slides.first.backgroundImage, picture);
  });

  test('Abgeschnittene Datei wird abgelehnt', () {
    final packed = FederPack.pack('{}', [picture]);
    final cut = Uint8List.sublistView(packed, 0, packed.length - 1);
    expect(() => FederPack.unpack(cut), throwsFormatException);
    expect(() => PresCodec.decodeBytes(cut), throwsA(isA<PptxException>()));
  });
}
