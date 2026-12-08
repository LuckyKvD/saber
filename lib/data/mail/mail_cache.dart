import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:path_provider/path_provider.dart';
import 'package:saber/data/crypto/local_crypto.dart';

/// Verschlüsselter Zwischenspeicher für ganze Mails (Rohtext). Liegt auf der
/// SD-Karte, wenn eine eingelegt ist, sonst im internen App-Speicher.
/// Älteste Einträge fliegen raus, sobald die Obergrenze erreicht ist.
class MailCache {
  MailCache._(this.dir, {this.onSdCard = false});

  final Directory dir;

  /// Liegt auf einer SD-Karte.
  final bool onSdCard;

  /// Mails darüber werden nicht zwischengespeichert (Verschlüsselung im Speicher).
  static const maxItemBytes = 25 * 1024 * 1024;

  static MailCache? _instance;
  static int _seq = 0;

  static Future<MailCache> instance() async {
    final i = _instance;
    if (i != null) return i;
    Directory? base;
    var sd = false;
    if (Platform.isAndroid) {
      try {
        final dirs = await getExternalStorageDirectories();
        // Eintrag 0 ist der interne „externe“ Speicher, weitere sind SD-Karten.
        if (dirs != null && dirs.length > 1) {
          base = dirs[1];
          sd = true;
        }
      } catch (_) {}
    }
    base ??= await getApplicationSupportDirectory();
    final d = Directory('${base.path}/post-cache');
    await d.create(recursive: true);
    return _instance = MailCache._(d, onSdCard: sd);
  }

  /// Für Tests mit eigenem Ordner.
  factory MailCache.at(Directory dir) => MailCache._(dir);

  static String keyFor(String acc, String path, int? uidValidity, int uid) =>
      sha256.convert(utf8.encode('$acc|$path|${uidValidity ?? 0}|$uid')).toString();

  File _file(String key) => File('${dir.path}/$key.fml');

  Future<bool> has(String key) => _file(key).exists();

  Future<Uint8List?> read(String key) async {
    final f = _file(key);
    if (!await f.exists()) return null;
    try {
      final plain = await LocalCrypto.decrypt(await f.readAsBytes());
      try {
        await f.setLastModified(DateTime.now());
      } catch (_) {}
      return plain;
    } catch (_) {
      // Unlesbar (z. B. anderer Schlüssel): verwerfen.
      try {
        await f.delete();
      } catch (_) {}
      return null;
    }
  }

  Future<void> write(String key, List<int> plain, {required int maxBytes}) async {
    if (plain.length > maxItemBytes || maxBytes <= 0) return;
    final enc = await LocalCrypto.encrypt(plain);
    // Eindeutiger Temp-Name: Vorladen und Öffnen können denselben Schlüssel
    // gleichzeitig schreiben (sonst verschwindet die .tmp-Datei unter dem anderen).
    final target = _file(key);
    final tmp = File('${target.path}.${DateTime.now().microsecondsSinceEpoch}.${_seq++}.tmp');
    try {
      if (!await dir.exists()) await dir.create(recursive: true);
      await tmp.writeAsBytes(enc, flush: true);
      await tmp.rename(target.path);
    } on FileSystemException {
      try {
        if (await tmp.exists()) await tmp.delete();
      } catch (_) {}
      return; // Cache ist nur Beschleuniger; Fehler dürfen den Abgleich nicht abbrechen.
    }
    await prune(maxBytes);
  }

  Future<List<File>> _files() async =>
      [await for (final e in dir.list()) if (e is File && e.path.endsWith('.fml')) e];

  Future<int> size() async {
    var n = 0;
    for (final f in await _files()) {
      n += await f.length();
    }
    return n;
  }

  /// Älteste (zuletzt gelesen) zuerst löschen, bis [maxBytes] unterschritten ist.
  Future<void> prune(int maxBytes) async {
    final files = await _files();
    final stats = [for (final f in files) (f: f, st: await f.stat())]..sort((a, b) => a.st.modified.compareTo(b.st.modified));
    var total = stats.fold<int>(0, (s, e) => s + e.st.size);
    for (final e in stats) {
      if (total <= maxBytes) break;
      try {
        await e.f.delete();
        total -= e.st.size;
      } catch (_) {}
    }
  }

  Future<void> clear() async {
    for (final f in await _files()) {
      try {
        await f.delete();
      } catch (_) {}
    }
  }
}
