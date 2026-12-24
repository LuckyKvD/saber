/// Suchsprache der Gesamtsuche: Wörter gelten als UND; `ODER`, `OR`, `|`
/// trennen Alternativen; `NICHT`, `NOT` oder ein Minus schließen aus;
/// Anführungszeichen halten eine Wortfolge zusammen. Schlüsselwörter nur in
/// Großbuchstaben.
class GlobalQuery {
  const GlobalQuery(this.terms, this.without);

  /// Müssen alle vorkommen (bereits vereinfacht).
  final List<String> terms;

  /// Dürfen nicht vorkommen.
  final List<String> without;

  static final _part = RegExp(r'(-?)(?:["„“]([^"„“”]*)["“”]?|([^\s"„“”|]+)|(\|))');

  /// Die Alternativen der Eingabe; [fold] vereinfacht einzelne Begriffe.
  static List<GlobalQuery> parse(String input, String Function(String) fold) {
    final out = <GlobalQuery>[];
    var terms = <String>[], without = <String>[];
    var negate = false;
    void close() {
      // Nur Ausschlüsse allein finden nichts.
      if (terms.isNotEmpty) out.add(GlobalQuery(terms, without));
      terms = [];
      without = [];
      negate = false;
    }

    void add(String text, bool minus) {
      final t = fold(text).trim();
      if (t.isEmpty) return;
      (minus || negate ? without : terms).add(t);
      negate = false;
    }

    for (final m in _part.allMatches(input)) {
      var minus = m[1] == '-';
      final word = m[3];
      if (m[4] != null || word == 'ODER' || word == 'OR') {
        close();
      } else if (m[2] != null) {
        add(m[2]!, minus);
      } else if (word == 'NICHT' || word == 'NOT') {
        negate = true;
      } else if (word != 'UND' && word != 'AND' && word != '+' && word != '-') {
        var t = word!;
        if (t.length > 1 && t.startsWith('-')) {
          minus = true;
          t = t.substring(1);
        }
        add(t, minus);
      }
    }
    close();
    return out;
  }
}
