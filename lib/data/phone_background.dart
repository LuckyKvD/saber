import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:image/image.dart' as img;
import 'package:path_provider/path_provider.dart';

/// Eigenes Hintergrundbild für den Anrufbildschirm. Die Datei liegt in den Dateien der App
/// (dieselbe Stelle, die Feders Anrufbildschirm in Kotlin liest); es gibt keine Kopie anderswo.
abstract class PhoneBackground {
  static const fileName = 'phone_bg.jpg';

  /// Längste Seite nach dem Verkleinern (reicht für Handy und Tablet, schont den Speicher).
  static const maxSide = 1400;

  static Future<File> _file() async => File('${(await getApplicationSupportDirectory()).path}/$fileName');

  static Future<bool> exists() async {
    try {
      return (await _file()).existsSync();
    } on Object {
      return false;
    }
  }

  /// Verkleinert und als JPEG gespeichert. `false`, wenn die Datei kein lesbares Bild ist.
  static Future<bool> saveFrom(Uint8List bytes) async {
    final jpg = await Isolate.run(() => shrinkToJpeg(bytes));
    if (jpg == null) return false;
    await (await _file()).writeAsBytes(jpg, flush: true);
    return true;
  }

  static Future<void> remove() async {
    final f = await _file();
    if (f.existsSync()) await f.delete();
  }

  /// Reine Funktion (testbar): Bild lesen, auf [maxSide] verkleinern, als JPEG kodieren.
  static Uint8List? shrinkToJpeg(Uint8List bytes) {
    try {
      var im = img.decodeImage(bytes);
      if (im == null) return null;
      im = img.bakeOrientation(im);
      if (im.width > maxSide || im.height > maxSide) {
        im = im.width >= im.height ? img.copyResize(im, width: maxSide) : img.copyResize(im, height: maxSide);
      }
      return Uint8List.fromList(img.encodeJpg(im, quality: 85));
    } on Object {
      return null;
    }
  }
}
