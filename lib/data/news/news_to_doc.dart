import 'package:saber/data/documents.dart';
import 'package:saber/data/file_manager/file_manager.dart';
import 'package:saber/data/news/nextcloud_news.dart';

/// Ziel für Textteile aus Artikeln: Feder-Dokumente (in Tests austauschbar).
abstract class NewsDocSink {
  /// Alle Dokumente als Pfad ohne Endung, z. B. `/Dokumente/Ordner/Name`.
  List<String> listDocs();

  /// Hängt [delta] ans Ende des Dokuments [path] an.
  Future<void> append(String path, List<dynamic> delta);

  /// Legt ein neues Dokument im Hauptordner an und gibt seinen Pfad zurück.
  Future<String> create(String name, List<dynamic> delta);
}

class FederDocSink implements NewsDocSink {
  List<String> _all(String dir) {
    final l = Documents.list(dir);
    return [
      for (final d in l.docs) '$dir/$d',
      for (final f in l.folders) ..._all('$dir/$f'),
    ];
  }

  @override
  List<String> listDocs() => _all(Documents.root);

  @override
  Future<void> append(String path, List<dynamic> delta) async {
    final doc = await Documents.load(path);
    doc.delta = appendDelta(doc.delta, delta);
    await Documents.save(path, doc);
  }

  @override
  Future<String> create(String name, List<dynamic> delta) async {
    if (FileManager.validateFilename(name) != null) {
      throw const NewsException('Der Name enthält ungültige Zeichen.');
    }
    final path = Documents.uniquePath(Documents.root, name);
    await Documents.save(path, FederDoc(delta: delta));
    return path;
  }
}

/// Hängt [add] an [existing] an; steht schon Text im Dokument, trennt eine Leerzeile.
List<dynamic> appendDelta(List<dynamic> existing, List<dynamic> add) {
  final d = [...existing];
  final hasText = d.any((op) => op is Map && op['insert'] is String && (op['insert'] as String).trim().isNotEmpty);
  if (hasText) d.add({'insert': '\n'});
  d.addAll(add);
  return d;
}

/// Delta eines Textstücks aus einem Artikel: Absätze, dann eine kursive Quellenzeile.
/// [heading] (z. B. der Titel bei „ganzer Artikel“) steht fett davor.
List<dynamic> newsDelta(String text, {String? heading, String? source}) {
  final ops = <dynamic>[];
  if (heading != null && heading.trim().isNotEmpty) {
    ops.add({'insert': heading.trim(), 'attributes': {'bold': true}});
    ops.add({'insert': '\n'});
  }
  for (final line in text.replaceAll('\r\n', '\n').trim().split('\n')) {
    if (line.isNotEmpty) ops.add({'insert': line});
    ops.add({'insert': '\n'});
  }
  if (source != null && source.trim().isNotEmpty) {
    ops.add({'insert': source.trim(), 'attributes': {'italic': true}});
    ops.add({'insert': '\n'});
  }
  return ops;
}
