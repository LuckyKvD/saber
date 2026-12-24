import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/services.dart';

/// Eine Datei im Ablage-Ordner.
class AblageFile {
  const AblageFile({required this.name, required this.size, required this.modified});
  final String name;
  final int size;
  final int modified;
}

/// Ablage-Ordner: nur flache Dateien mit Zufallsnamen. Nie überschreiben, nie umbenennen.
abstract class AblageBackend {
  Future<List<AblageFile>> list();

  /// Liest höchstens [length] Byte ab [offset] (kürzer nur am Dateiende).
  Future<Uint8List> read(String name, int offset, int length);

  /// Legt eine neue Datei an. Gibt es den Namen schon, wirft das einen Fehler.
  Future<void> create(String name, Uint8List first);

  Future<void> append(String name, Uint8List more);

  Future<int> size(String name);

  Future<void> delete(String name);

  /// Benennt um; gibt es den Zielnamen schon, ist das ein Fehler.
  Future<void> rename(String from, String to);
}

/// Gewöhnlicher Ordner (Tests und Entwicklung).
class DirBackend implements AblageBackend {
  DirBackend(this.dir);
  final Directory dir;

  File _f(String name) => File('${dir.path}/$name');

  @override
  Future<List<AblageFile>> list() async {
    if (!dir.existsSync()) return const [];
    return [
      for (final e in dir.listSync().whereType<File>())
        AblageFile(name: e.uri.pathSegments.last, size: e.lengthSync(), modified: e.lastModifiedSync().millisecondsSinceEpoch),
    ];
  }

  @override
  Future<Uint8List> read(String name, int offset, int length) async {
    final raf = await _f(name).open();
    try {
      await raf.setPosition(offset);
      return await raf.read(length);
    } finally {
      await raf.close();
    }
  }

  @override
  Future<void> create(String name, Uint8List first) async {
    dir.createSync(recursive: true);
    final f = _f(name);
    if (f.existsSync()) throw StateError('exists:$name');
    await f.writeAsBytes(first, flush: true);
  }

  @override
  Future<void> append(String name, Uint8List more) => _f(name).writeAsBytes(more, mode: FileMode.append, flush: true);

  @override
  Future<int> size(String name) => _f(name).length();

  @override
  Future<void> delete(String name) async {
    final f = _f(name);
    if (f.existsSync()) await f.delete();
  }

  @override
  Future<void> rename(String from, String to) async {
    if (_f(to).existsSync()) throw StateError('exists:$to');
    await _f(from).rename(_f(to).path);
  }
}

/// Ordner, den der Nutzer per Android-Ordnerwahl bestimmt hat (SD-Karte, interner Speicher, USB).
/// Die Ablage liegt darin im Unterordner [sub].
class SafBackend implements AblageBackend {
  SafBackend(this.tree, {this.sub = 'Feder-Ablage'});
  final String tree;
  final String sub;

  static const _ch = MethodChannel('de.luckykvd.feder/pdflib');
  final Map<String, String> _uris = {};

  /// In Tests austauschbar.
  static Future<Object?> Function(String method, Map<String, Object?> args) invoke = (m, a) => _ch.invokeMethod<Object?>(m, a);

  Future<Map<Object?, Object?>> _map(String m, Map<String, Object?> a) async => ((await invoke(m, a)) as Map<Object?, Object?>?) ?? const {};

  @override
  Future<List<AblageFile>> list() async {
    final l = ((await invoke('ablList', {'uri': tree, 'sub': sub})) as List<Object?>?) ?? const [];
    _uris.clear();
    final out = <AblageFile>[];
    for (final e in l.whereType<Map<Object?, Object?>>()) {
      final n = e['name'] as String;
      _uris[n] = e['uri'] as String;
      out.add(AblageFile(name: n, size: (e['size'] as num?)?.toInt() ?? -1, modified: (e['modified'] as num?)?.toInt() ?? -1));
    }
    return out;
  }

  Future<String> _uri(String name) async {
    final u = _uris[name];
    if (u != null) return u;
    await list();
    final v = _uris[name];
    if (v == null) throw StateError('missing:$name');
    return v;
  }

  @override
  Future<Uint8List> read(String name, int offset, int length) async {
    final b = await invoke('ablRead', {'uri': await _uri(name), 'offset': offset, 'length': length});
    return b as Uint8List;
  }

  @override
  Future<void> create(String name, Uint8List first) async {
    final m = await _map('ablCreate', {'uri': tree, 'sub': sub, 'name': name, 'bytes': first});
    final u = m['uri'] as String?;
    if (u != null) _uris[name] = u;
  }

  @override
  Future<void> append(String name, Uint8List more) async {
    await invoke('ablAppend', {'uri': await _uri(name), 'bytes': more});
  }

  @override
  Future<int> size(String name) async {
    final m = await _map('stat', {'uri': await _uri(name)});
    return (m['size'] as num?)?.toInt() ?? -1;
  }

  @override
  Future<void> delete(String name) async {
    final u = _uris[name] ?? (await list().then((_) => _uris[name]));
    if (u == null) return;
    await invoke('ablDelete', {'uri': u});
    _uris.remove(name);
  }

  /// Löscht den ganzen Unterordner samt Inhalt (fehlt er, passiert nichts).
  Future<void> deleteFolder() async {
    await invoke('ablDeleteDir', {'uri': tree, 'sub': sub});
    _uris.clear();
  }

  @override
  Future<void> rename(String from, String to) async {
    await invoke('ablRename', {'uri': tree, 'sub': sub, 'from': from, 'to': to});
    _uris.remove(from);
    _uris.remove(to);
  }
}
