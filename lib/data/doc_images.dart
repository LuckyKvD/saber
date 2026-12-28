import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:image/image.dart' as img;
import 'package:saber/data/documents.dart';

/// Verkleinertes, für das Dokument vorbereitetes Bild.
class PreparedImage {
  const PreparedImage(this.data, this.ext, this.width, this.height);
  final Uint8List data;
  final String ext; // jpg | png
  final int width, height;
}

/// Verkleinert ein Bild auf höchstens [maxSide] Pixel (längste Seite) und
/// kodiert es als JPEG (oder PNG, wenn es Transparenz enthält). Läuft in einem
/// eigenen Isolate.
Future<PreparedImage?> prepareDocImage(Uint8List bytes, {int maxSide = 1600}) =>
    compute(_prepare, <Object>[bytes, maxSide]);

PreparedImage? _prepare(List<Object> args) {
  final bytes = args[0] as Uint8List;
  final maxSide = args[1] as int;
  var im = img.decodeImage(bytes);
  if (im == null) return null;
  im = img.bakeOrientation(im);
  if (im.width > maxSide || im.height > maxSide) {
    im = im.width >= im.height
        ? img.copyResize(im, width: maxSide)
        : img.copyResize(im, height: maxSide);
  }
  // PNG (auch mit Palette) kann Transparenz haben: Alphakanal prüfen.
  final isPng = bytes.length > 8 && bytes[1] == 0x50 && bytes[2] == 0x4E && bytes[3] == 0x47;
  var alpha = false;
  if (isPng || im.numChannels == 4 || im.hasPalette) {
    final rgba = (im.numChannels == 4 && !im.hasPalette) ? im : im.convert(numChannels: 4);
    for (final px in rgba) {
      if (px.a < px.maxChannelValue) {
        alpha = true;
        break;
      }
    }
    if (alpha) im = rgba;
  }
  if (alpha) {
    return PreparedImage(Uint8List.fromList(img.encodePng(im)), 'png', im.width, im.height);
  }
  return PreparedImage(Uint8List.fromList(img.encodeJpg(im, quality: 85)), 'jpg', im.width, im.height);
}

/// Macht den Hintergrund (einfarbig oder Schachbrettmuster) durchsichtig.
///
/// Die Hintergrundfarben werden aus den vier Ecken bestimmt. [everywhere] =
/// false: nur Flächen, die vom Bildrand aus zusammenhängen; true: überall im
/// Bild. [maxSide] > 0 verkleinert vorher (für die Vorschau).
Future<PreparedImage?> removeImageBackground(
  Uint8List bytes, {
  int tolerance = 28,
  bool everywhere = false,
  int maxSide = 0,
}) => compute(_removeBg, <Object>[bytes, tolerance, everywhere, maxSide]);

PreparedImage? _removeBg(List<Object> args) {
  final bytes = args[0] as Uint8List;
  final tol = args[1] as int;
  final everywhere = args[2] as bool;
  final maxSide = args[3] as int;
  var im = img.decodeImage(bytes);
  if (im == null) return null;
  im = im.convert(numChannels: 4, format: img.Format.uint8);
  if (maxSide > 0 && (im.width > maxSide || im.height > maxSide)) {
    im = im.width >= im.height
        ? img.copyResize(im, width: maxSide)
        : img.copyResize(im, height: maxSide);
  }
  final w = im.width, h = im.height;
  final data = Uint8List.fromList(im.getBytes(order: img.ChannelOrder.rgba));

  // Hintergrundfarben aus den Ecken (16er-Raster, häufige Farben)
  final counts = <int, int>{};
  final cs = math.max(2, math.min(24, math.min(w, h) ~/ 8));
  void sample(int x0, int y0) {
    for (var y = y0; y < y0 + cs; y++) {
      for (var x = x0; x < x0 + cs; x++) {
        final i = (y * w + x) * 4;
        if (data[i + 3] < 16) continue;
        final k = ((data[i] >> 4) << 8) | ((data[i + 1] >> 4) << 4) | (data[i + 2] >> 4);
        counts[k] = (counts[k] ?? 0) + 1;
      }
    }
  }

  sample(0, 0);
  sample(w - cs, 0);
  sample(0, h - cs);
  sample(w - cs, h - cs);
  final palette = <List<int>>[];
  final minCount = cs * cs * 4 * 0.06;
  for (final e in counts.entries) {
    if (e.value < minCount) continue;
    palette.add([((e.key >> 8) & 15) * 16 + 8, ((e.key >> 4) & 15) * 16 + 8, (e.key & 15) * 16 + 8]);
  }
  if (palette.isEmpty) return PreparedImage(Uint8List.fromList(img.encodePng(im)), 'png', w, h);

  bool near(int i, int t) {
    if (data[i + 3] < 16) return true;
    for (final c in palette) {
      if ((data[i] - c[0]).abs() <= t && (data[i + 1] - c[1]).abs() <= t && (data[i + 2] - c[2]).abs() <= t) {
        return true;
      }
    }
    return false;
  }

  final gone = Uint8List(w * h);
  if (everywhere) {
    for (var p = 0; p < w * h; p++) {
      if (near(p * 4, tol)) gone[p] = 1;
    }
  } else {
    final stack = <int>[];
    void push(int p) {
      if (gone[p] == 0 && near(p * 4, tol)) {
        gone[p] = 1;
        stack.add(p);
      }
    }

    for (var x = 0; x < w; x++) {
      push(x);
      push((h - 1) * w + x);
    }
    for (var y = 0; y < h; y++) {
      push(y * w);
      push(y * w + w - 1);
    }
    while (stack.isNotEmpty) {
      final p = stack.removeLast();
      final x = p % w, y = p ~/ w;
      if (x > 0) push(p - 1);
      if (x < w - 1) push(p + 1);
      if (y > 0) push(p - w);
      if (y < h - 1) push(p + w);
    }
  }
  // Rand glätten: angrenzende, fast hintergrundfarbene Pixel mit entfernen
  final fringe = <int>[];
  for (var y = 1; y < h - 1; y++) {
    for (var x = 1; x < w - 1; x++) {
      final p = y * w + x;
      if (gone[p] == 1) continue;
      if ((gone[p - 1] | gone[p + 1] | gone[p - w] | gone[p + w]) == 1 && near(p * 4, tol * 2)) {
        fringe.add(p);
      }
    }
  }
  for (final p in fringe) {
    gone[p] = 1;
  }
  for (var p = 0; p < w * h; p++) {
    if (gone[p] == 1) data[p * 4 + 3] = 0;
  }
  final out = img.Image.fromBytes(
    width: w,
    height: h,
    bytes: data.buffer,
    numChannels: 4,
    order: img.ChannelOrder.rgba,
  );
  return PreparedImage(Uint8List.fromList(img.encodePng(out)), 'png', w, h);
}

/// Zwischenspeicher für dekodierte Bilder (nur im Speicher).
abstract class ImageStore {
  static final _images = <String, ui.Image>{};
  static final _loading = <String>{};
  static final _failed = <String>{};

  /// Zählt hoch, wenn ein Bild fertig dekodiert ist (Anzeige neu zeichnen).
  static final changes = ValueNotifier<int>(0);

  static ui.Image? get(String id) => _images[id];

  /// Liefert das Bild oder startet das Dekodieren und liefert null.
  static ui.Image? request(String id, DocImage meta) {
    if (meta.rows != null || meta.shape != null) return null;
    final i = _images[id];
    if (i != null) return i;
    if (!_failed.contains(id) && _loading.add(id)) {
      _decode(id, meta.data);
    }
    return null;
  }

  static Future<void> _decode(String id, Uint8List data) async {
    try {
      final codec = await ui.instantiateImageCodec(data);
      final frame = await codec.getNextFrame();
      _images[id] = frame.image;
    } catch (_) {
      _failed.add(id);
    } finally {
      _loading.remove(id);
      changes.value++;
    }
  }

  /// Verwirft das dekodierte Bild (nach Änderung der Bilddaten).
  static void evict(String id) {
    _images.remove(id);
    _failed.remove(id);
    changes.value++;
  }

  /// Dekodiert alle Bilder eines Dokuments im Voraus.
  static void preload(Map<String, DocImage> images) {
    for (final e in images.entries) {
      request(e.key, e.value);
    }
  }
}
