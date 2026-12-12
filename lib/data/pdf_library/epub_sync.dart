import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:logging/logging.dart';
import 'package:saber/data/file_manager/file_manager.dart';
import 'package:saber/data/pdf_library/epub_state.dart';
import 'package:saber/data/pdf_library/pdf_state_sync.dart';
import 'package:saber/data/prefs.dart';

/// EPUB-Lesezeichen über Nextcloud abgleichen (wie die Favoriten der Lesestube).
///
/// Jedes Gerät schreibt nur seine eigene Datei `/_PDF/epub.<Gerät>.json` und liest die der anderen.
/// Je Lesezeichen gewinnt „gelöscht“; Löschmarken bleiben 90 Tage. Die Dateien laufen durch den normalen,
/// verschlüsselten Feder-Sync. Gemischt werden nur Lesezeichen, nie der Lesestand (Positionen hängen von der Schriftgröße ab).
abstract class EpubSync {
  static final _log = Logger('EpubSync');
  static final _name = RegExp(r'^epub\.([A-Za-z0-9]+)\.json$');

  static Timer? _timer;
  static StreamSubscription<FileOperation>? _sub;
  static var _running = false;
  static var _again = false;
  static var _started = false;

  /// Idempotent: mehrfaches Aufrufen schadet nicht.
  static void start() {
    if (_started) {
      schedule(delay: const Duration(seconds: 2));
      return;
    }
    _started = true;
    EpubState.instance.deviceTag = () => PdfStateSync.deviceId;
    EpubState.instance.onChanged = schedule;
    _sub = FileManager.fileWriteStream.stream.listen((op) {
      if (op.filePath.startsWith('/${PdfStateSync.dirName}/epub.')) schedule();
    });
    schedule(delay: const Duration(seconds: 1));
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
      await EpubState.instance.load();
      final me = PdfStateSync.deviceId;
      final dir = Directory('${FileManager.documentsDirectory}/${PdfStateSync.dirName}');
      var changed = false;
      if (dir.existsSync()) {
        for (final e in dir.listSync().whereType<File>()) {
          final base = e.path.split(Platform.pathSeparator).last;
          final m = _name.firstMatch(base);
          if (m == null || m.group(1) == me) continue;
          try {
            final bytes = await FileManager.readFile('/${PdfStateSync.dirName}/$base');
            if (bytes == null || bytes.isEmpty) continue;
            if (await EpubState.instance.mergeRemote(utf8.decode(bytes))) changed = true;
          } on Object catch (err) {
            _log.warning('Lesezeichen von $base nicht lesbar: $err');
          }
        }
      }
      final own = '/${PdfStateSync.dirName}/epub.$me.json';
      final json = EpubState.instance.syncJson();
      final old = await FileManager.readFile(own);
      if (old == null || utf8.decode(old, allowMalformed: true) != json) {
        await FileManager.writeFile(own, utf8.encode(json), awaitWrite: true);
      }
      if (changed) EpubState.instance.notifyRemoteChange?.call();
    } on Object catch (e, st) {
      _log.warning('Lesezeichen-Abgleich fehlgeschlagen: $e', e, st);
    } finally {
      _running = false;
      if (_again) {
        _again = false;
        schedule(delay: const Duration(seconds: 1));
      }
    }
  }
}
