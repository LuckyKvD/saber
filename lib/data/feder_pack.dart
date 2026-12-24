import 'dart:convert';
import 'dart:typed_data';

/// Behälter für Feder-Dokumente und -Präsentationen mit Bildern: JSON und dahinter die
/// Bilder unverändert als Binärblöcke (statt Base64 im JSON, das ein Drittel größer ist).
///
/// Aufbau: "FPK1", Länge des JSON, Anzahl Bilder, je Bild die Länge (alle 32 Bit, little
/// endian), JSON (UTF-8), Bilder. Dateien ohne diese Kennung sind reines JSON (bisherige
/// Fassung) und bleiben lesbar.
abstract class FederPack {
  static const _magic = [0x46, 0x50, 0x4B, 0x31]; // "FPK1"

  static bool isPacked(List<int> b) => b.length >= 12 && b[0] == _magic[0] && b[1] == _magic[1] && b[2] == _magic[2] && b[3] == _magic[3];

  static Uint8List pack(String json, List<Uint8List> blobs) {
    final text = utf8.encode(json);
    final head = ByteData(12 + 4 * blobs.length)
      ..setUint32(4, text.length, Endian.little)
      ..setUint32(8, blobs.length, Endian.little);
    for (var i = 0; i < blobs.length; i++) {
      head.setUint32(12 + 4 * i, blobs[i].length, Endian.little);
    }
    final h = head.buffer.asUint8List()..setRange(0, 4, _magic);
    final out = BytesBuilder(copy: false)
      ..add(h)
      ..add(text);
    blobs.forEach(out.add);
    return out.toBytes();
  }

  /// Zerlegt einen Behälter. Wirft [FormatException], wenn die Längen nicht genau passen.
  static ({String json, List<Uint8List> blobs}) unpack(Uint8List b) {
    const bad = FormatException('Die Datei ist beschädigt (Länge passt nicht).');
    if (!isPacked(b)) throw const FormatException('Kein Feder-Behälter.');
    final d = ByteData.sublistView(b);
    final textLength = d.getUint32(4, Endian.little);
    final count = d.getUint32(8, Endian.little);
    var at = 12 + 4 * count;
    if (at + textLength > b.length) throw bad;
    final json = utf8.decode(Uint8List.sublistView(b, at, at + textLength));
    at += textLength;
    final blobs = <Uint8List>[];
    for (var i = 0; i < count; i++) {
      final n = d.getUint32(12 + 4 * i, Endian.little);
      if (at + n > b.length) throw bad;
      blobs.add(Uint8List.sublistView(b, at, at + n));
      at += n;
    }
    if (at != b.length) throw bad;
    return (json: json, blobs: blobs);
  }

  /// Nur der JSON-Teil (z. B. für die Suche: Bilder werden nicht gebraucht).
  static String outline(Uint8List b) => isPacked(b) ? unpack(b).json : utf8.decode(b, allowMalformed: true);

  /// Der Inhalt als vollständiges JSON in der bisherigen Form (Bilder wieder als Base64),
  /// für alle Stellen, die mit Text arbeiten. Anderes (Tabellen, alte Dateien) bleibt wie es ist.
  static String text(Uint8List b) {
    if (!isPacked(b)) return utf8.decode(b);
    final p = unpack(b);
    final j = jsonDecode(p.json) as Map<String, dynamic>;
    final media = j['media'];
    if (media is List) j['media'] = [for (final i in media) base64Encode(p.blobs[i as int])];
    final images = j['im'];
    if (images is Map) {
      for (final e in images.values) {
        final m = e as Map;
        final i = m.remove('db');
        if (i is int) m['d'] = base64Encode(p.blobs[i]);
      }
    }
    return jsonEncode(j);
  }
}
