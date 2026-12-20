import 'dart:async';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';
import 'package:saber/data/ablage/ablage_backend.dart';
import 'package:saber/data/ablage/ablage_crypto.dart';
import 'package:saber/data/ablage/ablage_remote.dart';
import 'package:saber/data/ablage/ablage_store.dart';
import 'package:saber/data/ablage/ablage_sync.dart';
import 'package:saber/data/crypto/feder_session.dart';
import 'package:saber/data/net/net_blocked.dart';
import 'package:saber/data/net/net_policy.dart';
import 'package:saber/data/prefs.dart';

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
    return AblageStore(SafBackend(stows.ablageTree.value), Uint8List.fromList(key), device: deviceName);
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

  static Future<File> _stateFile() async {
    final d = await getApplicationSupportDirectory();
    return File('${d.path}/ablage_sync_seen.json');
  }

  static Future<AblageSyncResult?> syncNow({bool confirmDeletes = false, bool background = false}) async {
    if (running.value) return null;
    if (!unlocked || !hasLocation) return null;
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
          status.value = t;
          // Der Vordergrunddienst startet erst, wenn wirklich übertragen wird (kein Aufblitzen bei leeren Läufen).
          if (!service && t.startsWith('Lade ')) {
            service = true;
            PlatformServiceBridge.start('Ablage wird abgeglichen').catchError((Object _) {});
          }
        },
        onProgress: (d, t) => progress.value = (d, t),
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
      NetPolicy.activeJob = null;
      progress.value = null;
      status.value = '';
      running.value = false;
    }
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

  static Future<void> start(String text) async {
    await SafBackend.invoke('ablSvcStart', {'text': text});
  }

  static Future<void> stop() async {
    await SafBackend.invoke('ablSvcStop', const {});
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
