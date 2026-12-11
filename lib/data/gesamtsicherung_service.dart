import 'dart:io';

import 'package:android_file_picker/android_file_picker.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';
import 'package:cryptography/cryptography.dart';
import 'package:saber/data/backup.dart';
import 'package:saber/data/crypto/feder_crypto.dart';
import 'package:saber/data/crypto/feder_session.dart';
import 'package:saber/data/crypto/vault_store.dart';
import 'package:saber/data/file_manager/file_manager.dart';
import 'package:saber/data/gesamtsicherung.dart';
import 'package:saber/data/prefs.dart';

/// Verbindet [Gesamtsicherung] mit der App: Hauptschlüssel aus der Sitzung, Tresor-Kopie vom Server,
/// Klartext der lokal verschlüsselten Dateien, Zielordner.
abstract class GesamtsicherungService {
  static String _two(int n) => n.toString().padLeft(2, '0');

  static String fileName(DateTime t) => 'feder-gesamtsicherung-${t.year}-${_two(t.month)}-${_two(t.day)}_${_two(t.hour)}${_two(t.minute)}.zip';

  /// Erstellt die Sicherung, prüft sie vollständig und legt sie im gewählten Ordner ab (sonst Auswahl).
  /// Gibt den Zielort zurück, `null` bei Abbruch der Zielwahl. Die Sicherung wird erst gelöscht, wenn sie
  /// am Ziel liegt.
  static Future<({String where, SicherungManifest manifest})?> createAndSave({
    void Function(String status)? status,
  }) async {
    if (!FederSession.isUnlocked) throw StateError('Feder ist nicht entsperrt. Bitte zuerst anmelden.');
    final master = FederSession.masterKey;

    status?.call('Tresor wird geholt …');
    final snap = await NextcloudVaultStore().read();
    if (snap == null) {
      throw const FederCryptoException('Der Tresor ist auf dem Server nicht erreichbar. Ohne ihn lässt sich die Sicherung später nicht öffnen.');
    }
    final base = await getApplicationSupportDirectory();
    final dir = Directory('${base.path}/Gesamtsicherung')..createSync(recursive: true);
    // Reste eines abgebrochenen Laufs (z. B. nach einem Absturz) aufräumen, sie belegen sonst Platz.
    for (final e in dir.listSync()) {
      if (e is File) {
        try {
          e.deleteSync();
        } on Object {
          // ignorieren
        }
      }
    }
    final now = DateTime.now();
    final tmp = File('${dir.path}/${fileName(now)}');
    try {
      status?.call('Dateien werden verschlüsselt …');
      final manifest = await Gesamtsicherung.create(
        sourceDir: FileManager.documentsDirectory,
        target: tmp.path,
        masterKey: master,
        vault: snap.vault,
        readBytes: FileManager.readBytes,
        now: now,
        appVersion: const String.fromEnvironment('FEDER_BUILD'),
        progress: (d, t) => status?.call('Verschlüssele $d von $t …'),
      );
      status?.call('Sicherung wird geprüft …');
      await Gesamtsicherung.process(tmp, master, progress: (d, t) => status?.call('Prüfe $d von $t …'));

      status?.call('Sicherung wird abgelegt …');
      final where = await _place(tmp);
      if (where == null) return null;
      stows.gesamtLast.value = now.toUtc().toIso8601String();
      return (where: where, manifest: manifest);
    } finally {
      try {
        if (tmp.existsSync()) tmp.deleteSync();
      } on Object {
        // ignorieren
      }
    }
  }

  static Future<String?> _place(File tmp) async {
    final dir = stows.gesamtDir.value;
    if (dir.isNotEmpty) {
      try {
        final target = File('$dir/${tmp.uri.pathSegments.last}');
        await tmp.copy(target.path);
        if (target.lengthSync() == tmp.lengthSync()) return target.path;
        target.deleteSync();
      } on Object {
        // Ordner nicht beschreibbar: unten nachfragen.
      }
    }
    final saved = await FilePicker.saveFile(fileName: tmp.uri.pathSegments.last, bytes: await tmp.readAsBytes());
    return saved?.toString();
  }

  static Future<String?> chooseFolder() async {
    final d = await FilePicker.getDirectoryPath(
      dialogTitle: 'Ordner für die Gesamtsicherung',
      androidOptions: defaultTargetPlatform == TargetPlatform.android
          ? const FilePickerAndroidOptions(safOptions: .new(grant: .lifetime, accessMode: .readWrite, persistGrant: true))
          : const .new(),
    );
    if (d != null) stows.gesamtDir.value = d;
    return d;
  }

  /// Öffnet die Sicherung mit Passwort oder Wiederherstellungsschlüssel (über die Tresor-Kopie in der Datei).
  static Future<({SecretKey master, SicherungManifest manifest})> unlock(File zip, {String? password, String? recoveryKey}) async {
    final vault = await Gesamtsicherung.readVault(zip);
    final SecretKey master;
    if (recoveryKey != null && recoveryKey.trim().isNotEmpty) {
      master = await FederCrypto.unlockWithRecoveryKey(vault, recoveryKey.trim());
    } else {
      master = await FederCrypto.unlockWithPassword(vault, password ?? '');
    }
    return (master: master, manifest: await Gesamtsicherung.open(zip, master));
  }

  static ({bool exists, int ms}) _local(String path) {
    final f = FileManager.getFile(path);
    return f.existsSync() ? (exists: true, ms: f.lastModifiedSync().millisecondsSinceEpoch) : (exists: false, ms: 0);
  }

  static RestorePlan plan(SicherungManifest m, RestoreMode mode) => Gesamtsicherung.plan(m, mode, _local);

  /// Spielt die Sicherung ein. Zuerst wird **alles** entschlüsselt und geprüft, ohne zu schreiben; erst danach
  /// wird geschrieben. Bei Modus „newer“ und „all“ wird vorher der jetzige Stand lokal gesichert.
  static Future<({int restored, int skipped})> restore(
    File zip,
    SecretKey master,
    SicherungManifest manifest,
    RestoreMode mode, {
    void Function(String status)? status,
  }) async {
    status?.call('Sicherung wird geprüft …');
    await Gesamtsicherung.verify(zip, master);
    if (mode != RestoreMode.missing) {
      status?.call('Jetziger Stand wird gesichert …');
      await Backup.create();
    }
    var restored = 0;
    var skipped = 0;
    await Gesamtsicherung.process(
      zip,
      master,
      where: (f) {
        if (!Gesamtsicherung.isSafePath(f.path)) {
          skipped++;
          return false;
        }
        final l = _local(f.path);
        final ok = Gesamtsicherung.shouldRestore(mode, exists: l.exists, localMs: l.ms, backupMs: f.modifiedMs);
        if (!ok) skipped++;
        return ok;
      },
      onFile: (f, plain) async {
        await FileManager.writeFile(f.path, plain, awaitWrite: true, lastModified: DateTime.fromMillisecondsSinceEpoch(f.modifiedMs));
        restored++;
      },
      progress: (d, t) => status?.call('Stelle wieder her … $d'),
    );
    return (restored: restored, skipped: skipped);
  }
}
