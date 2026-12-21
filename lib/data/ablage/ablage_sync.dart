import 'dart:convert';
import 'dart:io';

import 'package:saber/data/ablage/ablage_backend.dart';
import 'package:saber/data/ablage/ablage_crypto.dart';
import 'package:saber/data/ablage/ablage_remote.dart';
import 'package:saber/data/ablage/ablage_store.dart';
import 'package:saber/data/net/net_blocked.dart';

/// Merkt sich, welche Dateien der Server beim letzten Abgleich hatte. Daran erkennt Feder, ob eine Datei,
/// die auf dem Server fehlt, dort endgültig gelöscht wurde (war schon da) oder noch nie hochgeladen wurde.
/// Richtung eines Abgleichs. Sicherung und Wiederherstellung löschen nie etwas, weder hier noch auf der Gegenseite.
enum AblageSyncMode { twoWay, backupOnly, restoreOnly }

abstract class AblageSyncState {
  Future<Set<String>> load();
  Future<void> save(Set<String> seen);
}

class FileSyncState implements AblageSyncState {
  FileSyncState(this.file);
  final File file;

  @override
  Future<Set<String>> load() async {
    if (!file.existsSync()) return {};
    try {
      return {...(jsonDecode(await file.readAsString()) as List<dynamic>).cast<String>()};
    } on Object {
      return {};
    }
  }

  @override
  Future<void> save(Set<String> seen) async {
    final tmp = File('${file.path}.tmp');
    await tmp.writeAsString(jsonEncode(seen.toList()..sort()), flush: true);
    await tmp.rename(file.path);
  }
}

class MemorySyncState implements AblageSyncState {
  Set<String> seen = {};
  @override
  Future<Set<String>> load() async => {...seen};
  @override
  Future<void> save(Set<String> s) async => seen = {...s};
}

class AblageSyncResult {
  AblageSyncResult();
  int uploaded = 0;
  int downloaded = 0;
  int removedLocal = 0;
  int purgedRemote = 0;
  final List<String> errors = [];

  /// Anzahl Dateien, die auf dem Server fehlen und lokal gelöscht würden – wartet auf Bestätigung.
  int needsConfirm = 0;
  bool cancelled = false;

  /// Netzprüfung hat gestoppt (Text zur Anzeige).
  String? waiting;

  bool get ok => errors.isEmpty && needsConfirm == 0 && waiting == null && !cancelled;

  String summary() {
    if (needsConfirm > 0) return 'Gestoppt: $needsConfirm Dateien fehlen auf dem Server und würden hier gelöscht. Bitte bestätigen oder prüfen.';
    final parts = <String>[
      if (uploaded > 0) '$uploaded hochgeladen',
      if (downloaded > 0) '$downloaded geladen',
      if (removedLocal > 0) '$removedLocal gelöscht (auf dem Server endgültig entfernt)',
      if (purgedRemote > 0) '$purgedRemote Papierkorb-Dateien endgültig gelöscht',
    ];
    final base = parts.isEmpty ? (errors.isEmpty && !cancelled && waiting == null ? 'Alles auf dem neuesten Stand.' : 'Nichts übertragen') : parts.join(', ');
    if (waiting != null) return '$base · wartet: $waiting';
    if (cancelled) return '$base · abgebrochen';
    if (errors.isNotEmpty) return '$base · ${errors.length} Fehler';
    return base;
  }
}

/// Gleicht die lokale Ablage mit dem Server ab. Alles ist unveränderlich und eindeutig benannt; der Abgleich
/// ist deshalb ein Mengenvergleich der Dateinamen. Die Meta-Datei kommt immer nach ihrem Inhalt (beim Hochladen
/// wie beim Laden), damit kein Gerät ein Dokument ohne Inhalt sieht. Eine fertige Datei wird erst nach vollständiger
/// Prüfung (jeder Block authentifiziert) unter ihrem Namen sichtbar.
class AblageSync {
  AblageSync({required this.store, required this.remote, required this.state, required this.keepAllLocal, this.trashDays = 30, this.mode = AblageSyncMode.twoWay, DateTime Function()? clock})
    : _clock = clock ?? DateTime.now;

  final AblageStore store;
  final AblageRemote remote;
  final AblageSyncState state;

  /// „Alles lokal vorhalten“: auch Inhalte laden; sonst nur die kleinen Meta-Dateien.
  final bool keepAllLocal;
  final int trashDays;
  final AblageSyncMode mode;
  final DateTime Function() _clock;

  AblageBackend get _local => store.backend;

  static const _step = 4 * 1024 * 1024;

  Future<AblageSyncResult> run({
    bool confirmDeletes = false,
    void Function(String text)? onStatus,
    bool Function()? cancelled,
    void Function(int done, int total)? onProgress,
  }) async {
    final res = AblageSyncResult();
    bool stop() => cancelled?.call() ?? false;
    try {
      onStatus?.call('Verbinde mit dem Server …');
      await remote.ensure();
      if (stop()) {
        res.cancelled = true;
        return res;
      }
      onStatus?.call('Lese die Dateiliste vom Server …');
      final remoteList = await remote.list();
      final rNames = {for (final f in remoteList) f.name: f.size};
      var local = await _local.list();
      // Angefangene Downloads, deren Ziel inzwischen fertig ist, wegräumen.
      for (final f in local.where((f) => f.name.endsWith('.part'))) {
        if (local.any((o) => o.name == f.name.substring(0, f.name.length - 5))) await _local.delete(f.name);
      }
      local = [for (final f in local) if (AblageStore.isAblageName(f.name)) f];
      final lNames = {for (final f in local) f.name: f.size};
      final seen = mode == AblageSyncMode.twoWay ? await state.load() : <String>{};

      // 1. Auf dem Server endgültig gelöschte Dateien (waren da, sind jetzt weg).
      var gone = [for (final n in lNames.keys) if (seen.contains(n) && !rNames.containsKey(n)) n]; // leer außer im Abgleich mit Server
      // Fehlt auf dem Server nur der Inhalt, die Meta-Datei aber nicht, ist er dort verloren gegangen – nicht gelöscht worden.
      // Dann behalten wir die lokale Kopie und laden sie neu hoch.
      final liveIds = {for (final n in lNames.keys) if (AblageStore.isMetaName(n) && !gone.contains(n)) n.substring(0, 32)};
      final reupload = [for (final n in gone) if (AblageStore.isContentName(n) && liveIds.contains(n.substring(0, 32))) n];
      if (reupload.isNotEmpty) {
        gone = [for (final n in gone) if (!reupload.contains(n)) n];
        seen.removeAll(reupload);
      }
      final limit = seen.length * 20 ~/ 100 > 5 ? seen.length * 20 ~/ 100 : 5;
      if (gone.length > limit && !confirmDeletes) {
        res.needsConfirm = gone.length;
        return res;
      }

      // 2. Hochladen: neue lokale Dateien, Inhalt vor Meta.
      final newLocal = mode == AblageSyncMode.restoreOnly ? <String>[] : [for (final n in lNames.keys) if (!seen.contains(n) && !rNames.containsKey(n)) n];
      final uploadMeta = <String>[];
      final uploadBlob = <String>[...reupload];
      final skipBlob = <String>{};
      final metaBlob = <String, String>{};
      for (final n in newLocal.where(AblageStore.isMetaName)) {
        try {
          final d = await store.readMetaFile(n);
          final bn = '${d.blob}.fab';
          metaBlob[n] = bn;
          if (gone.contains(bn)) {
            res.errors.add('$n: Dokument wurde auf einem anderen Gerät endgültig gelöscht');
            continue;
          }
          if (lNames.containsKey(bn)) {
            if (lNames[bn] != AblageCrypto.sealedLength(d.size)) {
              res.errors.add('$bn: Größe passt nicht zum Meta, nicht hochgeladen');
              continue;
            }
            if (!rNames.containsKey(bn) && !uploadBlob.contains(bn)) uploadBlob.add(bn);
          } else if (!rNames.containsKey(bn)) {
            // Inhalt weder hier noch auf dem Server: Meta nicht hochladen (würde dort ein Dokument ohne Inhalt erzeugen)
            res.errors.add('$n: Inhalt fehlt');
            continue;
          }
          uploadMeta.add(n);
        } on Object catch (e) {
          res.errors.add('$n: $e');
        }
      }
      final all = mode == AblageSyncMode.restoreOnly ? <String>[] : [...uploadBlob, ...uploadMeta];
      final upTotal = all.fold<int>(0, (a, n) => a + (lNames[n] ?? 0));
      var upDone = 0;
      for (var i = 0; i < all.length; i++) {
        if (stop()) {
          res.cancelled = true;
          return res;
        }
        final n = all[i];
        if (AblageStore.isMetaName(n) && skipBlob.contains(metaBlob[n])) continue;
        onStatus?.call('Lade hoch (${i + 1} von ${all.length}) …');
        try {
          final base = upDone;
          await remote.upload(n, lNames[n]!, (o, l) => _local.read(n, o, l), cancelled: cancelled, onProgress: (d, t) => onProgress?.call(base + d, upTotal));
          rNames[n] = lNames[n]!;
          upDone += lNames[n]!;
          onProgress?.call(upDone, upTotal);
          res.uploaded++;
        } on NetBlockedException {
          rethrow;
        } on Object catch (e) {
          res.errors.add('$n: $e');
          if (n.endsWith('.fab')) {
            // Ohne Inhalt keine zugehörige Meta hochladen
            skipBlob.add(n);
          }
        }
      }

      // 3. Herunterladen: Dateien, die der Server hat und wir nicht. Inhalte (falls gewünscht) vor Metas.
      final remoteOnly = [for (final n in rNames.keys) if (!lNames.containsKey(n) && !gone.contains(n) && AblageStore.isAblageName(n)) n];
      final dl = <String>[
        if (mode != AblageSyncMode.backupOnly && keepAllLocal) ...remoteOnly.where(AblageStore.isContentName),
        if (mode != AblageSyncMode.backupOnly) ...remoteOnly.where(AblageStore.isMetaName),
      ];
      final failedIds = <String>{};
      final dlTotal = dl.fold<int>(0, (a, n) => a + rNames[n]!);
      var dlDone = 0;
      for (var i = 0; i < dl.length; i++) {
        if (stop()) {
          res.cancelled = true;
          return res;
        }
        final n = dl[i];
        if (AblageStore.isMetaName(n) && failedIds.contains(n.substring(0, 32))) continue;
        onStatus?.call('Lade herunter (${i + 1} von ${dl.length}) …');
        try {
          final base = dlDone;
          await _download(n, rNames[n]!, cancelled: cancelled, onProgress: (d, t) => onProgress?.call(base + d, dlTotal));
          lNames[n] = rNames[n]!;
          dlDone += rNames[n]!;
          onProgress?.call(dlDone, dlTotal);
          res.downloaded++;
        } on NetBlockedException {
          rethrow;
        } on Object catch (e) {
          res.errors.add('$n: $e');
          failedIds.add(n.substring(0, 32));
        }
      }

      // 4. Lokal löschen, was auf dem Server endgültig entfernt wurde.
      for (final n in gone) {
        await _local.delete(n);
        res.removedLocal++;
      }

      // 5. Papierkorb: abgelaufene Einträge endgültig löschen (lokal und auf dem Server).
      if (mode != AblageSyncMode.twoWay) return res;
      onStatus?.call('Räume den Papierkorb auf …');
      final scan = await store.scan(cloudOnlyOk: !keepAllLocal);
      final purged = await store.purgeExpired(scan, days: trashDays);
      for (final n in purged) {
        try {
          await remote.delete(n);
          rNames.remove(n);
          res.purgedRemote++;
        } on NetBlockedException {
          rethrow;
        } on Object catch (e) {
          res.errors.add('$n: $e');
        }
      }

      // 6. Merken, was der Server jetzt hat.
      await state.save({...rNames.keys});
      return res;
    } on NetBlockedException catch (e) {
      res.waiting = e.message;
      return res;
    } on Object catch (e) {
      res.errors.add('$e');
      return res;
    }
  }

  /// Löscht frühere Fassungen (Inhaltsdateien) auf dem Server und hier. Zuerst der Server: Fehlt die Datei nur hier,
  /// würde der nächste Abgleich sie neu laden. Schlägt das Löschen auf dem Server fehl, bleibt die lokale Datei.
  /// Andere Geräte entfernen die Datei beim nächsten Abgleich selbst (sie kennt der Server nicht mehr).
  Future<({int removed, List<String> errors})> removeOldVersions(List<String> files, {bool Function()? cancelled}) async {
    final errors = <String>[];
    var removed = 0;
    await remote.ensure();
    final rNames = {for (final f in await remote.list()) f.name};
    final seen = await state.load();
    try {
      for (final n in files) {
        if (cancelled?.call() ?? false) break;
        if (!AblageStore.isContentName(n)) continue;
        try {
          if (rNames.contains(n)) {
            await remote.delete(n);
            rNames.remove(n);
          }
          seen.remove(n);
          await _local.delete(n);
          removed++;
        } on NetBlockedException {
          rethrow;
        } on Object catch (e) {
          errors.add('$n: $e');
        }
      }
    } finally {
      await state.save(seen);
    }
    return (removed: removed, errors: errors);
  }

  /// Lädt eine Datei unter „.part“, prüft sie vollständig und benennt sie erst dann um.
  /// Eine angefangene Datei wird fortgesetzt; eine falsche oder nicht prüfbare wird verworfen.
  Future<void> _download(String name, int size, {bool Function()? cancelled, void Function(int, int)? onProgress}) async {
    final part = '$name.part';
    var have = 0;
    final existing = (await _local.list()).where((f) => f.name == part).firstOrNull;
    var exists = existing != null;
    if (exists) {
      if (existing!.size > size) {
        await _local.delete(part);
        exists = false;
      } else {
        have = existing.size;
      }
    }
    if (!exists) {
      final first = await remote.read(name, 0, size < _step ? size : _step);
      await _local.create(part, first);
      have = first.length;
      onProgress?.call(have, size);
    }
    while (have < size) {
      if (cancelled?.call() ?? false) throw const AblageException('Abgebrochen.');
      final piece = await remote.read(name, have, size - have < _step ? size - have : _step);
      if (piece.isEmpty) throw const AblageException('Server lieferte weniger als erwartet.');
      await _local.append(part, piece);
      have += piece.length;
      onProgress?.call(have, size);
    }
    try {
      if (await _local.size(part) != size) throw const FormatException('Heruntergeladene Datei hat die falsche Größe.');
      await _verifyPart(part, name);
    } on Object {
      await _local.delete(part);
      rethrow;
    }
    await _local.rename(part, name);
  }

  /// Lädt den Inhalt eines einzelnen Dokuments vom Server („Nur bei Bedarf laden“), geprüft und unter seinem Namen.
  /// Ist er schon da, passiert nichts.
  Future<void> fetchContent(AblageDoc doc, {bool Function()? cancelled, void Function(int done, int total)? onProgress}) async {
    final name = '${doc.blob}.fab';
    if ((await _local.list()).any((f) => f.name == name)) return;
    await remote.ensure();
    final list = await remote.list();
    final hit = list.where((f) => f.name == name).firstOrNull;
    if (hit == null) throw const AblageException('Der Inhalt liegt nicht auf dem Server.');
    await _download(name, hit.size, cancelled: cancelled, onProgress: onProgress);
  }

  Future<void> _verifyPart(String part, String finalName) async {
    // Prüfen unter dem .part-Namen: Kopf, jeder Block, ID im Kopf gleich ID im Dateinamen
    final id = finalName.substring(0, 32);
    final total = await _local.size(part);
    final h = await _local.read(part, 0, AblageCrypto.headerLength);
    final p = AblageCrypto.parseHeader(h);
    if (hex(p.blobId) != id) throw const FormatException('Heruntergeladene Datei gehört zu einer anderen ID.');
    final isMeta = AblageStore.isMetaName(finalName);
    if (p.kind != (isMeta ? AblageCrypto.kindMeta : AblageCrypto.kindContent)) throw const FormatException('Falsche Art von Ablage-Datei.');
    final n = AblageCrypto.blockCount(total, block: p.block);
    final per = p.block + AblageCrypto.macLength;
    for (var i = 0; i < n; i++) {
      final from = AblageCrypto.headerLength + i * per;
      final len = i == n - 1 ? total - from : per;
      final sealed = await _local.read(part, from, len);
      if (sealed.length != len) throw const FormatException('Datei abgeschnitten.');
      await (store.useIsolate ? AblageCrypto.openBlock(store.key, h, i, i == n - 1, sealed) : AblageCrypto.openBlockWithKey(store.key, h, i, i == n - 1, sealed));
    }
  }
}
