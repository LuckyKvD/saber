import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:logging/logging.dart';
import 'package:saber/data/file_manager/file_manager.dart';
import 'package:saber/data/pdf_library/pdf_state_sync.dart';
import 'package:saber/data/prefs.dart';

/// Feder: Welche Erinnerungen schon erledigt/gesehen sind, abgeglichen über
/// Nextcloud. Jedes Gerät schreibt nur seine eigene Datei
/// `/_Meldungen/ack.<Gerät>.json` (Schlüssel → Zeit in ms) und liest die der
/// anderen, wie bei den Favoriten. So gibt es keine Schreibkonflikte; die Dateien
/// laufen durch den normalen verschlüsselten Feder-Sync.
class NoticeAck {
  NoticeAck({String? deviceId, this.dirName = defaultDir}) : _device = deviceId;

  static const defaultDir = '_Meldungen';
  static final _name = RegExp(r'^ack\.([A-Za-z0-9]+)\.json$');
  static final _log = Logger('NoticeAck');

  /// Einträge älter als das werden vergessen.
  static const keepFor = Duration(days: 30);

  final String dirName;
  final String? _device;
  String get device => _device ?? PdfStateSync.deviceId;

  final Map<String, int> _own = {};
  final Map<String, int> _others = {};

  bool isAcked(String key) => _own.containsKey(key) || _others.containsKey(key);

  /// Eigene Bestätigung vormerken (wird mit [save] geschrieben).
  void ack(String key, {DateTime? now}) {
    _own[key] = (now ?? DateTime.now()).millisecondsSinceEpoch;
  }

  Map<String, int> get ownEntries => Map.unmodifiable(_own);

  /// Liest die Dateien aller Geräte (auch die eigene, falls sie schon da ist).
  Future<void> load({DateTime? now}) async {
    final dir = Directory('${FileManager.documentsDirectory}/$dirName');
    final cutoff = (now ?? DateTime.now()).subtract(keepFor).millisecondsSinceEpoch;
    _others.clear();
    if (!dir.existsSync()) return;
    for (final f in dir.listSync().whereType<File>()) {
      final base = f.path.split(Platform.pathSeparator).last;
      final m = _name.firstMatch(base);
      if (m == null) continue;
      try {
        final bytes = await FileManager.readFile('/$dirName/$base');
        if (bytes == null || bytes.isEmpty) continue;
        final j = jsonDecode(utf8.decode(bytes));
        if (j is! Map) continue;
        final mine = m.group(1) == device;
        j.forEach((k, v) {
          if (k is! String || v is! int || v < cutoff) return;
          if (mine) {
            if (v > (_own[k] ?? 0)) _own[k] = v;
          } else if (v > (_others[k] ?? 0)) {
            _others[k] = v;
          }
        });
      } on Object catch (e) {
        _log.warning('Bestätigungen von $base nicht lesbar: $e');
      }
    }
  }

  /// Schreibt die eigene Datei, wenn sie sich geändert hat.
  Future<void> save({DateTime? now}) async {
    final cutoff = (now ?? DateTime.now()).subtract(keepFor).millisecondsSinceEpoch;
    _own.removeWhere((_, v) => v < cutoff);
    final path = '/$dirName/ack.$device.json';
    final keys = _own.keys.toList()..sort();
    final json = jsonEncode({for (final k in keys) k: _own[k]});
    final old = await FileManager.readFile(path);
    if (old != null && utf8.decode(old, allowMalformed: true) == json) return;
    await FileManager.writeFile(path, utf8.encode(json), awaitWrite: true);
  }
}
