import 'package:saber/data/diary_import.dart';

/// Feder: Tagebuch mit der Tastatur. Eine Seite hat eine feste Höhe, der Seitentext bricht nicht
/// selbst um; darum wird geschätzt, wann die Seite voll ist (gleiche Maße wie beim Import).
abstract final class DiaryTyping {
  static int lines(String plain) {
    final parts = plain.split('\n');
    // Quill hängt immer einen Zeilenumbruch an.
    if (parts.length > 1 && parts.last.isEmpty) parts.removeLast();
    var n = 0;
    for (final p in parts) {
      n += p.isEmpty ? 1 : (p.length / DiariumText.charsPerLine).ceil();
    }
    return n;
  }

  static bool isFull(String plain) => lines(plain) >= DiariumText.linesPerPage - 1;
}
