import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:saber/data/ablage/ablage_backend.dart';
import 'package:saber/data/ablage/ablage_crypto.dart';
import 'package:saber/data/ablage/ablage_store.dart';
import 'package:saber/data/archive/archive_catalog.dart';
import 'package:saber/data/archive/archive_files.dart';
import 'package:saber/data/archive/archive_import.dart';
import 'package:saber/data/archive/archive_keys.dart';

/// Verschlüsselter Export und Zurückholen. Die Dateien werden unverändert
/// kopiert (nichts wird entschlüsselt); öffnen lassen sie sich nur mit dem
/// Wiederherstellungsschlüssel, der beim Export galt.
abstract class ArchiveBackup {
  static const folderName = 'Feder-Archiv-Export';
  static const _chunk = 1024 * 1024;

  /// Kopiert [docs] nach [target]. Schon Vorhandenes wird übersprungen, im
  /// Ziel wird nur eine selbst hinterlassene halbe Datei ersetzt.
  static Future<BackupReport> export({
    required List<ArchiveDoc> docs,
    required ArchiveFiles files,
    required AblageBackend Function(String sub) target,
    required Uint8List recovery,
    required Uint8List key,
    void Function(int done, int total)? onProgress,
    bool Function()? stop,
  }) async {
    final report = BackupReport();
    await _writeKey(target(''), recovery);
    final folders = <String, AblageBackend>{};
    final listed = <String, Map<String, int>>{};
    for (var i = 0; i < docs.length; i++) {
      if (stop?.call() ?? false) {
        report.stopped = true;
        break;
      }
      onProgress?.call(i, docs.length);
      final id = docs[i].blob;
      final sub = id.substring(0, 2);
      try {
        final to = folders[sub] ??= target(sub);
        final there = listed[sub] ??= {for (final f in await to.list()) f.name: f.size};
        final from = files.folder(sub);
        final content = await from.size('$id.fab');
        final d = docs[i];
        final wanted = ArchiveFiles.metaOf(d);
        final current = there.containsKey('$id.fam') ? await _metaOr(ArchiveFiles((_) => to), key, id) : null;
        if (there['$id.fab'] == content && current != null && current['name'] == d.name && current['folder'] == d.folder) {
          report.present++;
          continue;
        }
        // Erst der Inhalt, zuletzt die Angaben: sie zeigen „vollständig“.
        if (there['$id.fab'] != content) {
          if (there.containsKey('$id.fab')) await to.delete('$id.fab');
          await _copy(from, to, '$id.fab', content);
        }
        if (there.containsKey('$id.fam')) await to.delete('$id.fam');
        final writer = ArchiveFiles((_) => to);
        await writer.writeMeta(key, id, wanted);
        if ((await writer.readMeta(key, id))['name'] != d.name) throw const AblageException('Die Kontrolle nach dem Schreiben passt nicht.');
        report.written++;
      } on Object {
        report.failed++;
      }
    }
    onProgress?.call(docs.length, docs.length);
    return report;
  }

  static Future<Map<String, dynamic>?> _metaOr(ArchiveFiles files, Uint8List key, String id) async {
    try {
      return await files.readMeta(key, id);
    } on Object {
      return null;
    }
  }

  static Future<void> _writeKey(AblageBackend dir, Uint8List recovery) async {
    final name = '${ArchiveFiles.keyFileName}-${DateTime.now().microsecondsSinceEpoch}';
    await dir.create(name, recovery);
    for (final f in await dir.list()) {
      if (f.name != name && f.name.startsWith(ArchiveFiles.keyFileName)) await dir.delete(f.name);
    }
  }

  /// Kopiert blockweise und liest danach das Ziel zur Probe.
  static Future<void> _copy(AblageBackend from, AblageBackend to, String name, int size) async {
    Future<Digest> digest(AblageBackend dir, Future<void> Function(Uint8List)? sink) async {
      Digest? value;
      final input = sha256.startChunkedConversion(_Sink((d) => value = d));
      for (var at = 0; at < size;) {
        final part = await dir.read(name, at, size - at > _chunk ? _chunk : size - at);
        if (part.isEmpty) throw const AblageException('Datei kürzer als erwartet.');
        input.add(part);
        if (sink != null) await sink(part);
        at += part.length;
      }
      input.close();
      return value!;
    }

    var created = false;
    try {
      final source = await digest(from, (part) async {
        if (!created) {
          await to.create(name, part);
          created = true;
        } else {
          await to.append(name, part);
        }
      });
      if (await to.size(name) != size || await digest(to, null) != source) {
        throw const AblageException('Die Kontrolle nach dem Schreiben passt nicht.');
      }
    } on Object {
      if (created) await to.delete(name);
      rethrow;
    }
  }

  /// Liest einen Export: [entries] sind alle Dateien unter dem gewählten Ordner.
  /// Gibt Kandidaten für den gewöhnlichen Import zurück.
  static Future<({List<ArchiveCandidate> files, int unreadable})> read(
    List<BackupEntry> entries,
    String recoveryKey, {
    void Function(int done, int total)? onProgress,
  }) async {
    final keys = [
      for (final e in entries)
        if (e.name.startsWith(ArchiveFiles.keyFileName)) e,
    ]..sort((a, b) => (b.rel.contains(folderName) ? 1 : 0) - (a.rel.contains(folderName) ? 1 : 0));
    if (keys.isEmpty) throw const AblageException('In diesem Ordner liegt kein Archiv-Export.');
    Uint8List? key;
    var root = '';
    for (final e in keys) {
      final source = e.open();
      key = await ArchiveKeys.unwrapWithRecovery(await source.read(0, source.size), recoveryKey);
      if (key != null) {
        root = e.rel.substring(0, e.rel.length - e.name.length);
        break;
      }
    }
    if (key == null) throw const AblageException('Der Wiederherstellungsschlüssel passt nicht zu diesem Export.');

    final dirs = <String, Map<String, BackupEntry>>{};
    for (final e in entries) {
      if (!e.rel.startsWith(root)) continue;
      final parts = e.rel.substring(root.length).split('/');
      if (parts.length == 2) (dirs[parts.first] ??= {})[parts.last] = e;
    }
    final files = ArchiveFiles((sub) => _Entries(dirs[sub] ?? const {}));
    final ids = [
      for (final d in dirs.values)
        for (final n in d.keys)
          if (n.endsWith('.fam')) n.substring(0, n.length - 4),
    ];
    final out = <ArchiveCandidate>[];
    var unreadable = 0;
    final k = key;
    for (var i = 0; i < ids.length; i++) {
      onProgress?.call(i, ids.length);
      try {
        final id = ids[i];
        final meta = await files.readMeta(k, id);
        final size = meta['size'] as int;
        final folder = meta['folder'] as String;
        final name = meta['name'] as String;
        if (!dirs[id.substring(0, 2)]!.containsKey('$id.fab')) throw const AblageException('Inhalt fehlt.');
        out.add(
          ArchiveCandidate(
            source: 'zurueck',
            rel: folder.isEmpty ? name : '$folder/$name',
            size: size,
            modified: meta['mod'] as int,
            sha: meta['sha256'] as String,
            open: () => _Decrypting(files, k, id, size),
          ),
        );
      } on Object {
        unreadable++;
      }
    }
    return (files: out, unreadable: unreadable);
  }
}

typedef BackupEntry = ({String rel, String name, int size, AblageSource Function() open});

class BackupReport {
  var written = 0, present = 0, failed = 0;
  var stopped = false;

  /// Alles liegt jetzt im Ziel.
  bool get complete => !stopped && failed == 0;
  String get title => '$written kopiert · $present schon dort · $failed fehlgeschlagen${stopped ? ' · angehalten' : ''}';
}

class _Sink implements Sink<Digest> {
  _Sink(this.done);
  final void Function(Digest) done;
  @override
  void add(Digest data) => done(data);
  @override
  void close() {}
}

/// Ein Export-Unterordner, nur zum Lesen.
class _Entries implements AblageBackend {
  _Entries(this.entries);
  final Map<String, BackupEntry> entries;
  final _open = <String, AblageSource>{};

  AblageSource _source(String name) => _open[name] ??= (entries[name] ?? (throw const AblageException('Datei fehlt.'))).open();

  @override
  Future<Uint8List> read(String name, int offset, int length) {
    final s = _source(name);
    return s.read(offset, offset + length > s.size ? s.size - offset : length);
  }

  @override
  Future<int> size(String name) async => _source(name).size;

  @override
  Object? noSuchMethod(Invocation invocation) => throw UnsupportedError('Ein Export wird nur gelesen.');
}

/// Entschlüsselt erst beim Lesen.
class _Decrypting implements AblageSource {
  _Decrypting(this.files, this.key, this.id, this.size);
  final ArchiveFiles files;
  final Uint8List key;
  final String id;
  @override
  final int size;
  Future<ArchiveReader>? _reader;

  @override
  Future<Uint8List> read(int offset, int length) async => (await (_reader ??= files.open(Uint8List.fromList(key), id, size))).read(offset, length);
}
