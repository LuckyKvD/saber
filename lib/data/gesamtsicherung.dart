import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive_io.dart';
import 'package:crypto/crypto.dart' as hash;
import 'package:cryptography/cryptography.dart';
import 'package:saber/data/crypto/feder_crypto.dart';

/// Eine Datei in der Gesamtsicherung (Angaben stammen aus dem verschlüsselten Manifest).
class SicherungDatei {
  const SicherungDatei({required this.path, required this.size, required this.modifiedMs, required this.sha256, required this.entry});

  /// Logischer Pfad, z. B. `/Notizen/a.sbn2` (mit führendem Schrägstrich).
  final String path;
  final int size;
  final int modifiedMs;

  /// SHA-256 des Klartexts (hex).
  final String sha256;

  /// Name des Eintrags im ZIP (`d/<verschlüsselter Pfad>.fde`).
  final String entry;

  Map<String, dynamic> toJson() => {'p': path, 's': size, 'm': modifiedMs, 'h': sha256, 'e': entry};

  factory SicherungDatei.fromJson(Map<String, dynamic> j) =>
      SicherungDatei(path: j['p'] as String, size: j['s'] as int, modifiedMs: j['m'] as int, sha256: j['h'] as String, entry: j['e'] as String);
}

class SicherungManifest {
  const SicherungManifest({required this.created, required this.appVersion, required this.files, required this.hasSettings});

  final DateTime created;
  final String appVersion;
  final List<SicherungDatei> files;
  final bool hasSettings;

  int get totalBytes => files.fold(0, (a, f) => a + f.size);
}

/// Feder-Gesamtsicherung, Format 1 (siehe `docs/gesamtsicherung-format.md`).
///
/// ZIP mit: `kopf.json` (Klartext: Formatname, Version, Kopie des Tresors), `manifest.fde` (verschlüsselt),
/// `einstellungen.fde` (verschlüsselt, optional) und `d/<verschlüsselter Pfad>.fde` je Datei (Feder-Krypto 1,
/// Pfad als AAD). Dateinamen und Inhalte stehen nirgends im Klartext.
abstract class Gesamtsicherung {
  static const formatName = 'feder-gesamtsicherung';
  static const formatVersion = 1;

  static const _kopf = 'kopf.json';
  static const _manifest = 'manifest.fde';
  static const _settings = 'einstellungen.fde';
  static const _manifestPath = '/_manifest';
  static const _settingsPath = '/_einstellungen';

  /// Wird nie gesichert (liegt nicht im Datenordner bzw. ist nur Zwischenstand).
  static bool isExcluded(String relative) => relative.endsWith('.feder-tmp') || relative == 'feder-vault.json';

  /// Erstellt die Sicherung nach [target]. Gesichert wird der Klartext der Dateien ([readBytes] entschlüsselt
  /// lokal verschlüsselte Dateien); verschlüsselt wird mit dem Hauptschlüssel. [vault] ist die (selbst
  /// verschlüsselte) Tresor-Kopie, mit der Passwort oder Wiederherstellungsschlüssel die Sicherung öffnen.
  /// Zuerst wird in `<target>.tmp` geschrieben, erst nach erfolgreichem Abschluss umbenannt.
  static Future<SicherungManifest> create({
    required String sourceDir,
    required String target,
    required SecretKey masterKey,
    required Map<String, dynamic> vault,
    Map<String, String> settings = const {},
    Future<List<int>> Function(File file)? readBytes,
    DateTime? now,
    String appVersion = '',
    void Function(int done, int total)? progress,
  }) async {
    final read = readBytes ?? (f) => f.readAsBytes();
    final root = Directory(sourceDir);
    final files = <File>[];
    final rels = <String>[];
    if (root.existsSync()) {
      for (final e in root.listSync(recursive: true, followLinks: false)) {
        if (e is! File) continue;
        final rel = e.path.substring(root.path.length).replaceAll('\\', '/').replaceFirst(RegExp('^/'), '');
        if (isExcluded(rel)) continue;
        files.add(e);
        rels.add(rel);
      }
    }
    final tmp = File('$target.tmp');
    if (tmp.existsSync()) tmp.deleteSync();
    final encoder = ZipFileEncoder()..create(tmp.path);
    try {
      void add(String name, List<int> bytes) {
        final b = Uint8List.fromList(bytes);
        encoder.addArchiveFile(ArchiveFile.noCompress(name, b.length, b));
      }

      add(_kopf, utf8.encode(jsonEncode({'format': formatName, 'version': formatVersion, 'vault': vault})));

      final entries = <SicherungDatei>[];
      for (var i = 0; i < files.length; i++) {
        final plain = await read(files[i]);
        final path = '/${rels[i]}';
        final entry = 'd/${await FederCrypto.encryptPath(masterKey, path)}.fde';
        add(entry, await FederCrypto.encryptFile(masterKey, plain, path: path));
        entries.add(
          SicherungDatei(
            path: path,
            size: plain.length,
            modifiedMs: files[i].lastModifiedSync().millisecondsSinceEpoch,
            sha256: hash.sha256.convert(plain).toString(),
            entry: entry,
          ),
        );
        progress?.call(i + 1, files.length);
        // Der Oberfläche und der Speicherbereinigung Luft lassen (sonst friert die App bei vielen großen Dateien ein).
        await Future<void>.delayed(const Duration(milliseconds: 1));
      }

      final hasSettings = settings.isNotEmpty;
      if (hasSettings) {
        add(_settings, await FederCrypto.encryptFile(masterKey, utf8.encode(jsonEncode(settings)), path: _settingsPath));
      }

      final created = (now ?? DateTime.now()).toUtc();
      final manifest = {
        'format': formatName,
        'version': formatVersion,
        'created': created.toIso8601String(),
        'appVersion': appVersion,
        'settings': hasSettings,
        'files': [for (final f in entries) f.toJson()],
      };
      add(_manifest, await FederCrypto.encryptFile(masterKey, utf8.encode(jsonEncode(manifest)), path: _manifestPath));
      await encoder.close();
      final out = File(target);
      if (out.existsSync()) out.deleteSync();
      tmp.renameSync(target);
      return SicherungManifest(created: created, appVersion: appVersion, files: entries, hasSettings: hasSettings);
    } on Object {
      try {
        await encoder.close();
      } on Object {
        // ignorieren
      }
      if (tmp.existsSync()) tmp.deleteSync();
      rethrow;
    }
  }

  /// Liest nur den Klartext-Kopf und liefert die Tresor-Kopie (ohne Schlüssel möglich).
  static Future<Map<String, dynamic>> readVault(File zip) => _use(zip, (archive) async {
    final k = archive.findFile(_kopf);
    if (k == null) throw const FederCryptoException('Das ist keine Feder-Gesamtsicherung (kopf.json fehlt).');
    final Map<String, dynamic> head;
    try {
      head = jsonDecode(utf8.decode(k.content as List<int>)) as Map<String, dynamic>;
    } on Object {
      throw const FederCryptoException('Kopf der Sicherung ist unlesbar.');
    }
    if (head['format'] != formatName) throw const FederCryptoException('Das ist keine Feder-Gesamtsicherung.');
    final v = head['version'];
    if (v is! int || v > formatVersion) {
      throw FederCryptoException('Diese Sicherung hat ein neueres Format ($v). Bitte Feder aktualisieren.');
    }
    return head['vault'] as Map<String, dynamic>;
  });

  /// Öffnet die Sicherung mit dem Hauptschlüssel und liefert das (entschlüsselte, geprüfte) Manifest.
  static Future<SicherungManifest> open(File zip, SecretKey masterKey) => _use(zip, (a) => _open(a, masterKey));

  static Future<SicherungManifest> _open(Archive archive, SecretKey masterKey) async {
    final m = archive.findFile(_manifest);
    if (m == null) throw const FederCryptoException('Das Manifest der Sicherung fehlt.');
    final Map<String, dynamic> j;
    try {
      j = jsonDecode(utf8.decode(await FederCrypto.decryptFile(masterKey, m.content as List<int>, path: _manifestPath))) as Map<String, dynamic>;
    } on FederCryptoException {
      throw const FederCryptoException('Falscher Schlüssel oder beschädigte Sicherung (Manifest nicht lesbar).');
    }
    if (j['format'] != formatName || (j['version'] as int) > formatVersion) {
      throw const FederCryptoException('Unbekanntes Format der Sicherung.');
    }
    return SicherungManifest(
      created: DateTime.parse(j['created'] as String),
      appVersion: (j['appVersion'] as String?) ?? '',
      hasSettings: (j['settings'] as bool?) ?? false,
      files: [for (final f in j['files'] as List<dynamic>) SicherungDatei.fromJson(f as Map<String, dynamic>)],
    );
  }

  /// Einstellungen (leer, wenn keine enthalten sind).
  static Future<Map<String, String>> readSettings(File zip, SecretKey masterKey) => _use(zip, (archive) async {
    final s = archive.findFile(_settings);
    if (s == null) return {};
    final j = jsonDecode(utf8.decode(await FederCrypto.decryptFile(masterKey, s.content as List<int>, path: _settingsPath)));
    return (j as Map<String, dynamic>).map((k, v) => MapEntry(k, v as String));
  });

  /// Geht alle Dateien durch: entschlüsselt jede, prüft Pfadbindung, Größe und SHA-256, und meldet fehlende oder
  /// überzählige Einträge. [onFile] bekommt Klartext (für die Wiederherstellung). Wirft bei jedem Fehler.
  static Future<SicherungManifest> process(
    File zip,
    SecretKey masterKey, {
    Future<void> Function(SicherungDatei file, Uint8List plain)? onFile,
    bool Function(SicherungDatei file)? where,
    void Function(int done, int total)? progress,
  }) => _use(zip, (archive) async {
    final manifest = await _open(archive, masterKey);
    final listed = {for (final f in manifest.files) f.entry};
    for (final f in archive.files) {
      if (!f.isFile) continue;
      if (f.name == _kopf || f.name == _manifest || f.name == _settings) continue;
      if (!listed.contains(f.name)) throw FederCryptoException('Unerwarteter Eintrag in der Sicherung: ${f.name}');
    }
    var done = 0;
    for (final d in manifest.files) {
      if (where != null && !where(d)) continue;
      final e = archive.findFile(d.entry);
      if (e == null) throw FederCryptoException('Eintrag fehlt in der Sicherung: ${d.path}');
      final Uint8List plain;
      try {
        plain = await FederCrypto.decryptFile(masterKey, e.content as List<int>, path: d.path);
      } finally {
        // Das ZIP-Paket behält Inhalte nach dem ersten Zugriff im Speicher; ohne das hier läge am Ende die ganze Sicherung im RAM.
        e.clear();
      }
      if (plain.length != d.size || hash.sha256.convert(plain).toString() != d.sha256) {
        throw FederCryptoException('Prüfsumme stimmt nicht: ${d.path}');
      }
      await onFile?.call(d, plain);
      progress?.call(++done, manifest.files.length);
      await Future<void>.delayed(const Duration(milliseconds: 1));
    }
    return manifest;
  });

  /// Vorschau für [mode]; [local] liefert für einen Pfad (existiert, geändert-ms).
  static RestorePlan plan(SicherungManifest m, RestoreMode mode, ({bool exists, int ms}) Function(String path) local) {
    var restore = 0, skip = 0, overwrite = 0, newer = 0;
    for (final f in m.files) {
      if (!isSafePath(f.path)) {
        skip++;
        continue;
      }
      final l = local(f.path);
      if (shouldRestore(mode, exists: l.exists, localMs: l.ms, backupMs: f.modifiedMs)) {
        restore++;
        if (l.exists) {
          overwrite++;
          if (l.ms > f.modifiedMs) newer++;
        }
      } else {
        skip++;
      }
    }
    return RestorePlan(restore: restore, skip: skip, overwrite: overwrite, localNewer: newer);
  }

  /// Prüft die ganze Sicherung (entschlüsselt alles, ohne etwas zu schreiben).
  static Future<SicherungManifest> verify(File zip, SecretKey masterKey) => process(zip, masterKey);

  /// Öffnet die ZIP-Datei als Strom (Einträge werden erst beim Zugriff gelesen) und schließt sie danach.
  static Future<T> _use<T>(File zip, Future<T> Function(Archive archive) fn) async {
    final input = InputFileStream(zip.path);
    try {
      final Archive archive;
      try {
        archive = ZipDecoder().decodeStream(input);
      } on Object {
        throw const FederCryptoException('Die Datei ist keine lesbare ZIP-Sicherung.');
      }
      return await fn(archive);
    } finally {
      await input.close();
    }
  }

  /// Wiederherstellungsmodi: nur Fehlendes, Fehlendes plus Neueres aus der Sicherung, oder alles.
  static bool shouldRestore(RestoreMode mode, {required bool exists, required int localMs, required int backupMs}) {
    switch (mode) {
      case RestoreMode.missing:
        return !exists;
      case RestoreMode.newer:
        return !exists || backupMs > localMs;
      case RestoreMode.all:
        return true;
    }
  }

  /// Pfad aus einem (authentisierten) Manifest trotzdem prüfen: absolut, keine leeren Teile, kein `..`.
  static bool isSafePath(String path) {
    if (!path.startsWith('/') || path.contains('\\') || path.contains('\u0000')) return false;
    final parts = path.substring(1).split('/');
    return parts.isNotEmpty && parts.every((p) => p.isNotEmpty && p != '.' && p != '..');
  }
}

enum RestoreMode { missing, newer, all }

/// Vorschau, was ein Modus tun würde.
class RestorePlan {
  const RestorePlan({required this.restore, required this.skip, required this.overwrite, required this.localNewer});

  /// Dateien, die geschrieben würden (inkl. neu anzulegende).
  final int restore;
  final int skip;

  /// Davon vorhandene Dateien, die überschrieben würden.
  final int overwrite;

  /// Überschriebene Dateien, die lokal **neuer** sind als in der Sicherung (Rückschritt-Warnung).
  final int localNewer;
}
