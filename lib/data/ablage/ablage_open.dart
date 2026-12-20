import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:saber/data/ablage/ablage_store.dart';

/// Öffnen von Dokumenten der Ablage: Der Inhalt wird Block für Block entschlüsselt und geprüft und
/// als gewöhnliche Datei im privaten Zwischenspeicher der App abgelegt (nie im Ablage-Ordner).
abstract class AblageOpen {
  /// Entfernt Zeichen, die in Dateinamen Ärger machen.
  static String safeName(String name) {
    final n = name.replaceAll(RegExp(r'[\\/:*?"<>|\u0000-\u001f]'), '_').trim();
    return n.isEmpty || n == '.' || n == '..' ? 'Datei' : n;
  }

  /// Schreibt [doc] entschlüsselt nach `<cache>/<id>/<name>`. Stimmen Größe und SHA-256 nicht mit dem Meta überein,
  /// wird die Datei gelöscht und eine [AblageException] geworfen. Eine schon fertige, passende Datei wird weiterverwendet.
  static Future<File> materialize(
    AblageStore store,
    AblageDoc doc,
    Directory cache, {
    void Function(int done, int total)? onProgress,
    bool Function()? cancelled,
  }) async {
    final dir = Directory('${cache.path}/${doc.id}')..createSync(recursive: true);
    final target = File('${dir.path}/${safeName(doc.name)}');
    if (target.existsSync() && target.lengthSync() == doc.size) {
      // Schon einmal entschlüsselt: nur prüfen, nicht neu schreiben.
      final h = await sha256.bind(target.openRead()).first;
      if (h.toString() == doc.sha256) return target;
      target.deleteSync();
    }
    final tmp = File('${target.path}.part');
    if (tmp.existsSync()) tmp.deleteSync();
    final out = AccumulatorSink<Digest>();
    final hash = sha256.startChunkedConversion(out);
    final sink = tmp.openWrite();
    var n = 0;
    try {
      await for (final b in store.readContent(doc)) {
        if (cancelled?.call() ?? false) throw const AblageException('Abgebrochen.');
        hash.add(b);
        sink.add(Uint8List.fromList(b));
        n += b.length;
        onProgress?.call(n, doc.size);
      }
      hash.close();
      await sink.flush();
      await sink.close();
      if (n != doc.size || out.events.single.toString() != doc.sha256) {
        throw const AblageException('Der entschlüsselte Inhalt passt nicht zur gespeicherten Prüfsumme. Die Datei wird nicht geöffnet.');
      }
      await tmp.rename(target.path);
      return target;
    } on Object {
      try {
        await sink.close();
      } on Object {
        // egal
      }
      if (tmp.existsSync()) tmp.deleteSync();
      rethrow;
    }
  }

  /// Löscht entschlüsselte Zwischendateien, die älter als [maxAge] sind (Standard: 1 Tag).
  /// Gibt die Zahl der gelöschten Dateien zurück.
  static int purge(Directory cache, {Duration maxAge = const Duration(days: 1), DateTime? now}) {
    if (!cache.existsSync()) return 0;
    final limit = (now ?? DateTime.now()).subtract(maxAge);
    var n = 0;
    for (final d in cache.listSync().whereType<Directory>()) {
      final files = d.listSync().whereType<File>().toList();
      for (final f in files) {
        if (f.lastModifiedSync().isBefore(limit)) {
          f.deleteSync();
          n++;
        }
      }
      if (d.listSync().isEmpty) d.deleteSync();
    }
    return n;
  }

  /// Löscht alle entschlüsselten Zwischendateien sofort.
  static void purgeAll(Directory cache) {
    if (cache.existsSync()) cache.deleteSync(recursive: true);
  }
}
