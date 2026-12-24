import 'dart:io';
import 'dart:typed_data';

import 'package:saber/data/ablage/ablage_backend.dart';
import 'package:saber/data/ablage/ablage_store.dart';
import 'package:saber/data/archive/archive_catalog.dart';
import 'package:saber/data/archive/archive_files.dart';
import 'package:saber/data/archive/archive_session.dart';
import 'package:saber/data/archive/archive_vault.dart';

/// Die einzige Stelle, an der Dokumente das Archiv unverschlüsselt verlassen.
/// Ohne eine frische [ReleaseTicket] (Fingerabdruck und PIN) geht nichts.
class ReleaseTicket {
  ReleaseTicket._();
  var _used = false;

  /// [wrapped] kommt aus der Fingerabdruck-Abfrage, [pin] von der Eingabe.
  /// Wirft [ArchiveLocked] bei falscher PIN (mit dem üblichen Zähler).
  static Future<ReleaseTicket> verify(ArchiveVault vault, Uint8List wrapped, String pin) async {
    final key = await vault.openWithPin(wrapped, pin);
    key.fillRange(0, key.length, 0);
    return ReleaseTicket._();
  }

  /// Eine Freigabe gilt für genau einen Vorgang.
  void _consume() {
    if (_used) throw const ArchiveLocked('Diese Freigabe ist schon verbraucht.');
    _used = true;
  }
}

class ExportReport {
  var written = 0;
  var present = 0;
  var failed = 0;
  var stopped = false;

  String get title => '$written geschrieben · $present schon vorhanden · $failed Fehler${stopped ? ' · abgebrochen' : ''}';
}

class ArchiveOutput {
  ArchiveOutput(this.session);
  final ArchiveSession session;

  static const _chunk = 1024 * 1024;

  static String numbered(String name, int n) {
    if (n < 2) return name;
    final dot = name.lastIndexOf('.');
    return dot <= 0 ? '$name ($n)' : '${name.substring(0, dot)} ($n)${name.substring(dot)}';
  }

  /// Zeichen, die auf SD-Karten und USB-Sticks nicht erlaubt sind.
  static String safeName(String name) {
    final s = name.replaceAll(RegExp(r'[\\/:*?"<>|\x00-\x1f]'), '_').trim();
    return s.isEmpty || s == '.' || s == '..' ? '_' : s;
  }

  static String safeFolder(String folder) => folder.split('/').where((p) => p.isNotEmpty).map(safeName).join('/');

  /// Schreibt die Dokumente unverschlüsselt mit Name und Ordnerstruktur.
  /// Gleiche Dateien werden übersprungen, andere gleichen Namens nie
  /// überschrieben, und im Ziel wird nichts gelöscht.
  Future<ExportReport> export(
    ReleaseTicket ticket,
    List<ArchiveDoc> docs,
    AblageBackend Function(String folder) target, {
    String into = '',
    void Function(int done, int total)? onProgress,
    bool Function()? stop,
  }) {
    ticket._consume();
    return session.runJob((catalog, files, key) async {
      final report = ExportReport();
      final keyBytes = Uint8List.fromList(key);
      final folders = <String, ({AblageBackend backend, Map<String, int> names})>{};
      for (var i = 0; i < docs.length; i++) {
        if (stop?.call() ?? false) {
          report.stopped = true;
          break;
        }
        onProgress?.call(i, docs.length);
        final d = docs[i];
        try {
          final folder = [into, safeFolder(d.folder)].where((p) => p.isNotEmpty).join('/');
          var f = folders[folder];
          if (f == null) {
            final backend = target(folder);
            f = folders[folder] = (backend: backend, names: {for (final e in await backend.list()) e.name: e.size});
          }
          final wanted = safeName(d.name);
          var name = wanted;
          var same = false;
          for (var n = 2; f.names.containsKey(name); n++) {
            if (f.names[name] == d.size && await _hash(f.backend, name, d.size) == d.sha256) {
              same = true;
              break;
            }
            name = numbered(wanted, n);
          }
          if (same) {
            report.present++;
            continue;
          }
          await _write(files, keyBytes, d, f.backend, name);
          f.names[name] = d.size;
          report.written++;
        } on Object {
          report.failed++;
        }
      }
      keyBytes.fillRange(0, keyBytes.length, 0);
      onProgress?.call(docs.length, docs.length);
      return report;
    });
  }

  static Future<String> _hash(AblageBackend backend, String name, int size) => sourceSha256(_BackendSource(backend, name, size));

  Future<void> _write(ArchiveFiles files, Uint8List key, ArchiveDoc d, AblageBackend backend, String name) async {
    final reader = await files.open(Uint8List.fromList(key), d.blob, d.size);
    var created = false;
    try {
      var at = 0;
      do {
        final left = d.size - at;
        final part = left > 0 ? await reader.read(at, left < _chunk ? left : _chunk) : Uint8List(0);
        if (created) {
          await backend.append(name, part);
        } else {
          await backend.create(name, part);
          created = true;
        }
        if (left > 0 && part.isEmpty) throw const AblageException('Dokument unvollständig');
        at += part.length;
      } while (at < d.size);
      if (await backend.size(name) != d.size) throw const AblageException('Zieldatei unvollständig');
    } catch (_) {
      // Nur die eben selbst angelegte, halbe Datei wieder entfernen.
      if (created) await backend.delete(name);
      rethrow;
    } finally {
      reader.close();
    }
  }

  /// Unverschlüsselte Zwischendateien für andere Apps oder die Notizen.
  Future<List<File>> temps(ReleaseTicket ticket, List<ArchiveDoc> docs, Directory dir) async {
    ticket._consume();
    dir.createSync(recursive: true);
    return session.runJob((catalog, files, key) async {
      final out = <File>[];
      final taken = <String>{};
      try {
        for (final d in docs) {
          final wanted = safeName(d.name);
          var name = wanted;
          for (var n = 2; !taken.add(name.toLowerCase()) || File('${dir.path}/$name').existsSync(); n++) {
            name = numbered(wanted, n);
          }
          final file = File('${dir.path}/$name');
          out.add(file);
          final reader = await files.open(Uint8List.fromList(key), d.blob, d.size);
          final sink = await file.open(mode: FileMode.write);
          try {
            for (var at = 0; at < d.size;) {
              final left = d.size - at;
              final part = await reader.read(at, left < _chunk ? left : _chunk);
              if (part.isEmpty) throw const AblageException('Dokument unvollständig');
              await sink.writeFrom(part);
              at += part.length;
            }
          } finally {
            await sink.close();
            reader.close();
          }
        }
      } catch (_) {
        for (final f in out) {
          if (f.existsSync()) f.deleteSync();
        }
        rethrow;
      }
      return out;
    });
  }
}

class _BackendSource implements AblageSource {
  _BackendSource(this.backend, this.name, this.size);
  final AblageBackend backend;
  final String name;
  @override
  final int size;
  @override
  Future<Uint8List> read(int offset, int length) => backend.read(name, offset, length);
}
