import 'dart:async';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';
import 'package:saber/data/file_manager/file_manager.dart';
import 'package:saber/data/games/cards.dart';

/// Ablage des Kartensatzes (Tests nehmen eine im Speicher).
abstract class CardStore {
  Future<List<String>> list();
  Future<Uint8List?> read(String file);
  Future<void> write(String file, Uint8List bytes);
  Future<void> deleteAll();
}

/// Echte Ablage: Ordner `/_Karten`, verschlüsselt und über Nextcloud abgeglichen wie die Bildersammlung.
class FileManagerCardStore implements CardStore {
  const FileManagerCardStore([this.folder = CardImages.folder]);

  final String folder;

  @override
  Future<List<String>> list() async {
    final c = await FileManager.getChildrenOfDirectory(folder, includeExtensions: true, includeAssets: true, hideInternal: false);
    return [...?c?.files];
  }

  @override
  Future<Uint8List?> read(String file) => FileManager.readFile('$folder/$file');

  @override
  Future<void> write(String file, Uint8List bytes) => FileManager.writeFile('$folder/$file', bytes, awaitWrite: true);

  @override
  Future<void> deleteAll() async {
    for (final f in await list()) {
      await FileManager.deleteFile('$folder/$f');
    }
  }
}

/// Ergebnis des Einlesens eines Kartensatzes.
typedef CardImport = ({int cards, int backs, int skipped});

/// Bildkarten: ein Satz Einzelbilder (`kreuz_02` … `herz_01`, `back_pik` …) aus einem ZIP, abgelegt in `/_Karten`.
class CardImages extends ChangeNotifier {
  CardImages({CardStore store = const FileManagerCardStore()}) : _store = store;

  static final instance = CardImages();

  static const folder = '/_Karten';

  /// Reihenfolge der Farben in den Dateinamen und bei der Rückseitenwahl.
  static const suitNames = ['kreuz', 'pik', 'karo', 'herz'];
  static const _fileSuffix = '.img';
  static final _name = RegExp(r'^(?:(kreuz|pik|karo|herz)_(0[1-9]|1[0-3])|(back|joker)_(kreuz|pik|karo|herz))$');

  /// Seitenverhältnis (Höhe zu Breite) der Bilder.
  static const aspect = 396 / 300;

  CardStore _store;
  var _loaded = false;
  var _version = 0;
  StreamSubscription<FileOperation>? _sub;
  final Set<String> _files = {};
  final Map<String, Uint8List> _bytes = {};
  final Set<String> _fetching = {};

  int get version => _version;

  @visibleForTesting
  void useStore(CardStore s) {
    _store = s;
    _loaded = false;
    _files.clear();
    _bytes.clear();
  }

  /// Dateiname (ohne Endung) einer Vorderseite.
  static String faceName(PlayingCard c) => '${suitNames[_suitIndex(c.suit)]}_${c.rank.toString().padLeft(2, '0')}';

  static String backName(int suit) => 'back_${suitNames[suit.clamp(0, 3).toInt()]}';

  static int _suitIndex(Suit s) => switch (s) {
    Suit.clubs => 0,
    Suit.spades => 1,
    Suit.diamonds => 2,
    Suit.hearts => 3,
  };

  Future<void> load({bool force = false}) async {
    if (_loaded && !force) return;
    _loaded = true;
    await _scan();
    if (_store is FileManagerCardStore) {
      _sub ??= FileManager.fileWriteStream.stream.listen((op) {
        if (op.filePath.startsWith('$folder/')) unawaited(_scan());
      });
    }
  }

  Future<void> _scan() async {
    try {
      final names = await _store.list();
      _files
        ..clear()
        ..addAll([for (final f in names) if (f.endsWith(_fileSuffix) && _name.hasMatch(f.substring(0, f.length - _fileSuffix.length))) f.substring(0, f.length - _fileSuffix.length)]);
      _bytes.removeWhere((k, _) => !_files.contains(k));
      _bump();
    } catch (_) {
      // Ordner noch nicht da: kein Satz.
    }
  }

  void _bump() {
    _version++;
    notifyListeners();
  }

  /// Wie viele der 52 Vorderseiten sind da?
  int get faces => _files.where((n) => !n.startsWith('back_') && !n.startsWith('joker_')).length;

  int get backs => _files.where((n) => n.startsWith('back_')).length;

  bool get complete => faces >= 52;

  bool hasBack(int suit) => _files.contains(backName(suit));

  bool has(PlayingCard c) => _files.contains(faceName(c));

  ImageProvider? provider(String name, {int? width}) {
    if (!_loaded) unawaited(load());
    if (!_files.contains(name)) return null;
    final b = _bytes[name];
    if (b == null) {
      unawaited(_fetch(name));
      return null;
    }
    final p = MemoryImage(b);
    return width == null ? p : ResizeImage(p, width: width);
  }

  ImageProvider? face(PlayingCard c, {int? width}) => provider(faceName(c), width: width);

  ImageProvider? back(int suit, {int? width}) => provider(backName(suit), width: width);

  Future<void> _fetch(String name) async {
    if (!_fetching.add(name)) return;
    try {
      final b = await _store.read('$name$_fileSuffix');
      if (b != null && b.isNotEmpty) {
        _bytes[name] = b;
        _bump();
      }
    } finally {
      _fetching.remove(name);
    }
  }

  /// Dateiname im ZIP → Bildname, oder null, wenn er nicht passt. Ordner, Endung und Groß-/Kleinschreibung sind egal.
  static String? nameFromEntry(String path) {
    final file = path.split('/').last.split(r'\').last.toLowerCase();
    final m = RegExp(r'^([a-z]+_\d{2}|[a-z]+_[a-z]+)\.(webp|png|jpg|jpeg)$').firstMatch(file);
    if (m == null) return null;
    final n = m.group(1)!;
    return _name.hasMatch(n) ? n : null;
  }

  /// Liest einen ZIP-Satz ein und ersetzt damit den bisherigen. Wirft [FormatException], wenn nichts Brauchbares drin ist.
  Future<CardImport> importZip(Uint8List zipBytes) async {
    final Archive zip;
    try {
      zip = ZipDecoder().decodeBytes(zipBytes);
    } catch (_) {
      throw const FormatException('Das ist keine ZIP-Datei.');
    }
    final found = <String, Uint8List>{};
    var skipped = 0;
    for (final e in zip.files) {
      if (!e.isFile) continue;
      final n = nameFromEntry(e.name);
      final c = e.content;
      final data = c is List<int> ? Uint8List.fromList(c) : null;
      if (n == null || data == null || data.isEmpty || data.length > 2 * 1024 * 1024) {
        skipped++;
        continue;
      }
      found[n] = data;
    }
    final faces = found.keys.where((n) => !n.startsWith('back_') && !n.startsWith('joker_')).length;
    if (faces < 52) {
      throw FormatException('Im ZIP fehlen Karten: gefunden $faces von 52. Erwartet werden Dateien wie kreuz_02.webp oder herz_01.webp (01 = Ass, 11 = Bube, 12 = Dame, 13 = König).');
    }
    await load();
    await _store.deleteAll();
    for (final e in found.entries) {
      await _store.write('${e.key}$_fileSuffix', e.value);
      _bytes[e.key] = e.value;
    }
    _files
      ..clear()
      ..addAll(found.keys);
    _bump();
    return (cards: faces, backs: found.keys.where((n) => n.startsWith('back_')).length, skipped: skipped);
  }

  Future<void> removeAll() async {
    await _store.deleteAll();
    _files.clear();
    _bytes.clear();
    _bump();
  }
}
