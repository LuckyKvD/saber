import 'dart:io';

import 'package:logging/logging.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

/// Kleines Leistungsprotokoll der Lesestube (nur lokal, App-Ordner).
abstract class PdfPerfLog {
  static File? _file;
  static final _recent = <String>[];

  static Future<File> _f() async {
    final f = _file;
    if (f != null) return f;
    final dir = Directory(p.join((await getApplicationSupportDirectory()).path, 'pdf_library'));
    await dir.create(recursive: true);
    return _file = File(p.join(dir.path, 'perf-log.txt'));
  }

  static String _ts() {
    final n = DateTime.now();
    String t(int v) => v.toString().padLeft(2, '0');
    return '${t(n.hour)}:${t(n.minute)}:${t(n.second)}';
  }

  /// Zeile anhängen (nicht blockierend).
  static void add(String line) {
    final l = '${_ts()}  $line';
    // Auch ins allgemeine Protokoll (Einstellungen → Protokoll).
    Logger('Lesestube').info(line);
    _recent.add(l);
    if (_recent.length > 300) _recent.removeRange(0, 100);
    () async {
      try {
        final f = await _f();
        if (f.existsSync() && f.lengthSync() > 200 * 1024) await f.writeAsString('');
        await f.writeAsString('$l\n', mode: FileMode.append);
      } on Object {
        // Protokoll ist nur Hilfsmittel.
      }
    }();
  }

  /// Letzte Zeilen (neueste zuletzt).
  static List<String> recent([int n = 80]) =>
      _recent.length > n ? _recent.sublist(_recent.length - n) : List.of(_recent);
}
