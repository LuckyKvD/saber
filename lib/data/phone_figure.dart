import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';
import 'package:saber/data/animation_packs.dart' show FileManagerPackStore, PackStore;
import 'package:saber/data/file_manager/file_manager.dart';

/// Das Telefon-Männchen: eine eigene Figur nur für den Anrufbildschirm, unabhängig von Drache, Familie
/// und der Figurenwahl. Sie liegt nicht in der App, sondern wird als ZIP eingelesen und liegt dann
/// verschlüsselt im Ordner `/_Telefon` (mit Nextcloud abgeglichen, damit sie auf allen Geräten da ist).
///
/// Zwei Bögen mit je 3 × 2 Bildern (png, webp oder jpg):
/// - `anruf` (Pflicht): Bild 1 = Anruf kommt, Bilder 2 bis 5 = telefoniert (Laufzyklus), Bild 6 = Ruhe.
/// - `szene` (optional): sechs Bilder, die der Reihe nach gespielt werden (z. B. Kopf fassen, Telefon
///   werfen, draufstehen, lachen, Daumen hoch), wenn das Männchen mitten im Lauf anhält.
/// Der Anrufbildschirm läuft in Kotlin in einem eigenen Prozess und liest die Bögen aus den App-Dateien.
class PhoneFigure extends ChangeNotifier {
  PhoneFigure({PackStore store = const FileManagerPackStore(folder)}) : _store = store;

  static final instance = PhoneFigure();

  static const folder = '/_Telefon';
  static const maxImageBytes = 6 * 1024 * 1024;
  static const sheetKeys = ['anruf', 'szene'];
  static const _suffix = '.img';

  static const _aliases = <String, String>{
    'call': 'anruf',
    'phone': 'anruf',
    'telefon': 'anruf',
    'scene': 'szene',
    'drama': 'szene',
  };

  PackStore _store;
  var _loaded = false;
  StreamSubscription<FileOperation>? _sub;
  Set<String> _sheets = {};

  @visibleForTesting
  void useStore(PackStore s) {
    _store = s;
    _loaded = false;
    _sheets = {};
  }

  /// Vorhandene Bögen („anruf“, „szene“).
  Set<String> get sheets => _sheets;

  /// Das Männchen ist einsatzbereit (Bogen „anruf“ da).
  bool get ready => _sheets.contains('anruf');

  /// Größe des laufenden Männchens in Prozent der Bildschirmhöhe (Standard 18). Kotlin liest die Datei beim Anruf.
  static const sizeFile = 'phone_figure_size_v2.txt';
  static const sizeMin = 8;
  static const sizeMax = 40;
  static const sizeDefault = 18;

  static Future<int> readSize() async {
    try {
      final f = File('${(await getApplicationSupportDirectory()).path}/$sizeFile');
      return (int.tryParse((await f.readAsString()).trim()) ?? sizeDefault).clamp(sizeMin, sizeMax);
    } on Object {
      return sizeDefault;
    }
  }

  static Future<void> writeSize(int percent) async {
    try {
      final f = File('${(await getApplicationSupportDirectory()).path}/$sizeFile');
      await f.writeAsString('${percent.clamp(sizeMin, sizeMax)}', flush: true);
    } on Object {
      // Ohne App-Dateien (Test) gibt es keinen Anrufbildschirm.
    }
  }

  static String _file(String key) => '$key$_suffix';

  /// Dateiname in den App-Dateien, die Kotlin liest.
  static String localName(String key) => 'phone_figure_$key.img';

  static String? sheetFromEntry(String path) {
    final file = path.split('/').last.split(r'\').last.toLowerCase();
    final m = RegExp(r'^([a-z0-9_]+)\.(webp|png|jpg|jpeg)$').firstMatch(file);
    if (m == null) return null;
    final stem = _aliases[m.group(1)!] ?? m.group(1)!;
    return sheetKeys.contains(stem) ? stem : null;
  }

  /// Liest die Ablage, gleicht die Dateien für den Anrufbildschirm ab und hört auf Änderungen von anderen Geräten.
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
      _sheets = {for (final k in sheetKeys) if (files.contains(_file(k))) k};
      await _syncLocal();
      notifyListeners();
    } on Object {
      // Ordner noch nicht da: kein Männchen.
    }
  }

  /// Legt die Bögen in den App-Dateien ab (nur dort liest sie der Anrufbildschirm) und räumt fehlende weg.
  Future<void> _syncLocal() async {
    try {
      final dir = (await getApplicationSupportDirectory()).path;
      for (final k in sheetKeys) {
        final f = File('$dir/${localName(k)}');
        final bytes = _sheets.contains(k) ? await _store.read(_file(k)) : null;
        if (bytes == null || bytes.isEmpty) {
          if (f.existsSync()) await f.delete();
        } else {
          await f.writeAsBytes(bytes, flush: true);
        }
      }
    } on Object {
      // Ohne App-Dateien (Test, Web) gibt es keinen Anrufbildschirm.
    }
  }

  /// Liest ein ZIP ein und ersetzt die bisherige Figur. Wirft [FormatException], wenn kein Bogen „anruf“ drin ist.
  Future<void> importZip(Uint8List zipBytes) async {
    final Archive zip;
    try {
      zip = ZipDecoder().decodeBytes(zipBytes);
    } catch (_) {
      throw const FormatException('Das ist keine ZIP-Datei.');
    }
    final found = <String, Uint8List>{};
    for (final e in zip.files) {
      if (!e.isFile) continue;
      final c = e.content;
      final data = c is List<int> ? Uint8List.fromList(c) : null;
      final n = sheetFromEntry(e.name);
      if (n == null || data == null || data.isEmpty || data.length > maxImageBytes) continue;
      found[n] = data;
    }
    if (!found.containsKey('anruf')) {
      throw FormatException('Im ZIP fehlt der Bogen „anruf“ (z. B. anruf.png). Gefunden: ${found.isEmpty ? 'keine Bögen' : found.keys.join(', ')}.');
    }
    await load();
    final existing = (await _store.list()).toSet();
    for (final k in sheetKeys) {
      if (existing.contains(_file(k))) await _store.delete(_file(k));
    }
    for (final e in found.entries) {
      await _store.write(_file(e.key), e.value);
    }
    await _scan();
    if (!ready) throw const FormatException('Die Figur wurde nicht gespeichert.');
  }

  Future<void> remove() async {
    await load();
    final existing = (await _store.list()).toSet();
    for (final k in sheetKeys) {
      if (existing.contains(_file(k))) await _store.delete(_file(k));
    }
    await _scan();
  }
}
