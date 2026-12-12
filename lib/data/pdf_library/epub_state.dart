import 'dart:convert';
import 'dart:io';

import 'package:logging/logging.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

/// EPUB-Lesestand je Buch (Schlüssel wie in der Bibliothek: Wurzel/relativer Pfad).
///
/// Lokal in `pdf_library/epub_state.json`. Die EPUB-Datei selbst wird nie verändert.
/// Version 1: `{"v":1,"cfi":{key: Position}}`. Unbekannte Versionen werden nicht gelesen und nicht überschrieben.
class EpubState {
  EpubState._();
  static final instance = EpubState._();
  static final _log = Logger('EpubState');

  static const version = 1;

  final cfi = <String, String>{};
  File? _file;
  var _loaded = false;

  static Map<String, String> decode(String raw) {
    try {
      final j = jsonDecode(raw);
      if (j is! Map || j['v'] != version) return {};
      final c = j['cfi'];
      if (c is! Map) return {};
      return {
        for (final e in c.entries)
          if (e.key is String && e.value is String && (e.value as String).isNotEmpty) e.key as String: e.value as String,
      };
    } on Object {
      return {};
    }
  }

  static String encode(Map<String, String> cfi) => jsonEncode({'v': version, 'cfi': cfi});

  Future<void> load() async {
    if (_loaded) return;
    final dir = Directory(p.join((await getApplicationSupportDirectory()).path, 'pdf_library'));
    await dir.create(recursive: true);
    _file = File(p.join(dir.path, 'epub_state.json'));
    try {
      if (_file!.existsSync()) cfi.addAll(decode(await _file!.readAsString()));
    } on Object catch (e) {
      _log.warning('EPUB-Lesestand nicht lesbar: $e');
    }
    _loaded = true;
  }

  String? positionOf(String key) => cfi[key];

  Future<void> setPosition(String key, String position) async {
    if (position.isEmpty || cfi[key] == position) return;
    cfi[key] = position;
    final f = _file;
    if (f == null) return;
    try {
      await f.writeAsString(encode(cfi), flush: true);
    } on Object catch (e) {
      _log.warning('EPUB-Lesestand nicht gespeichert: $e');
    }
  }
}
