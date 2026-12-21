/// Suchen in Text (Dokumente, Tabellen): Groß-/Kleinschreibung, Akzente und Umlaut-Schreibweisen (ä = ae, ß = ss) sind egal,
/// außer bei „Groß-/Kleinschreibung beachten“ (dann wird genau verglichen). Die Treffer beziehen sich immer auf den Originaltext.
class TextSpanHit {
  const TextSpanHit(this.start, this.end);
  final int start, end;
  int get length => end - start;
}

class TextFind {
  const TextFind._();

  static const _plain = {
    'à': 'a', 'á': 'a', 'â': 'a', 'ã': 'a', 'å': 'a', 'ä': 'a', 'ç': 'c', 'è': 'e', 'é': 'e', 'ê': 'e', 'ë': 'e',
    'ì': 'i', 'í': 'i', 'î': 'i', 'ï': 'i', 'ñ': 'n', 'ò': 'o', 'ó': 'o', 'ô': 'o', 'õ': 'o', 'ö': 'o',
    'ù': 'u', 'ú': 'u', 'û': 'u', 'ü': 'u', 'ý': 'y', 'ÿ': 'y', 'ß': 's',
  };

  /// Gefalteter Text samt Zuordnung jedes gefalteten Zeichens zu Anfang und Ende im Original.
  static ({String text, List<int> from, List<int> to}) fold(String s) {
    final b = StringBuffer();
    final from = <int>[], to = <int>[];
    final lower = s.toLowerCase();
    // toLowerCase kann die Länge ändern (selten, z. B. „İ“); dann ohne Umrechnung weiterarbeiten.
    final src = lower.length == s.length ? lower : s;
    var i = 0;
    while (i < src.length) {
      final ch = src[i];
      final next = i + 1 < src.length ? src[i + 1] : '';
      if ((ch == 'a' || ch == 'o' || ch == 'u') && next == 'e') {
        b.write(ch);
        from.add(i);
        to.add(i + 2);
        i += 2;
      } else if (ch == 's' && next == 's') {
        b.write('s');
        from.add(i);
        to.add(i + 2);
        i += 2;
      } else {
        b.write(_plain[ch] ?? ch);
        from.add(i);
        to.add(i + 1);
        i++;
      }
    }
    return (text: b.toString(), from: from, to: to);
  }

  /// Alle Treffer von [query] in [text], von vorn nach hinten, ohne Überlappung.
  static List<TextSpanHit> find(String text, String query, {bool matchCase = false}) {
    if (query.isEmpty) return const [];
    if (matchCase) {
      final out = <TextSpanHit>[];
      var i = text.indexOf(query);
      while (i >= 0) {
        out.add(TextSpanHit(i, i + query.length));
        i = text.indexOf(query, i + query.length);
      }
      return out;
    }
    final t = fold(text);
    final q = fold(query).text;
    if (q.isEmpty) return const [];
    final out = <TextSpanHit>[];
    var i = t.text.indexOf(q);
    while (i >= 0) {
      out.add(TextSpanHit(t.from[i], t.to[i + q.length - 1]));
      i = t.text.indexOf(q, i + q.length);
    }
    return out;
  }

  /// [text] mit allen Treffern durch [to] ersetzt.
  static String replaceAll(String text, String query, String to, {bool matchCase = false}) {
    final hits = find(text, query, matchCase: matchCase);
    if (hits.isEmpty) return text;
    final b = StringBuffer();
    var p = 0;
    for (final h in hits) {
      b.write(text.substring(p, h.start));
      b.write(to);
      p = h.end;
    }
    b.write(text.substring(p));
    return b.toString();
  }

  /// Ist [text] als Ganzes gleich [query] (nach derselben Faltung)?
  static bool same(String text, String query, {bool matchCase = false}) =>
      matchCase ? text == query : fold(text).text == fold(query).text;
}
