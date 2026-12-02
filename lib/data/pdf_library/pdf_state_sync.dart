import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:logging/logging.dart';
import 'package:saber/data/file_manager/file_manager.dart';
import 'package:saber/data/pdf_library/pdf_library.dart';
import 'package:saber/data/prefs.dart';

/// Feder-Lesestube: Favoriten über Nextcloud abgleichen.
///
/// Jedes Gerät schreibt nur seine eigene Datei `/_PDF/favoriten.<Gerät>.json`
/// und liest die der anderen. Dadurch gibt es nie Schreibkonflikte; je Eintrag
/// gewinnt die neuere Änderung. Die Dateien laufen durch den normalen,
/// verschlüsselten Feder-Sync (Dateinamen stehen nicht im Klartext auf dem Server).
abstract class PdfStateSync {
  static final _log = Logger('PdfStateSync');

  static const dirName = '_PDF';
  static final _name = RegExp(r'^favoriten\.([A-Za-z0-9]+)\.json$');

  static Timer? _timer;
  static StreamSubscription<FileOperation>? _sub;
  static var _running = false;
  static var _again = false;

  /// Gerätekennung (einmal zufällig erzeugt).
  static String get deviceId {
    var id = stows.pdfDeviceId.value;
    if (id.isEmpty) {
      final r = Random.secure();
      id = List.generate(8, (_) => r.nextInt(16).toRadixString(16)).join();
      stows.pdfDeviceId.value = id;
    }
    return id;
  }

  /// Einmal beim Laden der Bibliothek: auf Änderungen horchen und abgleichen.
  static void start() {
    final lib = PdfLibrary.instance;
    lib.onFavoritesChanged = schedule;
    _sub ??= FileManager.fileWriteStream.stream.listen((op) {
      if (op.filePath.startsWith('/$dirName/favoriten.')) schedule();
    });
    schedule(delay: const Duration(seconds: 1));
  }

  /// Gleicht in Kürze ab (mehrere Anstöße werden zusammengefasst).
  static void schedule({Duration delay = const Duration(seconds: 3)}) {
    _timer?.cancel();
    _timer = Timer(delay, () => unawaited(run()));
  }

  static String _canon(Map<String, Object?> m) => jsonEncode(m);

  /// Liest die Dateien der anderen Geräte, mischt sie ein und schreibt die
  /// eigene Datei, falls sie sich geändert hat.
  static Future<void> run() async {
    if (!stows.loggedIn) return;
    if (_running) {
      _again = true;
      return;
    }
    _running = true;
    try {
      final lib = PdfLibrary.instance;
      final me = deviceId;
      final dir = Directory('${FileManager.documentsDirectory}/$dirName');
      if (dir.existsSync()) {
        for (final e in dir.listSync().whereType<File>()) {
          final base = e.path.split(Platform.pathSeparator).last;
          final m = _name.firstMatch(base);
          if (m == null || m.group(1) == me) continue;
          try {
            final bytes = await FileManager.readFile('/$dirName/$base');
            if (bytes == null || bytes.isEmpty) continue;
            final j = jsonDecode(utf8.decode(bytes));
            if (j is Map<String, dynamic>) await lib.mergeFavorites(j);
          } on Object catch (err) {
            _log.warning('Favoriten von $base nicht lesbar: $err');
          }
        }
      }
      final own = '/$dirName/favoriten.$me.json';
      final json = _canon(lib.favoritesJson());
      final old = await FileManager.readFile(own);
      if (old == null || utf8.decode(old, allowMalformed: true) != json) {
        await FileManager.writeFile(own, utf8.encode(json), awaitWrite: true);
      }
    } on Object catch (e, st) {
      _log.warning('Favoriten-Abgleich fehlgeschlagen: $e', e, st);
    } finally {
      _running = false;
      if (_again) {
        _again = false;
        schedule(delay: const Duration(seconds: 1));
      }
    }
  }
}
