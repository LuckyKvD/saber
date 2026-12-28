import 'dart:convert';
import 'dart:typed_data';

/// Ein Bild über den Zellen. Lage und Größe in Pixeln des Blatts (Zoom 1).
class SheetImage {
  SheetImage({required this.bytes, required this.ext, this.x = 24, this.y = 24, this.w = 240, this.h = 180});

  /// Die Originaldatei, unverändert.
  final Uint8List bytes;

  /// Dateiendung ohne Punkt (png, jpg, emf …).
  final String ext;
  double x, y, w, h;

  /// Kann Feder das Format zeichnen? Andere bleiben trotzdem erhalten.
  bool get drawable => const {'png', 'jpg', 'jpeg', 'gif', 'bmp', 'webp'}.contains(ext);

  /// Mit [pool] (Rückgängig-Schritte) steht nur die Nummer im Text, die Daten liegen einmal im Speicher.
  Map<String, dynamic> toJson([List<Uint8List>? pool]) {
    var k = -1;
    if (pool != null) {
      k = pool.indexWhere((b) => identical(b, bytes));
      if (k < 0) {
        k = pool.length;
        pool.add(bytes);
      }
    }
    return {
      'e': ext,
      if (pool == null) 'd': base64Encode(bytes) else 'k': k,
      'p': [x, y, w, h],
    };
  }

  static SheetImage? fromJson(Map<String, dynamic> j, [List<Uint8List>? pool]) {
    final p = (j['p'] as List?)?.map((e) => (e as num).toDouble()).toList();
    final ext = j['e'];
    if (p == null || p.length != 4 || ext is! String || !RegExp(r'^[a-z0-9]{1,5}$').hasMatch(ext)) return null;
    Uint8List? bytes;
    final k = j['k'], d = j['d'];
    if (k is int) {
      if (pool != null && k >= 0 && k < pool.length) bytes = pool[k];
    } else if (d is String) {
      try {
        bytes = base64Decode(d);
      } on FormatException {
        return null;
      }
    }
    if (bytes == null || bytes.isEmpty) return null;
    return SheetImage(bytes: bytes, ext: ext, x: p[0], y: p[1], w: p[2], h: p[3]);
  }
}
