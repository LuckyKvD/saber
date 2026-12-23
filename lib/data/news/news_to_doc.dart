import 'package:flutter/widgets.dart' show BuildContext;

/// Ziel für Textteile aus Artikeln: Dokumente der Ablage (in Tests austauschbar).
abstract class NewsDocSink {
  /// Vorhandene Dokumente als Kennung und angezeigter Name.
  Future<List<({String id, String label})>> listDocs();

  /// Hängt [delta] ans Ende des Dokuments [id] an.
  Future<void> append(String id, List<dynamic> delta);

  /// Legt ein neues Dokument an und gibt seine Kennung zurück.
  Future<String> create(String name, List<dynamic> delta);

  Future<void> open(BuildContext context, String id);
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
