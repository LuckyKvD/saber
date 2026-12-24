/// Einordnung eines PDF danach, ob es durchsuchbaren Text enthält.
enum TextClass {
  full('Text vollständig'),
  partial('Text nur auf einigen Seiten'),
  none('Kein Text'),
  doubtful('Text fraglich');

  const TextClass(this.label);
  final String label;
}

/// Eine Seite beim Import: eingebetteter Text und ob sie überhaupt etwas zeigt.
class PageText {
  const PageText(this.text, {this.blank = false});
  final String text;

  /// Leere Seite (kein Text, nichts sichtbar).
  final bool blank;
}

abstract class ArchiveText {
  /// Ab so vielen Buchstaben oder Ziffern zählt eine Seite als „mit Text“.
  static const minChars = 8;

  static final _wordChar = RegExp(r'[\p{L}\p{N}]', unicode: true);
  static final _broken = RegExp(r'[\uFFFD\uE000-\uF8FF\x00-\x08\x0B\x0E-\x1F]');
  static final _space = RegExp(r'\s');

  static bool hasText(String t) => _wordChar.allMatches(t).take(minChars).length >= minChars || _broken.allMatches(t).take(minChars).length >= minChars;

  /// Zeichensalat: weniger als 60 % Buchstaben und Ziffern oder mindestens
  /// 5 % Ersatz- und Steuerzeichen.
  static bool doubtful(String t) {
    final s = t.replaceAll(_space, '');
    if (s.isEmpty) return false;
    final total = s.runes.length;
    return _broken.allMatches(s).length * 20 >= total || _wordChar.allMatches(s).length * 10 < total * 6;
  }

  static const rule =
      'Eine Seite hat Text, wenn sie mindestens 8 Buchstaben oder Ziffern enthält. „Fraglich“ heißt: auf mindestens der Hälfte der Textseiten sind weniger als 60 von 100 Zeichen Buchstaben oder Ziffern, oder mindestens 5 von 100 sind Ersatzzeichen. Leere Seiten zählen nicht.';

  static ({TextClass cls, int withText, int without}) classify(List<PageText> pages) {
    var withText = 0, without = 0, bad = 0;
    for (final p in pages) {
      if (hasText(p.text)) {
        withText++;
        if (doubtful(p.text)) bad++;
      } else if (!p.blank) {
        without++;
      }
    }
    final cls = withText == 0
        ? TextClass.none
        : bad * 2 >= withText
        ? TextClass.doubtful
        : without > 0
        ? TextClass.partial
        : TextClass.full;
    return (cls: cls, withText: withText, without: without);
  }
}
