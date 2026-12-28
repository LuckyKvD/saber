import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:logging/logging.dart';
import 'package:saber/data/file_manager/file_manager.dart';
import 'package:saber/data/move/move_repo.dart';
import 'package:saber/data/move/move_service.dart';
import 'package:saber/data/nextcloud/saber_syncer.dart';
import 'package:saber/data/pdf_library/pdf_state_sync.dart';
import 'package:saber/data/prefs.dart';

/// Austauschdateien des Verbrauchs: `/_Verbrauch/verbrauch.<Gerät>.json`, je Gerät eine.
class FileUsageExchange implements MoveExchange {
  static const dirName = '_Verbrauch';
  static final _name = RegExp(r'^verbrauch\.([A-Za-z0-9]+)\.json$');

  static String pathFor(String device) => '/$dirName/verbrauch.$device.json';

  @override
  Future<Map<String, String?>> readAll() async {
    final dir = Directory('${FileManager.documentsDirectory}/$dirName');
    if (!dir.existsSync()) return {};
    final out = <String, String?>{};
    for (final f in dir.listSync().whereType<File>()) {
      final m = _name.firstMatch(f.path.split(Platform.pathSeparator).last);
      if (m == null) continue;
      try {
        final bytes = await FileManager.readFile(pathFor(m.group(1)!));
        out[m.group(1)!] = bytes == null ? null : utf8.decode(bytes);
      } on Object {
        out[m.group(1)!] = null;
      }
    }
    return out;
  }

  @override
  Future<void> write(String device, String text) => FileManager.writeFile(pathFor(device), utf8.encode(text), awaitWrite: true);
}

/// Bindet die Verbrauchsdaten an die App.
abstract class UsageService {
  static final _log = Logger('Verbrauch');

  static MoveRepo? _repo;
  static MoveRepo get repo => _repo ??= MoveRepo(
    store: FileMoveStore(name: 'usage_state.fdl'),
    exchange: FileUsageExchange(),
    device: () => PdfStateSync.deviceId,
    what: 'Die Verbrauchsdaten sind',
  );

  /// Nur für Tests.
  @visibleForTesting
  static set repo(MoveRepo? r) => _repo = r;

  static Timer? _timer;
  static var _started = false;
  static DateTime? _lastFetch;

  static void start() {
    if (_started) return;
    _started = true;
    repo.onLocalChange = schedule;
    // Der Hintergrundlauf nimmt Meldungen zurück, die anderswo erledigt wurden.
    repo.onPublished = () async => stows.moveActive.value = true;
    FileManager.fileWriteStream.stream.listen((op) {
      if (op.filePath.startsWith('/${FileUsageExchange.dirName}/') && op.filePath.endsWith('.json')) schedule();
    });
    WidgetsBinding.instance.addObserver(_UsageLifecycle());
    schedule(delay: const Duration(seconds: 10));
  }

  static void schedule({Duration delay = const Duration(seconds: 4)}) {
    _timer?.cancel();
    _timer = Timer(delay, () => unawaited(repo.sync()));
  }

  /// Dateien der anderen Geräte holen und zusammenführen.
  static Future<void> syncNow() async {
    if (stows.loggedIn) syncer.downloader.refresh();
    await repo.sync();
  }

  static void _resumed() {
    final now = DateTime.now();
    if (stows.loggedIn && !repo.state.isEmpty && (_lastFetch == null || now.difference(_lastFetch!) > const Duration(minutes: 5))) {
      _lastFetch = now;
      unawaited(syncNow().catchError((Object e) => _log.warning('Abgleich fehlgeschlagen')));
    } else {
      schedule();
    }
  }
}

class _UsageLifecycle extends WidgetsBindingObserver {
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) UsageService._resumed();
    if (state == AppLifecycleState.paused && !UsageService.repo.state.isEmpty) unawaited(UsageService.repo.sync());
  }
}

/// Teil des Hintergrundlaufs: Stände der anderen Geräte holen und zusammenführen.
Future<void> runUsageBackground() async {
  final repo = UsageService.repo;
  try {
    for (final device in (await repo.exchange.readAll()).keys) {
      if (device != PdfStateSync.deviceId) await SaberSyncInterface.pullFile(FileUsageExchange.pathFor(device));
    }
    await repo.sync();
  } on Object {
    UsageService._log.fine('Verbrauch im Hintergrund nicht abgeglichen');
  }
}
