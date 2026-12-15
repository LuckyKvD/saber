import 'package:saber/data/sheet/sheet_formula.dart';

/// Hyperlinks in Tabellenzellen: Webadresse, E-Mail, Telefon oder Sprung in ein Blatt der Tabelle.
/// Intern wird das Ziel als Text gespeichert: `https://…`, `mailto:…`, `tel:…` oder `#Blatt!A1`.
abstract class SheetLink {
  static const _schemes = {'http', 'https', 'mailto', 'tel'};

  /// Macht aus einer Eingabe ein gültiges Ziel; `null` bei leerer oder unerlaubter Eingabe
  /// (z. B. `javascript:`). Ohne Schema wird `https://` ergänzt, E-Mail-Adressen werden `mailto:`.
  static String? normalize(String input) {
    final t = input.trim();
    if (t.isEmpty || t.contains(RegExp(r'[\s\x00-\x1f]'))) {
      // Leerzeichen nur in internen Zielen (Blattnamen) erlaubt.
      if (!t.startsWith('#') || t.contains(RegExp(r'[\x00-\x1f]'))) return null;
    }
    if (t.startsWith('#')) return internal(t) == null ? null : t;
    if (RegExp(r'^[\w.+-]+@[\w-]+(\.[\w-]+)+$').hasMatch(t)) return 'mailto:$t';
    final m = RegExp(r'^([a-zA-Z][a-zA-Z0-9+.-]*):').firstMatch(t);
    if (m != null) {
      return _schemes.contains(m.group(1)!.toLowerCase()) && t.length > m.group(0)!.length ? t : null;
    }
    return t.contains('.') ? 'https://$t' : null;
  }

  static bool isInternal(String target) => target.startsWith('#');

  /// Ziel `#Blatt!A1` oder `#A1` (aktuelles Blatt): Blattname (leer = aktuelles) und Zelle.
  static ({String sheet, int col, int row})? internal(String target) {
    if (!isInternal(target)) return null;
    final body = target.substring(1);
    final bang = body.lastIndexOf('!');
    var sheet = '';
    var ref = body;
    if (bang >= 0) {
      sheet = body.substring(0, bang);
      ref = body.substring(bang + 1);
      if (sheet.length >= 2 && sheet.startsWith("'") && sheet.endsWith("'")) sheet = sheet.substring(1, sheet.length - 1).replaceAll("''", "'");
    }
    final c = parseCellRef(ref);
    if (c == null) return null;
    return (sheet: sheet, col: c.col, row: c.row);
  }

  /// Excel schreibt interne Ziele als `Blatt!A1` ohne `#` in `location`.
  static String fromLocation(String location) {
    final t = location.trim();
    return t.isEmpty ? '' : '#$t';
  }

  static String toLocation(String target) => target.startsWith('#') ? target.substring(1) : target;
}
