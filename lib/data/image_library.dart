import 'dart:async';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';
import 'package:saber/data/file_manager/file_manager.dart';

/// Ein Bild der Sammlung.
class LibImage {
  const LibImage(this.id, this.name);
  final int id;
  final String name;
}

/// Ablage der Sammlung (Tests nehmen eine im Speicher).
abstract class ImageStore {
  Future<List<String>> list();
  Future<Uint8List?> read(String file);
  Future<void> write(String file, Uint8List bytes);
  Future<void> delete(String file);
}

/// Echte Ablage: versteckter Feder-Ordner, verschlüsselt und über Nextcloud abgeglichen.
class FileManagerImageStore implements ImageStore {
  const FileManagerImageStore();

  @override
  Future<List<String>> list() async {
    final c = await FileManager.getChildrenOfDirectory(ImageLibrary.folder, includeExtensions: true, includeAssets: true, hideInternal: false);
    return [...?c?.files];
  }

  @override
  Future<Uint8List?> read(String file) => FileManager.readFile('${ImageLibrary.folder}/$file');

  @override
  Future<void> write(String file, Uint8List bytes) => FileManager.writeFile('${ImageLibrary.folder}/$file', bytes, awaitWrite: true);

  @override
  Future<void> delete(String file) => FileManager.deleteFile('${ImageLibrary.folder}/$file');
}

/// Gemeinsame Bildersammlung für Notizbuch-Rücken, Klebebänder, Kartenrücken und Hintergründe.
/// Jedes Bild ist eine Datei `/_Bilder/<Nummer> <Name>.img`; die Nummer ist überall gleich.
class ImageLibrary extends ChangeNotifier {
  ImageLibrary({ImageStore store = const FileManagerImageStore()}) : _store = store;

  static final instance = ImageLibrary();

  static const folder = '/_Bilder';
  static const maxBytes = 15 * 1024 * 1024;

  /// Größere Bilder werden beim Hinzufügen verkleinert, damit der Abgleich schlank bleibt.
  static const shrinkAbove = 2 * 1024 * 1024;
  static const shrinkWidth = 1600;

  ImageStore _store;
  var _loaded = false;
  var _version = 0;
  StreamSubscription<FileOperation>? _sub;
  final Map<int, String> _files = {};
  final Map<int, Uint8List> _bytes = {};
  final Map<int, ui.Image> _small = {};
  final Set<int> _fetching = {};

  /// Hintergrundbild der Startseite (Nummer, 0 = keins); wird vom Hintergrund-Widget aus den Einstellungen gespiegelt.
  int wallpaperId = 0;

  /// Zählt bei jeder Änderung hoch (für Zeichner, die neu malen müssen).
  int get version => _version;

  @visibleForTesting
  void useStore(ImageStore s) {
    _store = s;
    _loaded = false;
    _files.clear();
    _bytes.clear();
    _small.clear();
  }

  static String _clean(String name) {
    final c = name.replaceAll(RegExp(r'[^\p{L}\p{N} ._-]', unicode: true), '_').replaceAll(RegExp(r'\s+'), ' ').trim();
    final cut = c.length > 40 ? c.substring(0, 40) : c;
    return cut.isEmpty ? 'Bild' : cut;
  }

  static ({int id, String name})? parseFile(String file) {
    final m = RegExp(r'^(\d+) (.*)\.img$').firstMatch(file);
    if (m == null) return null;
    return (id: int.parse(m.group(1)!), name: m.group(2)!);
  }

  Future<void> load({bool force = false}) async {
    if (_loaded && !force) return;
    _loaded = true;
    await _scan();
    if (_store is FileManagerImageStore) {
      _sub ??= FileManager.fileWriteStream.stream.listen((op) {
        if (op.filePath.startsWith('$folder/')) unawaited(_rescan());
      });
    }
    // Kleine Fassungen vorbereiten, damit Klebebänder sofort malbar sind.
    for (final id in _files.keys.toList()) {
      unawaited(_decodeSmall(id));
    }
  }

  Future<void> _rescan() async {
    await _scan();
    for (final id in _files.keys.toList()) {
      if (!_small.containsKey(id)) unawaited(_decodeSmall(id));
    }
  }

  Future<void> _scan() async {
    try {
      final names = await _store.list();
      _files.clear();
      for (final f in names) {
        final p = parseFile(f);
        if (p != null) _files[p.id] = f;
      }
      _bytes.removeWhere((id, _) => !_files.containsKey(id));
      _small.removeWhere((id, _) => !_files.containsKey(id));
      _bump();
    } catch (_) {
      // Ordner noch nicht da: leere Sammlung.
    }
  }

  void _bump() {
    _version++;
    notifyListeners();
  }

  /// Hörer anstoßen (z. B. wenn sich das Hintergrundbild geändert hat).
  void refresh() => _bump();

  /// Alle Bilder, nach Name sortiert.
  List<LibImage> get items {
    final l = [
      for (final e in _files.entries) LibImage(e.key, parseFile(e.value)!.name),
    ];
    l.sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    return l;
  }

  bool has(int? id) => id != null && _files.containsKey(id);
  String? nameOf(int? id) => id == null ? null : (_files.containsKey(id) ? parseFile(_files[id]!)!.name : null);

  /// Bild für Widgets oder null (noch nicht geladen oder nicht vorhanden); lädt bei Bedarf nach.
  ImageProvider? provider(int? id, {int? width}) {
    if (id == null || id == 0) return null;
    if (!_loaded) unawaited(load());
    final b = _bytes[id];
    if (b == null) {
      unawaited(_fetch(id));
      return null;
    }
    final p = MemoryImage(b);
    return width == null ? p : ResizeImage(p, width: width);
  }

  Future<void> _fetch(int id) async {
    final f = _files[id];
    if (f == null || !_fetching.add(id)) return;
    try {
      final b = await _store.read(f);
      if (b != null && b.isNotEmpty) {
        _bytes[id] = b;
        _bump();
      }
    } finally {
      _fetching.remove(id);
    }
  }

  /// Kleine, fertig dekodierte Fassung (für das Klebeband), oder null.
  ui.Image? smallImage(int id) {
    if (!_loaded) unawaited(load());
    final i = _small[id];
    if (i == null && _files.containsKey(id)) unawaited(_decodeSmall(id));
    return i;
  }

  Future<void> _decodeSmall(int id) async {
    if (_small.containsKey(id) || !_files.containsKey(id)) return;
    try {
      if (!_bytes.containsKey(id)) await _fetch(id);
      final b = _bytes[id];
      if (b == null) return;
      final codec = await ui.instantiateImageCodec(b, targetWidth: 256);
      _small[id] = (await codec.getNextFrame()).image;
      _bump();
    } catch (_) {
      // Kein lesbares Bild: bleibt ohne Vorschau.
    }
  }

  /// Neue Nummer: Sekunden seit 2026-01-01, mit Zufallsanteil gegen Doppelungen auf mehreren Geräten.
  int _newId() {
    final sec = DateTime.now().toUtc().difference(DateTime.utc(2026)).inSeconds;
    var id = sec * 100 + (DateTime.now().microsecondsSinceEpoch % 100);
    while (_files.containsKey(id)) {
      id++;
    }
    return id;
  }

  /// Bild hinzufügen; liefert die Nummer.
  Future<int> add(String name, Uint8List bytes) async {
    await load();
    if (bytes.isEmpty) throw const FormatException('Die Datei ist leer.');
    if (bytes.length > maxBytes) throw const FormatException('Das Bild ist größer als 15 MB.');
    var data = bytes;
    if (bytes.length > shrinkAbove) {
      try {
        final codec = await ui.instantiateImageCodec(bytes, targetWidth: shrinkWidth);
        final img = (await codec.getNextFrame()).image;
        final png = await img.toByteData(format: ui.ImageByteFormat.png);
        img.dispose();
        if (png != null) data = png.buffer.asUint8List();
      } catch (_) {
        throw const FormatException('Das ist kein lesbares Bild.');
      }
    }
    final id = _newId();
    final file = '$id ${_clean(name)}.img';
    await _store.write(file, data);
    _files[id] = file;
    _bytes[id] = data;
    _bump();
    unawaited(_decodeSmall(id));
    return id;
  }

  Future<void> rename(int id, String name) async {
    final old = _files[id];
    if (old == null) return;
    final data = _bytes[id] ?? await _store.read(old);
    if (data == null) return;
    final file = '$id ${_clean(name)}.img';
    if (file == old) return;
    await _store.write(file, data);
    await _store.delete(old);
    _files[id] = file;
    _bump();
  }

  Future<void> remove(int id) async {
    final f = _files.remove(id);
    _bytes.remove(id);
    _small.remove(id)?.dispose();
    if (f != null) await _store.delete(f);
    _bump();
  }

  /// Datei wählen und aufnehmen; liefert die Nummer oder eine Fehlermeldung.
  Future<({int? id, String? error})> pickAndAdd() async {
    try {
      final file = await FilePicker.pickFile(type: FileType.custom, allowedExtensions: ['jpg', 'jpeg', 'png', 'webp', 'gif', 'bmp']);
      if (file == null) return (id: null, error: null);
      final name = file.name.replaceFirst(RegExp(r'\.[^.]*$'), '');
      return (id: await add(name, await file.readAsBytes()), error: null);
    } on FormatException catch (e) {
      return (id: null, error: e.message);
    } catch (e) {
      return (id: null, error: 'Das Bild konnte nicht übernommen werden: $e');
    }
  }
}
