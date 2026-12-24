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

  static ArchiveQuery parse(String input) {
    final words = <String>[];
    final phrases = <List<String>>[];
    final without = <List<String>>[];
    final part = RegExp(r'(-?)(?:["„“]([^"„“”]*)["“”]?|([^\s"„“”]+))');
    for (final m in part.allMatches(input)) {
      final minus = m[1] == '-';
      final quoted = m[2] != null;
      final t = tokens(AblageSearchIndex.fold(m[2] ?? m[3]!));
      if (t.isEmpty) continue;
      if (minus) {
        without.add(t);
      } else if (quoted || t.length > 1) {
        // „2024-001“ und Ähnliches zählt wie eine Wortfolge.
        phrases.add(t);
      } else {
        words.add(t.single);
      }
    }
    return ArchiveQuery(words: words, phrases: phrases, without: without);
  }
}
