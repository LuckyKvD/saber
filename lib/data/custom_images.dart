import 'dart:io';
import 'dart:ui' as ui;

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';
import 'package:path_provider/path_provider.dart';

/// Stellen, für die eigene Bilder hochgeladen werden können.
enum ImageSlot {
  cardBack('Kartenrücken'),
  notebook('Notizbuch-Symbol'),
  tape('Klebeband'),
  wallpaper('Hintergrund der Startseite');

  const ImageSlot(this.label);
  final String label;
}

/// Eigene Bilder liegen nur auf dem Gerät (App-Ordner), nie im Code oder in der Sicherung des Repos.
class CustomImages extends ChangeNotifier {
  CustomImages._();
  static final instance = CustomImages._();

  /// Größte erlaubte Datei (Schutz vor versehentlich riesigen Bildern).
  static const maxBytes = 15 * 1024 * 1024;

  Directory? _dir;
  var _loaded = false;
  final Map<ImageSlot, File> _files = {};

  /// Für Tests: eigener Ordner statt App-Ordner.
  @visibleForTesting
  void useDirectory(Directory d) {
    _dir = d;
    _loaded = false;
  }

  Future<void> load() async {
    if (_loaded) return;
    try {
      _dir ??= Directory('${(await getApplicationSupportDirectory()).path}/feder_images');
      await _dir!.create(recursive: true);
    } catch (_) {
      // Kein App-Ordner verfügbar (z. B. in Tests): ohne eigene Bilder weiterarbeiten.
      _loaded = true;
      return;
    }
    _files.clear();
    for (final s in ImageSlot.values) {
      final f = File('${_dir!.path}/${s.name}.img');
      if (f.existsSync()) _files[s] = f;
    }
    _loaded = true;
    await _decodeTape();
    notifyListeners();
  }

  /// Decodiertes Klebeband-Bild (klein), damit der Zeichner es ohne Warten malen kann.
  ui.Image? tapeImage;

  Future<void> _decodeTape() async {
    final f = _files[ImageSlot.tape];
    tapeImage?.dispose();
    tapeImage = null;
    if (f == null) return;
    try {
      final codec = await ui.instantiateImageCodec(await f.readAsBytes(), targetWidth: 256);
      tapeImage = (await codec.getNextFrame()).image;
    } catch (_) {
      tapeImage = null;
    }
  }

  File? file(ImageSlot s) => _files[s];
  bool has(ImageSlot s) => _files.containsKey(s);

  /// Bild für Widgets; [width] begrenzt die Dekodiergröße.
  ImageProvider? provider(ImageSlot s, {int? width}) {
    final f = _files[s];
    if (f == null) return null;
    final p = FileImage(f);
    return width == null ? p : ResizeImage(p, width: width);
  }

  Future<void> set(ImageSlot s, Uint8List bytes) async {
    await load();
    if (bytes.isEmpty) throw const FormatException('Die Datei ist leer.');
    if (bytes.length > maxBytes) throw const FormatException('Das Bild ist größer als 15 MB.');
    final f = File('${_dir!.path}/${s.name}.img');
    await f.writeAsBytes(bytes, flush: true);
    await FileImage(f).evict();
    imageCache.clear();
    _files[s] = f;
    if (s == ImageSlot.tape) await _decodeTape();
    notifyListeners();
  }

  Future<void> clear(ImageSlot s) async {
    await load();
    final f = _files.remove(s);
    if (f != null && f.existsSync()) await f.delete();
    imageCache.clear();
    if (s == ImageSlot.tape) await _decodeTape();
    notifyListeners();
  }

  /// Datei wählen und speichern; liefert eine Fehlermeldung oder null.
  Future<String?> pick(ImageSlot s) async {
    try {
      final file = await FilePicker.pickFile(type: FileType.custom, allowedExtensions: ['jpg', 'jpeg', 'png', 'webp', 'gif', 'bmp']);
      if (file == null) return null;
      await set(s, await file.readAsBytes());
      return null;
    } on FormatException catch (e) {
      return e.message;
    } catch (e) {
      return 'Das Bild konnte nicht übernommen werden: $e';
    }
  }
}
