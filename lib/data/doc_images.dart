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

  /// Dekodiert alle Bilder eines Dokuments im Voraus.
  static void preload(Map<String, DocImage> images) {
    for (final e in images.entries) {
      request(e.key, e.value);
    }
  }
}
