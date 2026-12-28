import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

/// Ein Bild über den Zellen. Lage und Größe in Pixeln des Blatts (Zoom 1);
/// gemeint ist der ungedrehte Rahmen, gedreht wird um seine Mitte.
class SheetImage {
  SheetImage({
    required this.bytes,
    required this.ext,
    this.x = 24,
    this.y = 24,
    this.w = 240,
    this.h = 180,
    this.rot = 0,
    this.cropL = 0,
    this.cropT = 0,
    this.cropR = 0,
    this.cropB = 0,
    this.flipH = false,
    this.flipV = false,
  });

  /// Die Originaldatei, unverändert.
  final Uint8List bytes;

  /// Dateiendung ohne Punkt (png, jpg, emf …).
  final String ext;
  double x, y, w, h;

  /// Drehung im Uhrzeigersinn in Grad.
  double rot;

  /// Zuschnitt je Seite als Anteil des Originals (0 … 0,95).
  double cropL, cropT, cropR, cropB;
  bool flipH, flipV;

  bool get cropped => cropL > 0 || cropT > 0 || cropR > 0 || cropB > 0;

  /// Excel rechnet den Ankerkasten eines quer gedrehten Bildes mit vertauschten Seiten.
  bool get sideways {
    final r = rot % 360;
    return (r > 45 && r <= 135) || (r > 225 && r <= 315);
  }

  /// Kann Feder das Format zeichnen? Andere bleiben trotzdem erhalten.
  bool get drawable => const {'png', 'jpg', 'jpeg', 'gif', 'bmp', 'webp'}.contains(ext);

  /// Größe des Originals in Zentimetern (aus dem Dateikopf; ohne Angabe 96 Punkte je Zoll).
  (double, double)? get naturalCm {
    final b = bytes;
    int be(int i, int n) {
      var v = 0;
      for (var k = 0; k < n; k++) {
        v = v * 256 + b[i + k];
      }
      return v;
    }

    double cm(int px, double dpi) => px / dpi * 2.54;
    if (b.length > 24 && b[0] == 0x89 && b[1] == 0x50) {
      var dx = 96.0, dy = 96.0;
      var i = 8;
      while (i + 8 <= b.length) {
        final len = be(i, 4);
        final type = String.fromCharCodes(b, i + 4, i + 8);
        if (type == 'IDAT') break;
        if (type == 'pHYs' && len == 9 && i + 17 <= b.length && b[i + 16] == 1) {
          dx = math.max(1, be(i + 8, 4) * 0.0254);
          dy = math.max(1, be(i + 12, 4) * 0.0254);
        }
        i += 12 + len;
      }
      return (cm(be(16, 4), dx), cm(be(20, 4), dy));
    }
    if (b.length > 4 && b[0] == 0xFF && b[1] == 0xD8) {
      var dx = 96.0, dy = 96.0;
      var i = 2;
      while (i + 9 < b.length && b[i] == 0xFF) {
        final marker = b[i + 1];
        final len = be(i + 2, 2);
        if (marker == 0xE0 && len >= 14 && i + 16 < b.length) {
          final unit = b[i + 11];
          final f = unit == 1 ? 1.0 : (unit == 2 ? 2.54 : 0.0);
          if (f > 0 && be(i + 12, 2) > 1) {
            dx = be(i + 12, 2) * f;
            dy = be(i + 14, 2) * f;
          }
        }
        if (marker >= 0xC0 && marker <= 0xCF && marker != 0xC4 && marker != 0xC8 && marker != 0xCC) {
          return (cm(be(i + 7, 2), dx), cm(be(i + 5, 2), dy));
        }
        i += 2 + len;
      }
    }
    return null;
  }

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
      if (rot != 0) 'r': rot,
      if (cropped) 'c': [cropL, cropT, cropR, cropB],
      if (flipH) 'fh': 1,
      if (flipV) 'fv': 1,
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
    final image = SheetImage(bytes: bytes, ext: ext, x: p[0], y: p[1], w: p[2], h: p[3], rot: (j['r'] as num?)?.toDouble() ?? 0, flipH: j['fh'] == 1, flipV: j['fv'] == 1);
    final c = (j['c'] as List?)?.map((e) => (e as num).toDouble().clamp(0.0, 0.95)).toList();
    if (c != null && c.length == 4) {
      image
        ..cropL = c[0]
        ..cropT = c[1]
        ..cropR = c[2]
        ..cropB = c[3];
    }
    return image;
  }
}
