import 'dart:io';
import 'dart:typed_data';

import 'package:saber/data/ablage/ablage_backend.dart';
import 'package:saber/data/ablage/ablage_store.dart';

/// Quelle über Android-Ordnerzugriff (eine Datei im gewählten Quellordner).
class SafSource implements AblageSource {
  SafSource(this.uri, this.size);
  final String uri;
  @override
  final int size;

  @override
  Future<Uint8List> read(int offset, int length) async => (await SafBackend.invoke('ablRead', {'uri': uri, 'offset': offset, 'length': length})) as Uint8List;
}

/// Quelle aus dem Speicher (kleine Dateien, z. B. Feder-Dokumente).
class BytesSource implements AblageSource {
  BytesSource(this.bytes);
  final Uint8List bytes;

  @override
  int get size => bytes.length;

  @override
  Future<Uint8List> read(int offset, int length) async {
    if (offset >= bytes.length) return Uint8List(0);
    final end = offset + length > bytes.length ? bytes.length : offset + length;
    return Uint8List.sublistView(bytes, offset, end);
  }
}

/// Quelle über eine gewöhnliche Datei (Tests).
class FileSource implements AblageSource {
  FileSource(this.file) : size = file.lengthSync();
  final File file;
  @override
  final int size;

  @override
  Future<Uint8List> read(int offset, int length) async {
    final raf = await file.open();
    try {
      await raf.setPosition(offset);
      return await raf.read(length);
    } finally {
      await raf.close();
    }
  }
}

/// Eine Datei, die importiert werden soll.
class ImportCandidate {
  ImportCandidate({required this.rel, required this.size, required this.modified, required this.open, required this.deleteSource});

  /// Relativer Pfad mit `/` ab dem Quellordner.
  final String rel;
  final int size;
  final int modified;
  final AblageSource Function() open;
  final Future<void> Function() deleteSource;

  String get name => rel.contains('/') ? rel.substring(rel.lastIndexOf('/') + 1) : rel;
  String get folder => rel.contains('/') ? rel.substring(0, rel.lastIndexOf('/')) : '';
}

enum ImportStatus { ok, skipped, failed }

class ImportEntry {
  ImportEntry({required this.path, required this.size, required this.status, this.sha256, this.error, this.candidate});
  final String path;
  final int size;
  final ImportStatus status;
  final String? sha256;
  final String? error;
  final ImportCandidate? candidate;
}

class ImportReport {
  ImportReport(this.entries, {this.cancelled = false});
  final List<ImportEntry> entries;
  final bool cancelled;

  int get ok => entries.where((e) => e.status == ImportStatus.ok).length;
  int get skipped => entries.where((e) => e.status == ImportStatus.skipped).length;
  int get failed => entries.where((e) => e.status == ImportStatus.failed).length;
  int get bytes => entries.where((e) => e.status == ImportStatus.ok).fold(0, (a, e) => a + e.size);

  /// Nur diese Quellen dürfen nach ausdrücklicher Bestätigung gelöscht werden: geprüft kopiert.
  List<ImportEntry> get deletable => entries.where((e) => e.status == ImportStatus.ok && e.candidate != null).toList();

  /// Prüfbericht als Text (Prüfsummen gekürzt).
  String toText() {
    final b = StringBuffer()
      ..writeln('Importbericht')
      ..writeln('Importiert und geprüft: $ok · Übersprungen (schon vorhanden): $skipped · Fehlgeschlagen: $failed')
      ..writeln('Menge: ${_mb(bytes)}');
    if (cancelled) b.writeln('Der Import wurde abgebrochen.');
    for (final e in entries) {
      final s = switch (e.status) {
        ImportStatus.ok => 'OK   SHA-256 ${e.sha256!.substring(0, 16)}…',
        ImportStatus.skipped => 'SCHON VORHANDEN',
        ImportStatus.failed => 'FEHLER: ${e.error}',
      };
      b.writeln('${e.path} (${_mb(e.size)}) – $s');
    }
    return b.toString();
  }

  static String _mb(int b) => b >= 1024 * 1024 ? '${(b / 1024 / 1024).toStringAsFixed(1)} MB' : '${(b / 1024).toStringAsFixed(1)} KB';
}

/// Spielt Dateien in die Ablage ein. Jede Datei wird einzeln geprüft; ein Fehler stoppt die anderen nicht.
class AblageImporter {
  AblageImporter(this.store);
  final AblageStore store;

  Future<ImportReport> run(
    List<ImportCandidate> items, {
    required List<AblageDoc> existing,
    void Function(int index, int total, String path, int done, int size)? onProgress,
    bool Function()? cancelled,
  }) async {
    final out = <ImportEntry>[];
    final known = {for (final d in existing) '${d.path}|${d.size}|${d.modified}'};
    for (var i = 0; i < items.length; i++) {
      if (cancelled?.call() ?? false) return ImportReport(out, cancelled: true);
      final c = items[i];
      if (known.contains('${c.rel}|${c.size}|${c.modified}')) {
        out.add(ImportEntry(path: c.rel, size: c.size, status: ImportStatus.skipped));
        continue;
      }
      if (c.size < 0) {
        out.add(ImportEntry(path: c.rel, size: 0, status: ImportStatus.failed, error: 'Größe der Quelldatei unbekannt'));
        continue;
      }
      try {
        final doc = await store.add(
          name: c.name,
          folder: c.folder,
          source: c.open(),
          modified: c.modified,
          onProgress: (done, total) => onProgress?.call(i, items.length, c.rel, done, total),
          cancelled: cancelled,
        );
        out.add(ImportEntry(path: c.rel, size: c.size, status: ImportStatus.ok, sha256: doc.sha256, candidate: c));
      } on Object catch (e) {
        if (cancelled?.call() ?? false) {
          return ImportReport(out, cancelled: true);
        }
        out.add(ImportEntry(path: c.rel, size: c.size, status: ImportStatus.failed, error: '$e'));
      }
    }
    return ImportReport(out);
  }

  /// Liest den Quellordner (Android): Liste aller Dateien mit relativem Pfad.
  static Future<List<ImportCandidate>> walk(String treeUri) async {
    final l = ((await SafBackend.invoke('ablWalk', {'uri': treeUri})) as List<Object?>?) ?? const [];
    return [
      for (final e in l.whereType<Map<Object?, Object?>>())
        () {
          final uri = e['uri']! as String;
          final size = (e['size'] as num?)?.toInt() ?? 0;
          return ImportCandidate(
            rel: e['rel']! as String,
            size: size,
            modified: (e['modified'] as num?)?.toInt() ?? 0,
            open: () => SafSource(uri, size),
            deleteSource: () async {
              await SafBackend.invoke('ablDelete', {'uri': uri});
            },
          );
        }(),
    ];
  }
}
