import 'dart:typed_data';

import 'package:flutter/services.dart';

/// Ergebnis von Dateiwahl/Statusabfrage über das Storage Access Framework.
class PdfLabFile {
  const PdfLabFile({
    required this.uri,
    required this.name,
    required this.size,
    required this.modified,
    required this.canWrite,
  });

  final String uri;
  final String name;
  final int size;
  final int modified;
  final bool canWrite;

  factory PdfLabFile.fromMap(Map<Object?, Object?> m) => PdfLabFile(
    uri: m['uri'] as String,
    name: (m['name'] as String?) ?? '?',
    size: (m['size'] as num?)?.toInt() ?? -1,
    modified: (m['modified'] as num?)?.toInt() ?? -1,
    canWrite: (m['canWrite'] as bool?) ?? false,
  );

  @override
  String toString() => '$name ($size Byte, geändert $modified, '
      'schreibbar: ${canWrite ? "ja" : "nein"})';
}

/// Dünner Dart-Zugang zum Kotlin-Kanal `de.luckykvd.feder/pdflib`.
/// Nur für das PDF-Labor (Phase 0).
abstract class PdfLabNative {
  static const _ch = MethodChannel('de.luckykvd.feder/pdflib');

  static Future<PdfLabFile?> pick() async {
    final m = await _ch.invokeMethod<Map<Object?, Object?>>('pick');
    return m == null ? null : PdfLabFile.fromMap(m);
  }

  static Future<PdfLabFile?> create(String name) async {
    final m = await _ch.invokeMethod<Map<Object?, Object?>>('create', {
      'name': name,
    });
    return m == null ? null : PdfLabFile.fromMap(m);
  }

  static Future<PdfLabFile> stat(String uri) async {
    final m = await _ch.invokeMethod<Map<Object?, Object?>>('stat', {
      'uri': uri,
    });
    return PdfLabFile.fromMap(m!);
  }

  /// Alle Unterordner (relative Pfade) unterhalb eines gewählten Ordners.
  static Future<List<String>> listDirs(String treeUri) async {
    final l = await _ch.invokeMethod<List<Object?>>('listDirs', {'uri': treeUri});
    return [for (final e in l ?? const <Object?>[]) e! as String];
  }

  /// Legt eine PDF direkt in einem gewählten Ordner (SAF-Baum) an.
  static Future<PdfLabFile> createIn(String treeUri, String name, Uint8List bytes, {String? sub}) async {
    final m = await _ch.invokeMethod<Map<Object?, Object?>>('createIn', {
      'uri': treeUri,
      'name': name,
      'bytes': bytes,
      'sub': sub,
    });
    return PdfLabFile.fromMap(m!);
  }

  static Future<Uint8List> read(String uri) async {
    final b = await _ch.invokeMethod<Uint8List>('read', {'uri': uri});
    return b!;
  }

  /// Löscht die Datei. `false`, wenn der Ordner das nicht erlaubt (die Datei bleibt dann unverändert).
  static Future<bool> deleteDoc(String uri) async => await _ch.invokeMethod<bool>('deleteDoc', {'uri': uri}) ?? false;

  /// [mode]: `wt` (kürzen + schreiben), `rwt` oder `w`.
  static Future<PdfLabFile> write(
    String uri,
    Uint8List bytes, {
    String mode = 'wt',
  }) async {
    final m = await _ch.invokeMethod<Map<Object?, Object?>>('write', {
      'uri': uri,
      'bytes': bytes,
      'mode': mode,
    });
    return PdfLabFile.fromMap(m!);
  }

  /// Öffnet einen Dateideskriptor (nur lesen). Mit [closeFd] freigeben.
  static Future<int> openFd(String uri) async =>
      (await _ch.invokeMethod<int>('openFd', {'uri': uri}))!;

  static Future<void> closeFd(int fd) => _ch.invokeMethod<void>('closeFd', {'fd': fd});

  /// Kürzt die Datei auf [size] Byte.
  static Future<PdfLabFile> truncate(String uri, int size) async {
    final m = await _ch.invokeMethod<Map<Object?, Object?>>('truncate', {
      'uri': uri,
      'size': size,
    });
    return PdfLabFile.fromMap(m!);
  }

  /// Ordner wählen (SAF-Baum, dauerhaft). Ergebnis: uri, name.
  static Future<({String uri, String name})?> pickTree() async {
    final m = await _ch.invokeMethod<Map<Object?, Object?>>('pickTree');
    if (m == null) return null;
    return (uri: m['uri']! as String, name: (m['name'] as String?) ?? 'Bibliothek');
  }

  /// Alle PDFs unterhalb eines gewählten Ordners (rekursiv).
  /// [kind]: `pdf` (Standard) oder `video` (Feder-Kino: mp4, mkv, …).
  static Future<List<Map<Object?, Object?>>> listTree(String treeUri, {String kind = 'pdf'}) async {
    final l = await _ch.invokeMethod<List<Object?>>('list', {'uri': treeUri, 'kind': kind});
    return [for (final e in l ?? const <Object?>[]) (e! as Map).cast<Object?, Object?>()];
  }
}
