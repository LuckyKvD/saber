/// Die in dieser Sitzung geöffneten Dokumente und Tabellen (für die Reiter im Editor).
/// Nur im Speicher: Nach einem Neustart ist die Liste leer.
abstract class OpenDocs {
  static const max = 8;
  static final files = <({bool sheet, String path})>[];

  static void add(String path, {required bool sheet}) {
    if (files.any((f) => f.path == path && f.sheet == sheet)) return;
    files.add((sheet: sheet, path: path));
    if (files.length > max) files.removeAt(0);
  }

  /// Schließt einen Reiter und liefert den Nachbarn, auf den gewechselt werden kann.
  static ({bool sheet, String path})? remove(String path, {required bool sheet}) {
    final i = files.indexWhere((f) => f.path == path && f.sheet == sheet);
    if (i < 0) return null;
    files.removeAt(i);
    return files.isEmpty ? null : files[i < files.length ? i : files.length - 1];
  }
}
