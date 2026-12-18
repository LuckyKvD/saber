import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:flutter/foundation.dart';
import 'package:saber/components/dragon/dragon_brain.dart';
import 'package:saber/data/file_manager/file_manager.dart';

/// Ablage der Figurenpakete (Datei für Datei).
abstract class PackStore {
  Future<List<String>> list();
  Future<Uint8List?> read(String file);
  Future<void> write(String file, Uint8List bytes);
  Future<void> delete(String file);
}

/// Echte Ablage: Ordner `/_Animationen`, verschlüsselt und über Nextcloud abgeglichen wie die Bildersammlung.
class FileManagerPackStore implements PackStore {
  const FileManagerPackStore([this.folder = AnimationPacks.folder]);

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
  Future<void> delete(String file) => FileManager.deleteFile('$folder/$file');
}

/// Ein eingelesenes Figurenpaket.
class FigurePack {
  const FigurePack({required this.slot, required this.name, required this.sheets, this.facesLeft = true, this.bob = false});

  final int slot;
  final String name;
  final Set<DragonSheet> sheets;

  /// Schaut das Gehbild nach links (wie der Drache)?
  final bool facesLeft;

  /// Hüpft beim Gehen leicht (für Figuren ohne eigene Laufbilder).
  final bool bob;
}

/// Zusätzliche Animationsfiguren aus ZIP-Dateien (Platz 1 bis [slots]); der Drache ist fest eingebaut (Platz 0).
///
/// Im ZIP liegen Bildbögen mit 3 × 2 Bildern: `gehen` (Pflicht), `blick`, `feuer`, `flucht`, `gaehnen`, `schlafen`,
/// `sitzen`, `pause`, `hopp`, `trink` (png, webp oder jpg) und optional `figur.json` mit `name`, `blick` („links“ oder „rechts“)
/// und `huepfen` (true/false). Fehlende Bögen schalten das jeweilige Verhalten ab.
class AnimationPacks extends ChangeNotifier {
  AnimationPacks({PackStore store = const FileManagerPackStore()}) : _store = store;

  static final instance = AnimationPacks();

  static const folder = '/_Animationen';
  static const slots = 4;
  static const maxImageBytes = 6 * 1024 * 1024;
  static const _suffix = '.img';

  static const sheetFiles = <String, DragonSheet>{
    'gehen': DragonSheet.walk,
    'blick': DragonSheet.look,
    'feuer': DragonSheet.fire,
    'flucht': DragonSheet.flee,
    'gaehnen': DragonSheet.yawn,
    'schlafen': DragonSheet.sleep,
    'sitzen': DragonSheet.sit,
    'pause': DragonSheet.pause,
    'hopp': DragonSheet.hopp,
    'trink': DragonSheet.drink,
  };

  /// Zusätzlicher Bogen für den Anrufbildschirm (nicht Teil des Drachen-Verhaltens): 3 × 2 Bilder wie die anderen.
  static const phoneKey = 'anruf';

  static const _aliases = <String, String>{
    'call': phoneKey,
    'phone': phoneKey,
    'telefon': phoneKey,
    'walk': 'gehen',
    'look': 'blick',
    'fire': 'feuer',
    'flee': 'flucht',
    'yawn': 'gaehnen',
    'sleep': 'schlafen',
    'sit': 'sitzen',
    'hop': 'hopp',
    'drink': 'trink',
  };

  PackStore _store;
  var _loaded = false;
  var _version = 0;
  StreamSubscription<FileOperation>? _sub;
  final Map<int, FigurePack> _packs = {};

  int get version => _version;

  @visibleForTesting
  void useStore(PackStore s) {
    _store = s;
    _loaded = false;
    _packs.clear();
  }

  FigurePack? pack(int slot) => _packs[slot];

  /// Belegte Plätze, aufsteigend.
  List<FigurePack> get all => [for (var i = 1; i <= slots; i++) if (_packs[i] != null) _packs[i]!];

  Future<void> load({bool force = false}) async {
    if (_loaded && !force) return;
    _loaded = true;
    await _scan();
    if (_store is FileManagerPackStore) {
      _sub ??= FileManager.fileWriteStream.stream.listen((op) {
        if (op.filePath.startsWith('$folder/')) unawaited(_scan());
      });
    }
  }

  Future<void> _scan() async {
    try {
      final files = (await _store.list()).toSet();
      _packs.clear();
      for (var slot = 1; slot <= slots; slot++) {
        final sheets = <DragonSheet>{
          for (final e in sheetFiles.entries)
            if (files.contains(_file(slot, e.key))) e.value,
        };
        if (!sheets.contains(DragonSheet.walk)) continue;
        var name = 'Figur $slot';
        var left = true;
        var bob = false;
        final meta = await _store.read(_file(slot, 'meta'));
        if (meta != null && meta.isNotEmpty) {
          try {
            final j = jsonDecode(utf8.decode(meta));
            if (j is Map) {
              final n = j['name'];
              if (n is String && n.trim().isNotEmpty) name = n.trim();
              left = j['blick'] != 'rechts';
              bob = j['huepfen'] == true;
            }
          } catch (_) {}
        }
        _packs[slot] = FigurePack(slot: slot, name: name, sheets: sheets, facesLeft: left, bob: bob);
      }
      _bump();
    } catch (_) {
      // Ordner noch nicht da: keine Pakete.
    }
  }

  void _bump() {
    _version++;
    notifyListeners();
  }

  static String _file(int slot, String key) => 's${slot}_$key$_suffix';

  /// Bytes eines Bogens oder null.
  Future<Uint8List?> readSheet(int slot, DragonSheet sheet) {
    final key = sheetFiles.entries.where((e) => e.value == sheet).map((e) => e.key).firstOrNull;
    if (key == null) return Future.value(null);
    return _store.read(_file(slot, key));
  }

  /// Bogen für den Anrufbildschirm: „anruf“, sonst „gehen“. Null, wenn der Platz leer ist.
  Future<Uint8List?> readPhoneSheet(int slot) async {
    await load();
    final own = await _store.read(_file(slot, phoneKey));
    if (own != null && own.isNotEmpty) return own;
    return _store.read(_file(slot, 'gehen'));
  }

  /// Dateiname im ZIP → Bogenname oder null.
  static String? sheetFromEntry(String path) {
    final file = path.split('/').last.split(r'\').last.toLowerCase();
    final m = RegExp(r'^([a-z0-9_]+)\.(webp|png|jpg|jpeg)$').firstMatch(file);
    if (m == null) return null;
    final stem = _aliases[m.group(1)!] ?? m.group(1)!;
    return sheetFiles.containsKey(stem) || stem == phoneKey ? stem : null;
  }

  /// Liest ein ZIP in Platz [slot] ein und ersetzt dessen bisherigen Inhalt. [fallbackName] (z. B. Dateiname) dient als Name.
  Future<FigurePack> importZip(Uint8List zipBytes, int slot, {String? fallbackName}) async {
    if (slot < 1 || slot > slots) throw RangeError('Platz $slot gibt es nicht.');
    final Archive zip;
    try {
      zip = ZipDecoder().decodeBytes(zipBytes);
    } catch (_) {
      throw const FormatException('Das ist keine ZIP-Datei.');
    }
    final found = <String, Uint8List>{};
    Map<dynamic, dynamic>? meta;
    var skipped = 0;
    for (final e in zip.files) {
      if (!e.isFile) continue;
      final c = e.content;
      final data = c is List<int> ? Uint8List.fromList(c) : null;
      final base = e.name.split('/').last.split(r'\').last.toLowerCase();
      if (base == 'figur.json' && data != null) {
        try {
          final j = jsonDecode(utf8.decode(data));
          if (j is Map) meta = j;
        } catch (_) {}
        continue;
      }
      final n = sheetFromEntry(e.name);
      if (n == null || data == null || data.isEmpty || data.length > maxImageBytes) {
        skipped++;
        continue;
      }
      found[n] = data;
    }
    // Nur ein Telefon-Bogen im ZIP: er dient auch als Gehbild, damit das Paket vollständig ist.
    if (!found.containsKey('gehen') && found.containsKey(phoneKey)) found['gehen'] = found[phoneKey]!;
    if (!found.containsKey('gehen')) {
      throw FormatException('Im ZIP fehlt der Bogen „gehen“ (z. B. gehen.png). Gefunden: ${found.isEmpty ? 'keine Bögen' : found.keys.join(', ')}.');
    }
    await load();
    for (final k in [...sheetFiles.keys, phoneKey, 'meta']) {
      final f = _file(slot, k);
      if ((await _store.list()).contains(f)) await _store.delete(f);
    }
    for (final e in found.entries) {
      await _store.write(_file(slot, e.key), e.value);
    }
    var name = (meta?['name'] is String ? (meta!['name'] as String).trim() : '');
    if (name.isEmpty) name = (fallbackName ?? '').replaceAll(RegExp(r'\.zip$', caseSensitive: false), '').trim();
    if (name.isEmpty) name = 'Figur $slot';
    if (name.length > 40) name = name.substring(0, 40);
    final metaOut = <String, Object>{
      'name': name,
      'blick': meta?['blick'] == 'rechts' ? 'rechts' : 'links',
      'huepfen': meta?['huepfen'] == true,
    };
    await _store.write(_file(slot, 'meta'), Uint8List.fromList(utf8.encode(jsonEncode(metaOut))));
    await _scan();
    final p = _packs[slot];
    if (p == null) throw const FormatException('Das Paket wurde nicht gespeichert.');
    return p;
  }

  Future<void> remove(int slot) async {
    await load();
    final files = (await _store.list()).toSet();
    for (final k in [...sheetFiles.keys, phoneKey, 'meta']) {
      final f = _file(slot, k);
      if (files.contains(f)) await _store.delete(f);
    }
    await _scan();
  }
}
