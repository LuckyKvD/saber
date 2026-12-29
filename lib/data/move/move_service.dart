import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:logging/logging.dart';
import 'package:path_provider/path_provider.dart';
import 'package:saber/data/crypto/local_crypto.dart';
import 'package:saber/data/day_log.dart';
import 'package:saber/data/move/mood_notice.dart';
import 'package:saber/data/move/health_folders.dart';
import 'package:saber/data/file_manager/file_manager.dart';
import 'package:saber/data/move/health_archive.dart';
import 'package:saber/data/move/health_coach.dart';
import 'package:saber/data/move/health_findings.dart';
import 'package:saber/data/move/medication.dart';
import 'package:saber/data/move/move_health.dart';
import 'package:saber/data/move/health_person.dart';
import 'package:saber/data/move/health_goals.dart';
import 'package:saber/data/move/move_health_service.dart';
import 'package:saber/data/move/move_repo.dart';
import 'package:saber/data/nextcloud/saber_syncer.dart';
import 'package:saber/data/pdf_library/pdf_state_sync.dart';
import 'package:saber/data/prefs.dart';
import 'package:saber/data/usage/usage_service.dart';

/// Eigener Stand im App-Ordner: verschlüsselt, sobald die Feder-Verschlüsselung aktiv ist, und in einem Zug ersetzt.
class FileMoveStore implements MoveStore {
  FileMoveStore({this.directory, this.name = 'move_state.fdl'});

  final Directory? directory;
  final String name;

  Future<File> _file() async => File('${(directory ?? await getApplicationSupportDirectory()).path}/$name');

  @override
  Future<String?> load() async {
    final f = await _file();
    if (!await f.exists()) return null;
    var bytes = await f.readAsBytes();
    if (LocalCrypto.isEncrypted(bytes)) {
      await LocalCrypto.ensureReady();
      if (!LocalCrypto.isActive) throw const FileSystemException('gesperrt');
      bytes = await LocalCrypto.decrypt(bytes);
    }
    return utf8.decode(bytes);
  }

  @override
  Future<void> save(String text) async {
    final f = await _file();
    await f.parent.create(recursive: true);
    var bytes = utf8.encode(text);
    await LocalCrypto.ensureReady();
    if (LocalCrypto.isActive) bytes = await LocalCrypto.encrypt(bytes);
    final tmp = File('${f.path}.tmp');
    await tmp.writeAsBytes(bytes, flush: true);
    await tmp.rename(f.path);
  }
}

/// Austauschdateien im Notizordner; sie laufen durch den normalen, verschlüsselten Feder-Sync.
class FileMoveExchange implements MoveExchange {
  static const dirName = '_Bewegung';
  static final _name = RegExp(r'^bewegung\.([A-Za-z0-9]+)\.json$');

  static String pathFor(String device) => '/$dirName/bewegung.$device.json';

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

/// Bindet die Bewegungsdaten an die App: Abgleich beim Öffnen und Verlassen, nach Änderungen und im Hintergrund.
abstract class MoveService {
  static final _log = Logger('Bewegung');

  static MoveRepo? _repo;
  static MoveRepo get repo => _repo ??= MoveRepo(store: FileMoveStore(), exchange: FileMoveExchange(), device: () => PdfStateSync.deviceId);

  /// Nur für Tests.
  @visibleForTesting
  static set repo(MoveRepo? r) => _repo = r;

  static Timer? _timer;
  static var _started = false;

  /// Läuft der Dienst (in Tests nicht)? Vorher werden keine Dateien angefasst.
  static bool get started => _started;
  static DateTime? _lastFetch;
  static DateTime? _lastUpload;

  static void start() {
    if (_started) return;
    _started = true;
    _hook(repo);
    HealthFindings.context = () async {
      await repo.load();
      final now = DateTime.now();
      return [...HealthPerson.of(repo.state).lines(now, healthWeight(MoveHealth(repo.state), now)), ...Medication.lines(Medication.of(repo.state))];
    };
    FileManager.fileWriteStream.stream.listen((op) {
      if (op.filePath.startsWith('/${FileMoveExchange.dirName}/')) schedule();
    });
    syncer.uploader.transferStream.listen((file) {
      if (_isOwn(file.relativeLocalPath)) _uploaded();
    });
    WidgetsBinding.instance.addObserver(_Lifecycle());
    schedule(delay: const Duration(seconds: 8));
    // Beim Kaltstart kommt kein „zurück in der App“: die Tageswerte einmal von sich aus lesen.
    Timer(const Duration(seconds: 12), () => unawaited(_read()));
    Timer(const Duration(seconds: 20), () => unawaited(_folders()));
    // Solange Feder läuft, auch ohne Öffnen regelmäßig nachsehen.
    Timer.periodic(const Duration(hours: 3), (_) => unawaited(_folders()));
  }

  static Future<void> _read() async {
    await MoveHealthService.refresh(repo);
    await DayLogs.capture();
    // Erst lesen, dann der Abgleich der anderen Geräte, dann höchstens einmal je Woche das Resümee.
    Timer(const Duration(seconds: 30), () => unawaited(HealthCoach.maybeWeekly(repo, DateTime.now())));
    Timer(const Duration(seconds: 45), () => unawaited(HealthArchive.auto(repo, DateTime.now())));
  }

  static void _hook(MoveRepo r) {
    r.onLocalChange = schedule;
    r.onPublished = () async {
      stows.movePending.value = true;
      stows.moveActive.value = true;
    };
  }

  static bool _isOwn(String path) => path.replaceAll('\\', '/').endsWith(FileMoveExchange.pathFor(PdfStateSync.deviceId));

  static void _uploaded() {
    stows.movePending.value = false;
    stows.moveLastSync.value = DateTime.now().millisecondsSinceEpoch;
  }

  static void schedule({Duration delay = const Duration(seconds: 4)}) {
    _timer?.cancel();
    _timer = Timer(delay, () => unawaited(repo.sync()));
  }

  /// Knopf „Jetzt abgleichen“: Dateien der anderen holen, eigene veröffentlichen und hochladen.
  static Future<void> syncNow() async {
    if (stows.loggedIn) syncer.downloader.refresh();
    await repo.sync();
    if (stows.loggedIn && stows.movePending.value) await syncer.uploader.enqueueRel(FileMoveExchange.pathFor(PdfStateSync.deviceId));
  }

  static DateTime? _lastScan;

  /// Befund-Ordner höchstens alle 10 Minuten von selbst durchsehen.
  static Future<void> _folders() async {
    final now = DateTime.now();
    if (_lastScan != null && now.difference(_lastScan!) < const Duration(minutes: 10)) return;
    _lastScan = now;
    try {
      Future<int> labs() async => (await HealthFindings.list()).where((f) => f.values.isNotEmpty).length;
      final before = await labs();
      await HealthFolders.scan();
      // Kamen neue Laborwerte dazu, das Gesamtbild gleich mitliefern.
      final after = await labs();
      if (after > before && after > 1) {
        await repo.load();
        await HealthCoach.labOverview(repo, await HealthFindings.list(), DateTime.now());
      }
    } on Object {
      _log.warning('Befund-Ordner nicht gelesen');
    }
  }

  static void _resumed() {
    // Ohne Netz Erfasstes (Befunde, Messwerte) auch ohne App-Neustart nachreichen.
    final time = DateTime.now();
    if (stows.loggedIn && (_lastUpload == null || time.difference(_lastUpload!) > const Duration(minutes: 30))) {
      _lastUpload = time;
      syncer.downloader.refresh();
      syncer.uploader.refresh();
    }
    unawaited(_folders());
    if (repo.state.isEmpty) unawaited(DayLogs.capture());
    if (repo.state.isEmpty) return;
    unawaited(_read());
    final now = DateTime.now();
    // Feder ist der Startbildschirm und wird ständig geöffnet: höchstens alle 5 Minuten beim Server fragen.
    if (stows.loggedIn && (_lastFetch == null || now.difference(_lastFetch!) > const Duration(minutes: 5))) {
      _lastFetch = now;
      unawaited(syncNow().catchError((Object e) => _log.warning('Abgleich fehlgeschlagen')));
    } else {
      schedule();
    }
  }
}

class _Lifecycle extends WidgetsBindingObserver {
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) MoveService._resumed();
    if (state == AppLifecycleState.paused && !MoveService.repo.state.isEmpty) unawaited(MoveService.repo.sync());
  }
}

/// Hintergrundlauf: eigene Änderungen veröffentlichen und hochladen. Ohne Schlüssel bleibt alles liegen
/// und geht beim nächsten Öffnen hinaus.
Future<bool> runMoveBackgroundUpload() async {
  if (!stows.loggedIn) return true;
  await runUsageBackground();
  final repo = MoveService.repo;
  repo.onPublished = () async => stows.movePending.value = true;
  await MoveHealthService.importPending(repo);
  // Angaben der anderen Geräte holen: dort beantwortete Fragen verschwinden auch hier, ohne Netz bleibt alles liegen.
  try {
    for (final device in (await repo.exchange.readAll()).keys) {
      if (device != PdfStateSync.deviceId) await SaberSyncInterface.pullFile(FileMoveExchange.pathFor(device));
    }
  } on Object {
    MoveService._log.fine('Stände der anderen Geräte nicht geholt');
  }
  await repo.sync();
  await MoodNotices.apply(repo);
  if (!stows.movePending.value) return true;
  final path = FileMoveExchange.pathFor(PdfStateSync.deviceId);
  final done = Completer<bool>();
  final sub = syncer.uploader.transferStream.listen((file) {
    if (file.relativeLocalPath.replaceAll('\\', '/').endsWith(path) && !done.isCompleted) done.complete(true);
  });
  try {
    await syncer.uploader.enqueueRel(path);
    final ok = await done.future.timeout(const Duration(minutes: 2), onTimeout: () => false);
    if (ok) {
      stows.movePending.value = false;
      stows.moveLastSync.value = DateTime.now().millisecondsSinceEpoch;
    }
  } finally {
    await sub.cancel();
  }
  return true;
}
