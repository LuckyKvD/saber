/// Erkennt Telefonnummern in Text (Eingabefelder, Handschrift-Erkennung) und
/// gibt sie wählfertig zurück (`+49…` oder Ziffern).
abstract class PhoneNumber {
  static final _candidate = RegExp(r'(?:\+|00)?\(?\d[\d\s\-/().]{3,}\d');
  static final _date = RegExp(r'^\d{1,2}\.\d{1,2}\.(\d{2}|\d{4})$');

  /// Wählfertige Nummer oder `null`, wenn [raw] keine Telefonnummer ist.
  /// Regel: mit `+`/`0` beginnend mindestens 6 Ziffern, sonst mindestens 7 (höchstens 15).
  /// So sind Postleitzahlen, Jahreszahlen, Daten und Uhrzeiten keine Nummern.
  static String? clean(String raw) {
    var t = raw.trim();
    if (t.isEmpty || _date.hasMatch(t)) return null;
    t = t.replaceAll('(0)', '').replaceAll(RegExp(r'[\s\-/().]'), '');
    if (t.startsWith('00') && t.length > 2) t = '+${t.substring(2)}';
    if (!RegExp(r'^\+?\d+$').hasMatch(t)) return null;
    final digits = t.replaceAll('+', '').length;
    final national = t.startsWith('+') || t.startsWith('0');
    if (digits > 15 || digits < (national ? 6 : 7)) return null;
    return t;
  }

  /// Alle Nummern im Text, in der Reihenfolge des Auftretens, ohne Doppelte.
  static List<String> findAll(String text) {
    final out = <String>[];
    for (final m in _candidate.allMatches(text)) {
      final n = clean(m.group(0)!);
      if (n != null && !out.contains(n)) out.add(n);
    }
    return out;
  }

  static bool contains(String text) => findAll(text).isNotEmpty;

  /// Handschrift-Erkennung verwechselt oft Ziffern mit ähnlichen Buchstaben
  /// (O↔0, l↔1, S↔5 …). Diese werden vor der Suche in Ziffern gewandelt.
  static String fixHandwriting(String raw) {
    const map = {
      'O': '0', 'o': '0', 'D': '0', 'Q': '0',
      'l': '1', 'I': '1', '|': '1', 'i': '1',
      'Z': '2', 'z': '2',
      'S': '5', 's': '5',
      'b': '6', 'G': '6',
      'B': '8',
      'g': '9', 'q': '9',
    };
    final b = StringBuffer();
    for (final c in raw.split('')) {
      b.write(map[c] ?? c);
    }
    return b.toString();
  }

  static List<String> fromHandwriting(String raw) => findAll(fixHandwriting(raw));
}
