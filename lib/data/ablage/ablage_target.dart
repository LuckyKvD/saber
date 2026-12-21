import 'dart:convert';
import 'dart:typed_data';

import 'package:saber/data/ablage/ablage_backend.dart';
import 'package:saber/data/ablage/ablage_browse.dart';
import 'package:saber/data/ablage/ablage_remote.dart';
import 'package:saber/data/ablage/ablage_store.dart';
import 'package:saber/data/ablage/ablage_sync.dart';

/// Ein lokales Sicherungsziel (SD-Karte, USB-Stick, Ordner im Gerät). Der Nutzer wählt je Ziel:
/// verschlüsselt (die schon verschlüsselten Dateien 1:1) oder unverschlüsselt (echte Namen und Ordner).
class AblageTarget {
  const AblageTarget({required this.id, required this.tree, required this.name, required this.encrypted, this.lastRun = 0, this.lastText = ''});

  final String id;
  final String tree;
  final String name;
  final bool encrypted;
  final int lastRun;
  final String lastText;

  /// Unterordner auf dem Ziel.
  String get sub => encrypted ? encryptedSub : plainSub;
  static const encryptedSub = 'Feder-Ablage-Sicherung';
  static const plainSub = 'Feder-Ablage-Klartext';

  AblageTarget copyWith({int? lastRun, String? lastText}) =>
      AblageTarget(id: id, tree: tree, name: name, encrypted: encrypted, lastRun: lastRun ?? this.lastRun, lastText: lastText ?? this.lastText);

  Map<String, Object> toJson() => {'id': id, 'tree': tree, 'name': name, 'enc': encrypted, 'run': lastRun, 'text': lastText};

  static AblageTarget? fromJson(Object? j) {
    if (j is! Map) return null;
    final id = j['id'], tree = j['tree'], name = j['name'];
    if (id is! String || tree is! String || name is! String || id.isEmpty || tree.isEmpty) return null;
    return AblageTarget(id: id, tree: tree, name: name, encrypted: j['enc'] != false, lastRun: (j['run'] as num?)?.toInt() ?? 0, lastText: (j['text'] as String?) ?? '');
  }

  static List<AblageTarget> parseList(String raw) {
    if (raw.trim().isEmpty) return [];
    try {
      return (jsonDecode(raw) as List<dynamic>).map(AblageTarget.fromJson).whereType<AblageTarget>().toList();
    } on Object {
      return [];
    }
  }

  static String encodeList(List<AblageTarget> l) => jsonEncode([for (final t in l) t.toJson()]);
}

/// Macht einen [AblageBackend]-Ordner zum „Server“ für den Abgleich. Angefangene Dateien (`.part`) sind unsichtbar;
/// fertig ist eine Datei erst nach dem Umbenennen.
class BackendRemote implements AblageRemote {
  BackendRemote(this.backend, {this.chunk = 4 * 1024 * 1024});
  final AblageBackend backend;
  final int chunk;

  @override
  Future<void> ensure() async {
    await backend.list();
  }

  @override
  Future<List<RemoteFile>> list() async => [
    for (final f in await backend.list())
      if (!f.name.endsWith('.part')) RemoteFile(f.name, f.size),
  ];

  @override
  Future<Uint8List> read(String name, int offset, int length) => backend.read(name, offset, length);

  @override
  Future<void> upload(String name, int size, Future<Uint8List> Function(int offset, int length) reader, {void Function(int done, int total)? onProgress, bool Function()? cancelled}) async {
    final part = '$name.part';
    if ((await backend.list()).any((f) => f.name == part)) await backend.delete(part);
    var done = 0;
    var first = true;
    while (done < size || first) {
      if (cancelled?.call() ?? false) {
        await backend.delete(part);
        throw const AblageException('Abgebrochen.');
      }
      final n = size - done < chunk ? size - done : chunk;
      final piece = n == 0 ? Uint8List(0) : await reader(done, n);
      if (piece.length != n) {
        await backend.delete(part);
        throw const AblageException('Lokale Datei lieferte weniger als erwartet.');
      }
      if (first) {
        await backend.create(part, piece);
        first = false;
      } else {
        await backend.append(part, piece);
      }
      done += n;
      onProgress?.call(done, size);
    }
    if (await backend.size(part) != size) {
      await backend.delete(part);
      throw const AblageException('Auf dem Ziel angekommene Datei hat die falsche Größe.');
    }
    await backend.rename(part, name);
  }

  @override
  Future<void> delete(String name) => backend.delete(name);
}

/// Bericht eines Sicherungs- oder Wiederherstellungslaufs.
class TargetReport {
  int done = 0;
  int skipped = 0;
  int cloudOnly = 0;

  /// Dokumente, die in der Ablage im Papierkorb liegen (also nicht fehlen).
  int trashed = 0;
  final List<String> errors = [];
  bool cancelled = false;

  bool get ok => errors.isEmpty && !cancelled && cloudOnly == 0;

  String summary(String verb) {
    final parts = <String>[
      if (done > 0) '$done $verb',
      if (skipped > 0) '$skipped unverändert',
      if (cloudOnly > 0) '$cloudOnly übersprungen (Inhalt liegt nur auf dem Server)',
    ];
    final base = parts.isEmpty ? 'Nichts zu tun' : parts.join(', ');
    if (cancelled) return '$base · abgebrochen';
    if (errors.isNotEmpty) return '$base · ${errors.length} Fehler';
    return base;
  }
}

abstract class AblageTargets {
  const AblageTargets._();

  /// Verschlüsselte Sicherung: nur Hinaufkopieren der schon verschlüsselten Dateien. Löscht nie etwas auf dem Ziel
  /// und nie etwas lokal; was dort schon liegt, bleibt unberührt.
  static Future<TargetReport> backupEncrypted(
    AblageStore store,
    AblageBackend target, {
    void Function(String text)? onStatus,
    void Function(int done, int total)? onProgress,
    bool Function()? cancelled,
  }) async {
    final sync = AblageSync(store: store, remote: BackendRemote(target), state: MemorySyncState(), keepAllLocal: true, mode: AblageSyncMode.backupOnly);
    final r = await sync.run(onStatus: onStatus, onProgress: onProgress, cancelled: cancelled);
    return _fromSync(r);
  }

  /// Wiederherstellung vom verschlüsselten Ziel: lädt, was lokal fehlt; jede Datei wird vollständig geprüft
  /// (falscher Schlüssel oder beschädigte Datei wird abgewiesen). Löscht nie etwas.
  static Future<TargetReport> restoreEncrypted(
    AblageStore store,
    AblageBackend target, {
    void Function(String text)? onStatus,
    void Function(int done, int total)? onProgress,
    bool Function()? cancelled,
  }) async {
    final sync = AblageSync(store: store, remote: BackendRemote(target), state: MemorySyncState(), keepAllLocal: true, mode: AblageSyncMode.restoreOnly);
    final r = await sync.run(onStatus: onStatus, onProgress: onProgress, cancelled: cancelled);
    return _fromSync(r);
  }

  static TargetReport _fromSync(AblageSyncResult r) {
    final t = TargetReport()
      ..done = r.uploaded + r.downloaded
      ..errors.addAll(r.errors)
      ..cancelled = r.cancelled;
    if (r.waiting != null) t.errors.add(r.waiting!);
    return t;
  }

  /// Zeichen, die auf FAT/exFAT oder in Android-Namen Ärger machen.
  static String safeName(String n) {
    final c = n.replaceAll(RegExp(r'[\\/:*?"<>|\u0000-\u001f]'), '_').trim();
    final t = c.replaceAll(RegExp(r'[. ]+$'), '');
    return t.isEmpty ? 'Datei' : t;
  }

  /// Unverschlüsseltes Abbild: jede Datei mit ihrem echten Namen im echten Ordner. [backendFor] liefert den Zielordner
  /// (Unterordner relativ zum Klartext-Ordner). Eine schon vorhandene gleich große Datei bleibt; eine andere Größe
  /// ersetzt sie erst, wenn die neue vollständig geschrieben ist. Auf dem Ziel wird nie gelöscht, was nicht mehr in der Ablage liegt.
  static Future<TargetReport> backupPlain(
    AblageStore store,
    AblageScan scan,
    AblageBackend Function(String folder) backendFor, {
    void Function(String text)? onStatus,
    void Function(int done, int total)? onProgress,
    bool Function()? cancelled,
  }) async {
    final rep = TargetReport();
    final docs = [for (final d in scan.docs) if (!AblageBrowse.isMarker(d)) d];
    final total = docs.fold<int>(0, (a, d) => a + d.size);
    var doneBytes = 0;
    final taken = <String, Set<String>>{};
    final listed = <String, Map<String, int>>{};
    for (var i = 0; i < docs.length; i++) {
      if (cancelled?.call() ?? false) {
        rep.cancelled = true;
        return rep;
      }
      final d = docs[i];
      if (!scan.isLocal(d)) {
        rep.cloudOnly++;
        continue;
      }
      onStatus?.call('Schreibe ${i + 1} von ${docs.length} …');
      try {
        final folder = [for (final p in d.folder.split('/')) if (p.isNotEmpty) safeName(p)].join('/');
        final be = backendFor(folder);
        final have = listed[folder] ??= {for (final f in await be.list()) f.name: f.size};
        final used = taken[folder] ??= {};
        var name = safeName(d.name);
        var n = 2;
        final dot = name.lastIndexOf('.');
        final stem = dot > 0 ? name.substring(0, dot) : name;
        final ext = dot > 0 ? name.substring(dot) : '';
        while (used.contains(name)) {
          name = '$stem ($n)$ext';
          n++;
        }
        used.add(name);
        if (have[name] == d.size) {
          rep.skipped++;
          doneBytes += d.size;
          onProgress?.call(doneBytes, total);
          continue;
        }
        final part = '$name.part';
        if (have.containsKey(part)) await be.delete(part);
        var first = true;
        var written = 0;
        await for (final piece in store.readContent(d)) {
          if (cancelled?.call() ?? false) {
            if (!first) await be.delete(part);
            rep.cancelled = true;
            return rep;
          }
          if (first) {
            await be.create(part, piece);
            first = false;
          } else {
            await be.append(part, piece);
          }
          written += piece.length;
          onProgress?.call(doneBytes + written, total);
        }
        if (first) await be.create(part, Uint8List(0));
        if (await be.size(part) != d.size) {
          await be.delete(part);
          throw const AblageException('Geschriebene Datei hat die falsche Größe.');
        }
        if (have.containsKey(name)) await be.delete(name);
        await be.rename(part, name);
        have[name] = d.size;
        doneBytes += d.size;
        rep.done++;
      } on Object catch (e) {
        rep.errors.add('${d.name}: $e');
      }
    }
    return rep;
  }
}
