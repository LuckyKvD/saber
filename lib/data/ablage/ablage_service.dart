import 'dart:async';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart' show MethodChannel;
import 'package:path_provider/path_provider.dart';
import 'package:pdfrx/pdfrx.dart';
import 'package:saber/data/editor_activity.dart';
import 'package:saber/data/ablage/ablage_backend.dart';
import 'package:saber/data/ablage/ablage_browse.dart';
import 'package:saber/data/ablage/ablage_crypto.dart';
import 'package:saber/data/ablage/ablage_feder.dart';
import 'package:saber/data/ablage/ablage_remote.dart';
import 'package:saber/data/ablage/ablage_search.dart';
import 'package:saber/data/search/index_location.dart';
import 'package:saber/data/ablage/ablage_store.dart';
import 'package:saber/data/ablage/ablage_sync.dart';
import 'package:saber/data/ablage/ablage_target.dart';
import 'package:saber/data/crypto/feder_session.dart';
import 'package:saber/data/net/net_blocked.dart';
import 'package:saber/data/net/net_policy.dart';
import 'package:saber/data/prefs.dart';
import 'package:saber/data/tasks/nextcloud_dav.dart';

/// Verbindet Einstellungen und Schlüssel mit der Ablage.
abstract class AblageService {
  const AblageService._();

  static bool get unlocked => FederSession.isUnlocked;

  static bool get hasLocation => stows.ablageTree.value.isNotEmpty;

  /// Name dieses Geräts. Ohne eigene Eingabe wird einmal ein Zufallsname erzeugt und gespeichert,
  /// damit zwei Geräte nie denselben Namen bekommen (Konflikt-Kopien bleiben unterscheidbar).
  static String get deviceName {
    final n = stows.ablageDevice.value.trim();
    if (n.isNotEmpty) return n;
    final fresh = suggestName();
    stows.ablageDevice.value = fresh;
    return fresh;
  }

  /// Öffnet die Ablage; wirft [AblageException], wenn kein Ordner gewählt ist oder Feder gesperrt ist.
  static Future<AblageStore> open() async {
    if (!unlocked) throw const AblageException('Feder ist nicht entsperrt (Verschlüsselung nicht aktiv).');
    if (!hasLocation) throw const AblageException('Es ist noch kein Speicherort gewählt.');
    final key = await AblageCrypto.deriveKey(FederSession.masterKey);
    final dir = await getApplicationSupportDirectory();
    return AblageStore(SafBackend(stows.ablageTree.value), Uint8List.fromList(key), device: deviceName, indexFile: File('${dir.path}/ablage_index.fai'));
  }

  // ---- Lokale Sicherungsziele ------------------------------------------------------------------

  static List<AblageTarget> targets() => AblageTarget.parseList(stows.ablageTargets.value);

  static void saveTargets(List<AblageTarget> l) => stows.ablageTargets.value = AblageTarget.encodeList(l);

  static void updateTarget(AblageTarget t) => saveTargets([for (final o in targets()) o.id == t.id ? t : o]);

  /// Sichert die Ablage auf das Ziel ([restore] false) oder holt sie von dort zurück ([restore] true, nur verschlüsselte Ziele).
  /// Läuft nie gleichzeitig mit dem Nextcloud-Abgleich. Löscht nichts.
  static Future<TargetReport> runTarget(
    AblageTarget t, {
    bool restore = false,
    void Function(String text)? onStatus,
    void Function(int done, int total)? onProgress,
    bool Function()? cancelled,
  }) async {
    if (t.tree == stows.ablageTree.value) throw const AblageException('Das Ziel darf nicht der Ablage-Ordner selbst sein.');
    if (restore && !t.encrypted) throw const AblageException('Aus einem Klartext-Ziel liest du mit „Ordner importieren“ zurück.');
    if (!await _acquire()) throw const AblageException('Es läuft gerade ein Abgleich. Bitte kurz warten.');
    running.value = true;
    try {
      final store = await open();
      final TargetReport r;
      if (t.encrypted) {
        final be = SafBackend(t.tree, sub: AblageTarget.encryptedSub);
        r = restore
            ? await AblageTargets.restoreEncrypted(store, be, onStatus: onStatus, onProgress: onProgress, cancelled: cancelled)
            : await AblageTargets.backupEncrypted(store, be, onStatus: onStatus, onProgress: onProgress, cancelled: cancelled);
      } else {
        onStatus?.call('Lese die Ablage …');
        final scan = await store.scan(cloudOnlyOk: !stows.ablageKeepLocal.value);
        final root = AblageTarget.plainSub;
        r = await AblageTargets.backupPlain(
          store,
          scan,
          (folder) => SafBackend(t.tree, sub: folder.isEmpty ? root : '$root/$folder'),
          onStatus: onStatus,
          onProgress: onProgress,
          cancelled: cancelled,
        );
      }
      try {
        final sc = await store.scan(cloudOnlyOk: true);
        r.trashed = sc.trashed.where((d) => !AblageBrowse.isMarker(d)).length;
      } on Object {
        // Hinweis ist nur eine Zugabe
      }
      updateTarget(t.copyWith(lastRun: DateTime.now().millisecondsSinceEpoch, lastText: r.summary(restore ? 'zurückgeholt' : 'gesichert')));
      return r;
    } finally {
      running.value = false;
      await _release();
    }
  }

  // ---- Abgleich --------------------------------------------------------------------------------

  static const jobId = 'ablage-sync';
  static final running = ValueNotifier<bool>(false);
  static final status = ValueNotifier<String>('');
  static final progress = ValueNotifier<(int, int)?>(null);
  static bool _cancel = false;
  static bool _allowOnceNext = false;

  /// Das ausstehende Ergebnis eines gestoppten Abgleichs (z. B. „bitte bestätigen“).
  static AblageSyncResult? lastResult;

  static void cancel() => _cancel = true;

  static File? _lockFile;
  static DateTime _touched = DateTime.fromMillisecondsSinceEpoch(0);

  /// Sperre über alle Isolate (Vordergrund und Hintergrund-Job): nur ein Abgleich zur Zeit.
  /// Sie veraltet nach 5 Minuten ohne Lebenszeichen (beendete App); ein laufender Abgleich erneuert sie.
  static Future<bool> _acquire() async {
    final d = await getApplicationSupportDirectory();
    final f = File('${d.path}/ablage_sync.lock');
    if (f.existsSync() && DateTime.now().difference(f.lastModifiedSync()) < const Duration(minutes: 5)) return false;
    await f.writeAsString('${DateTime.now().millisecondsSinceEpoch}');
    _lockFile = f;
    _touched = DateTime.now();
    return true;
  }

  static void _heartbeat() {
    final f = _lockFile;
    if (f == null || DateTime.now().difference(_touched) < const Duration(seconds: 30)) return;
    _touched = DateTime.now();
    try {
      f.setLastModifiedSync(DateTime.now());
    } on Object {
      // egal
    }
  }

  static Future<void> _release() async {
    try {
      await _lockFile?.delete();
    } on Object {
      // egal
    }
    _lockFile = null;
  }

  static Future<File> _stateFile() async {
    final d = await getApplicationSupportDirectory();
    return File('${d.path}/ablage_sync_seen.json');
  }

  static Future<AblageSyncResult?> syncNow({bool confirmDeletes = false, bool background = false}) async {
    if (running.value) return null;
    if (!unlocked || !hasLocation) return null;
    if (!await _acquire()) return null;
    running.value = true;
    _cancel = false;
    NetPolicy.activeJob = _allowOnceNext ? jobId : null;
    _allowOnceNext = false;
    AblageSyncResult? res;
    var service = false;
    try {
      if (!background) {
        final why = await NetPolicy.gate('Der Ablage-Abgleich', jobId: NetPolicy.activeJob);
        if (why != null) {
          _wait(why);
          return null;
        }
      }
      final store = await open();
      final sync = AblageSync(
        store: store,
        remote: NcRemote(),
        state: FileSyncState(await _stateFile()),
        keepAllLocal: stows.ablageKeepLocal.value,
        trashDays: stows.ablageTrashDays.value,
      );
      res = await sync.run(
        confirmDeletes: confirmDeletes,
        cancelled: () => _cancel,
        onStatus: (t) {
          _heartbeat();
          status.value = t;
          // Der Vordergrunddienst startet erst, wenn wirklich übertragen wird (kein Aufblitzen bei leeren Läufen).
          if (!service && t.startsWith('Lade ')) {
            service = true;
            PlatformServiceBridge.start('Ablage wird abgeglichen').catchError((Object _) {});
          }
        },
        onProgress: (d, t) {
          _heartbeat();
          progress.value = (d, t);
        },
      );
      lastResult = res;
      stows.ablageLastSync.value = DateTime.now().millisecondsSinceEpoch;
      stows.ablageLastSyncText.value = res.summary();
      stows.ablageLastErrors.value = res.errors.take(50).join('\n');
      if (res.waiting != null) {
        _wait(res.waiting!);
      } else {
        NetJobs.remove(jobId);
      }
      return res;
    } on NetBlockedException catch (e) {
      _wait(e.message);
      return null;
    } finally {
      if (service) {
        try {
          await PlatformServiceBridge.stop();
        } on Object {
          // egal
        }
      }
      await _release();
      NetPolicy.activeJob = null;
      progress.value = null;
      status.value = '';
      running.value = false;
    }
  }

  static AblageSearchIndex? _searchIdx;
  static Uint8List? _searchKey;

  static String? _searchDir;

  /// Der lokale, verschlüsselte Suchindex (eine Instanz je Schlüssel und Ordner).
  static Future<AblageSearchIndex> searchIndex(AblageStore store) async {
    final k = _searchKey;
    final dir = await IndexLocation.dir();
    if (_searchIdx == null || k == null || !listEquals(k, store.key) || _searchDir != dir.path) {
      _searchKey = Uint8List.fromList(store.key);
      _searchDir = dir.path;
      _searchIdx = AblageSearchIndex(File('${dir.path}/ablage_search.fai'), store.key);
    }
    return _searchIdx!;
  }

  /// Text aus einer PDF (nur eingebetteter Text; gescannte Seiten ohne Textebene liefern nichts).
  static Future<String> pdfText(Uint8List bytes) async {
    final doc = await PdfDocument.openData(bytes);
    try {
      final b = StringBuffer();
      for (final page in doc.pages) {
        final t = await page.loadText();
        final s = t?.fullText.trim() ?? '';
        if (s.isNotEmpty) b.writeln(s);
        if (b.length > AblageTextExtractor.maxChars) break;
      }
      return b.toString();
    } finally {
      await doc.dispose();
    }
  }

  /// Liest neue und geänderte Dokumente in den Suchindex (nur lokal, ohne Netz).
  static Future<AblageIndexReport> updateSearchIndex(AblageStore store, AblageScan scan, {void Function(int done, int total)? onProgress, bool Function()? cancelled}) async {
    final idx = await searchIndex(store);
    return idx.update(store, scan, pdf: pdfText, onProgress: onProgress, cancelled: cancelled);
  }

  /// Alte Fassungen, die zum Aufräumen anstehen (nur lokal gelesen, ohne Netz).
  static Future<List<AblageOldVersion>> oldVersions() async {
    final store = await open();
    final scan = await store.scan(cloudOnlyOk: !stows.ablageKeepLocal.value);
    return store.oldVersions(scan);
  }

  /// Löscht die gegebenen alten Fassungen endgültig, auf dem Server und hier. Gibt einen Text für die Anzeige zurück.
  /// Nur nach ausdrücklicher Bestätigung aufrufen. Ohne erreichbaren Server wird nichts gelöscht, sobald schon einmal
  /// abgeglichen wurde (sonst lüde der nächste Abgleich die Dateien wieder herunter).
  static Future<String> cleanOldVersions(List<AblageOldVersion> items) async {
    if (!unlocked || !hasLocation) return 'Die Ablage ist nicht eingerichtet.';
    if (running.value || !await _acquire()) return 'Ein Abgleich läuft gerade. Bitte in einer Minute noch einmal versuchen.';
    running.value = true;
    try {
      final store = await open();
      final state = FileSyncState(await _stateFile());
      final files = [for (final i in items) i.file];
      if (NextcloudDav.notReadyReason() != null) {
        if ((await state.load()).isNotEmpty) {
          return 'Der Server ist gerade nicht erreichbar. Gelöscht wurde nichts (sonst kämen die Dateien beim nächsten Abgleich zurück).';
        }
        var n = 0;
        for (final f in files) {
          await store.backend.delete(f);
          n++;
        }
        return '$n alte Fassungen gelöscht.';
      }
      final why = await NetPolicy.gate('Das Aufräumen alter Fassungen');
      if (why != null) return 'Gelöscht wurde nichts: $why';
      final sync = AblageSync(store: store, remote: NcRemote(), state: state, keepAllLocal: stows.ablageKeepLocal.value, trashDays: stows.ablageTrashDays.value);
      final r = await sync.removeOldVersions(files, cancelled: () => _cancel);
      return '${r.removed} alte Fassungen gelöscht${r.errors.isEmpty ? '.' : ', ${r.errors.length} Fehler: ${r.errors.first}'}';
    } on NetBlockedException catch (e) {
      return 'Gelöscht wurde nichts: ${e.message}';
    } on Object catch (e) {
      return 'Aufräumen abgebrochen: $e';
    } finally {
      await _release();
      running.value = false;
    }
  }

  /// Lädt den Inhalt eines Dokuments, der nur auf dem Server liegt („Nur bei Bedarf laden“). Hält sich an die Netzregeln
  /// (wird sonst als wartender Auftrag mit „Einmal jetzt erlauben“ angeboten) und läuft nie gleichzeitig mit einem Abgleich.
  static Future<void> fetchContent(AblageDoc doc, {void Function(int done, int total)? onProgress, bool Function()? cancelled}) async {
    if (!unlocked || !hasLocation) throw const AblageException('Die Ablage ist nicht eingerichtet.');
    await NetPolicy.require('Das Laden von „${doc.name}“', bytes: doc.size);
    if (running.value || !await _acquire()) {
      throw const AblageException('Ein Abgleich läuft gerade. Bitte in einer Minute noch einmal öffnen.');
    }
    try {
      final store = await open();
      final sync = AblageSync(
        store: store,
        remote: NcRemote(),
        state: FileSyncState(await _stateFile()),
        keepAllLocal: stows.ablageKeepLocal.value,
        trashDays: stows.ablageTrashDays.value,
      );
      await sync.fetchContent(doc, onProgress: (d, t) {
        _heartbeat();
        onProgress?.call(d, t);
      }, cancelled: cancelled);
    } finally {
      await _release();
    }
  }

  /// Ordner für entschlüsselte Zwischendateien beim Öffnen (privat, wird regelmäßig geleert).
  static Future<Directory> openCache() async {
    final d = await getTemporaryDirectory();
    return Directory('${d.path}/ablage_open')..createSync(recursive: true);
  }

  static AblageEdits? _edits;

  /// Merkzettel der laufenden Bearbeitungen von Ablage-Dokumenten in Feder.
  static Future<AblageEdits> edits() async {
    final d = await getApplicationSupportDirectory();
    return _edits ??= AblageEdits(File('${d.path}/ablage_edits.json'));
  }

  static void _wait(String text) {
    final d = NetPolicy.darfJetztUebertragen(bytes: null, background: false);
    stows.ablageLastSyncText.value = 'wartet: $text';
    NetJobs.add(
      NetJob(
        id: jobId,
        title: 'Ablage-Abgleich',
        wait: d.wait,
        retry: () async {
          _allowOnceNext = NetPolicy.isAllowedOnce(jobId);
          await syncNow();
          NetPolicy.finished(jobId);
        },
      ),
    );
  }

  /// Zufälliger Gerätename für die Anzeige (nur als Vorschlag).
  static String suggestName() => 'Gerät-${Random().nextInt(0xffff).toRadixString(16).padLeft(4, '0')}';
}

/// Start und Stopp des Vordergrunddienstes (Android).
abstract class PlatformServiceBridge {
  const PlatformServiceBridge._();

  // Der Ablage-Kanal verlangt bei jedem Aufruf eine Ordneradresse (auch wenn sie hier unbenutzt bleibt).
  static Future<void> start(String text) async {
    await SafBackend.invoke('ablSvcStart', {'uri': stows.ablageTree.value, 'text': text});
  }

  static Future<void> stop() async {
    await SafBackend.invoke('ablSvcStop', {'uri': stows.ablageTree.value});
  }
}

/// Automatischer Abgleich: nach dem Start, bei Rückkehr in die App, nach eigenen Änderungen und alle 5 Minuten,
/// solange die App läuft. Hält sich an die Netz-Prüfstelle (Hintergrund-Regeln), fragt nie nach und zeigt keine Fehlerfenster.
abstract class AblageAuto {
  const AblageAuto._();

  static Timer? _timer;
  static Timer? _soon;
  static DateTime? _last;
  static const gap = Duration(minutes: 4);

  static void start() {
    _timer ??= Timer.periodic(const Duration(minutes: 5), (_) => unawaited(tick()));
    Timer(const Duration(seconds: 20), () => unawaited(tick()));
  }

  /// Nach einer eigenen Änderung (Import, Umbenennen, Löschen …): bald abgleichen, mehrere Änderungen zusammen.
  static void requestSoon() {
    if (!stows.ablageSync.value) return;
    _soon?.cancel();
    _soon = Timer(const Duration(seconds: 20), () => unawaited(tick(force: true)));
  }

  static Future<void> tick({bool force = false}) async {
    try {
      if (!force && EditorActivity.writing) return;
      if (!stows.ablageSync.value || !AblageService.unlocked || !AblageService.hasLocation || AblageService.running.value) return;
      final now = DateTime.now();
      if (!force && _last != null && now.difference(_last!) < gap) return;
      if (!await NetPolicy.backgroundOk()) return;
      _last = now;
      await AblageService.syncNow(background: true);
    } on Object {
      // automatisch und leise: Fehler stehen im Abgleich-Abschnitt
    }
  }
}

/// Ablage-Abgleich im Hintergrund (WorkManager, mindestens alle 15 Minuten, nur wenn der Schalter an ist).
Future<bool> runAblageBackground() async {
  await Future.wait([
    stows.ablageSync.waitUntilRead(),
    stows.ablageTree.waitUntilRead(),
    stows.ablageKeepLocal.waitUntilRead(),
    stows.ablageTrashDays.waitUntilRead(),
    stows.ablageDevice.waitUntilRead(),
    stows.ablageTreeName.waitUntilRead(),
    stows.key.waitUntilRead(),
    NextcloudDav.waitReady(),
  ]);
  if (!stows.ablageSync.value || !AblageService.hasLocation || !AblageService.unlocked) return true;
  // Im Hintergrund-Motor gibt es nur den Zusatzkanal der Ablage.
  const ch = MethodChannel('de.luckykvd.feder/ablagebg');
  SafBackend.invoke = (m, a) => ch.invokeMethod<Object?>(m, a);
  // Ein Hintergrundlauf darf etwa 10 Minuten dauern; Feder hört vorher sauber auf und macht beim nächsten Mal weiter.
  final stop = Timer(const Duration(minutes: 8), AblageService.cancel);
  try {
    await AblageService.syncNow(background: true);
  } finally {
    stop.cancel();
  }
  return true;
}
