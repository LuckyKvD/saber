import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:logging/logging.dart';
import 'package:saber/data/file_manager/file_manager.dart';
import 'package:saber/data/launcher/launcher_api.dart';
import 'package:saber/data/launcher/launcher_state.dart';
import 'package:saber/data/pdf_library/pdf_state_sync.dart';
import 'package:saber/data/prefs.dart';

/// Favoriten, Ordner und Nachrichten-Apps über Nextcloud abgleichen.
///
/// Jedes Gerät schreibt nur seine eigene Datei `/_Launcher/launcher.<Gerät>.json` und liest die der anderen,
/// also nie Schreibkonflikte. Der ganze Stand des zuletzt ändernden Geräts gewinnt. Die Dateien laufen durch den
/// normalen, verschlüsselten Feder-Sync. Inhalt: nur Paketnamen und Ordnernamen.
abstract class LauncherSync {
  static final _log = Logger('LauncherSync');

  static const dirName = '_Launcher';
  static final _name = RegExp(r'^launcher\.([A-Za-z0-9]+)\.json$');

  static Timer? _timer;
  static StreamSubscription<FileOperation>? _sub;
  static var _running = false;
  static var _again = false;

  static LauncherState current() => LauncherState(
    updated: stows.launcherUpdated.value,
    favorites: LauncherApi.favoritesChosen ? LauncherApi.favorites.value : null,
    folders: LauncherApi.folders.value,
    messageApps: LauncherApi.messageApps.value,
  );

  static void start() {
    LauncherApi.onLauncherChanged = schedule;
    _sub ??= FileManager.fileWriteStream.stream.listen((op) {
      if (op.filePath.startsWith('/$dirName/launcher.')) schedule();
    });
    schedule(delay: const Duration(seconds: 5));
  }

  static void schedule({Duration delay = const Duration(seconds: 3)}) {
    _timer?.cancel();
    _timer = Timer(delay, () => unawaited(run()));
  }

  static Future<void> run() async {
    if (!stows.loggedIn) return;
    if (_running) {
      _again = true;
      return;
    }
    _running = true;
    try {
      final me = PdfStateSync.deviceId;
      final others = <LauncherState>[];
      final dir = Directory('${FileManager.documentsDirectory}/$dirName');
      if (dir.existsSync()) {
        for (final e in dir.listSync().whereType<File>()) {
          final base = e.path.split(Platform.pathSeparator).last;
          final m = _name.firstMatch(base);
          if (m == null || m.group(1) == me) continue;
          try {
            final bytes = await FileManager.readFile('/$dirName/$base');
            if (bytes == null || bytes.isEmpty) continue;
            final s = LauncherState.tryParse(utf8.decode(bytes));
            if (s != null) others.add(s);
          } on Object catch (err) {
            _log.warning('Launcher-Stand von $base nicht lesbar: $err');
          }
        }
      }
      final newer = LauncherState.newerThan(stows.launcherUpdated.value, others);
      if (newer != null) LauncherApi.adoptState(newer);
      final own = '/$dirName/launcher.$me.json';
      final json = current().encode();
      final old = await FileManager.readFile(own);
      if (current().updated > 0 && (old == null || utf8.decode(old, allowMalformed: true) != json)) {
        await FileManager.writeFile(own, utf8.encode(json), awaitWrite: true);
      }
    } on Object catch (e, st) {
      _log.warning('Launcher-Abgleich fehlgeschlagen: $e', e, st);
    } finally {
      _running = false;
      if (_again) {
        _again = false;
        schedule(delay: const Duration(seconds: 1));
      }
    }
  }
}
