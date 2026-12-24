import 'package:saber/data/ablage/ablage_search.dart';

/// Ein vereinfachter Text samt Zuordnung jeder Stelle zur Stelle im Original
/// (zum Markieren der Fundstellen).
class Folded {
  Folded(this.text, this.origin);
  final String text;

  /// Für jedes Zeichen von [text] die Position (UTF-16) im Original.
  final List<int> origin;

  /// Wie [AblageSearchIndex.fold], Zeichen für Zeichen nachvollzogen.
  static Folded of(String s) {
    const from = 'äöüßàáâãåæçèéêëìíîïñòóôõøùúûýÿ';
    const to = 'aousaaaaaaceeeeiiiinooooouuuyy';
    final out = StringBuffer();
    final origin = <int>[];
    String? prev;
    var at = 0;
    for (final r in s.runes) {
      var c = String.fromCharCode(r);
      final here = at;
      at += c.length;
      c = c.toLowerCase();
      final i = from.indexOf(c);
      if (i >= 0) c = to[i];
      if ((c == 'e' && (prev == 'a' || prev == 'o' || prev == 'u')) || (c == 's' && prev == 's')) {
        prev = null;
        continue;
      }
      out.write(c);
      for (var k = 0; k < c.length; k++) {
        origin.add(here);
      }
      prev = c;
    }
    return Folded(out.toString(), origin);
  }

  /// Bereiche im Original, in denen einer der [needles] vorkommt.
  List<({int start, int end})> ranges(Iterable<String> needles) {
    final found = <({int start, int end})>[];
    for (final n in needles) {
      if (n.isEmpty) continue;
      // Wortfolgen dürfen im Text durch beliebige Zeichen getrennt sein.
      final Pattern pattern = n.contains(' ') ? RegExp(n.split(' ').join(r'[^\p{L}\p{N}]+'), unicode: true) : n;
      for (final m in pattern.allMatches(text)) {
        found.add((start: origin[m.start], end: origin[m.end - 1] + 1));
      }
    }
    found.sort((a, b) => a.start.compareTo(b.start));
    return found;
  }
}

/// Die zerlegte Sucheingabe.
class ArchiveQuery {
  const ArchiveQuery({this.words = const [], this.phrases = const [], this.without = const []});

  /// Wörter und Wortteile; alle müssen vorkommen.
  final List<String> words;

  /// Genaue Wortfolgen (in Anführungszeichen), als Liste ihrer Wörter.
  final List<List<String>> phrases;

  /// Mit Minus ausgeschlossen (je ein Wort oder eine Wortfolge).
  final List<List<String>> without;

  bool get isEmpty => words.isEmpty && phrases.isEmpty;

  static final token = RegExp(r'[\p{L}\p{N}]+', unicode: true);

  /// Wörter eines bereits vereinfachten Textes, so wie der Index sie trennt.
  static List<String> tokens(String folded) => [for (final m in token.allMatches(folded)) m[0]!];

  static final _part = RegExp(r'(-?)(?:["„“]([^"„“”]*)["“”]?|([^\s"„“”]+))');

  /// Die Eingabe als Liste von Alternativen („a b ODER c“). Innerhalb einer
  /// Alternative gilt UND. Schlüsselwörter nur in Großbuchstaben: UND, ODER,
  /// NICHT; dazu +, | und das Minus.
  static List<ArchiveQuery> parseAll(String input) {
    final out = <ArchiveQuery>[];
    var words = <String>[];
    var phrases = <List<String>>[];
    var without = <List<String>>[];
    var negate = false;
    void close() {
      final q = ArchiveQuery(words: words, phrases: phrases, without: without);
      if (!q.isEmpty) out.add(q);
      words = [];
      phrases = [];
      without = [];
      negate = false;
    }

    void add(String text, {required bool minus, required bool quoted}) {
      final t = tokens(AblageSearchIndex.fold(text));
      if (t.isEmpty) return;
      if (minus || negate) {
        without.add(t);
      } else if (quoted || t.length > 1) {
        // „2024-001“ und Ähnliches zählt wie eine Wortfolge.
        phrases.add(t);
      } else {
        words.add(t.single);
      }
      negate = false;
    }

    for (final m in _part.allMatches(input)) {
      var minus = m[1] == '-';
      if (m[2] != null) {
        add(m[2]!, minus: minus, quoted: true);
        continue;
      }
      // „a+b“ und „a|b“ auch ohne Leerzeichen.
      for (final x in RegExp(r'[+|]|[^+|]+').allMatches(m[3]!)) {
        var t = x[0]!;
        if (t == '|' || t == 'ODER' || t == 'OR') {
          close();
        } else if (t == 'NICHT' || t == 'NOT') {
          negate = true;
        } else if (t != '+' && t != 'UND' && t != 'AND') {
          if (t.startsWith('-')) {
            minus = true;
            t = t.substring(1);
          }
          add(t, minus: minus, quoted: false);
          minus = false;
        }
      }
    }
    close();
    return out;
  }

  /// Die erste Alternative (für Eingaben ohne ODER).
  static ArchiveQuery parse(String input) => parseAll(input).firstOrNull ?? const ArchiveQuery();
}

/// Ein Datum im Dateinamen (2024-03-05, 20240305, 5.3.2024); `null`, wenn keins
/// darin steht. Ein echtes Erstellungsdatum liefert Android für Dateien nicht.
DateTime? dateInName(String name) {
  DateTime? valid(String y, String m, String d) {
    final date = DateTime(int.parse(y), int.parse(m), int.parse(d));
    return date.month == int.parse(m) && date.day == int.parse(d) ? date : null;
  }

  for (final m in RegExp(r'(?<!\d)((?:19|20)\d\d)([-_.]?)(0[1-9]|1[0-2])\2(0[1-9]|[12]\d|3[01])(?!\d)').allMatches(name)) {
    final date = valid(m[1]!, m[3]!, m[4]!);
    if (date != null) return date;
  }
  for (final m in RegExp(r'(?<!\d)(0?[1-9]|[12]\d|3[01])\.(0?[1-9]|1[0-2])\.((?:19|20)\d\d)(?!\d)').allMatches(name)) {
    final date = valid(m[3]!, m[2]!, m[1]!);
    if (date != null) return date;
  }
  return null;
}
