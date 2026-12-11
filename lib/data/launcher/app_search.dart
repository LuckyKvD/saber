/// Tippfehlertolerante Suche in der App-Liste („whatsap“ findet „WhatsApp“).
///
/// Rang (kleiner = besser): 0 Anfang des Namens oder eines Wortes, 1 enthalten, 2 Buchstaben in Reihenfolge
/// verstreut, 3 kleiner Tippfehler (Editierabstand ≤ 1, ab 6 Buchstaben ≤ 2) zu einem Namensanfang.
/// `null` = kein Treffer.
abstract class AppSearch {
  static String normalize(String s) {
    const from = 'äöüßáàâéèêíìîóòôúùûñç';
    const to = 'aousaaaeeeiiioooouuunc';
    final b = StringBuffer();
    for (final r in s.toLowerCase().runes) {
      final ch = String.fromCharCode(r);
      final i = from.indexOf(ch);
      if (ch == 'ß') {
        b.write('ss');
      } else {
        b.write(i >= 0 ? to[i] : ch);
      }
    }
    return b.toString().replaceAll(RegExp(r'[^a-z0-9 ]'), '');
  }

  static int? rank(String label, String query) {
    final q = normalize(query).trim();
    if (q.isEmpty) return 0;
    final l = normalize(label);
    final words = l.split(' ').where((w) => w.isNotEmpty).toList();
    if (l.startsWith(q) || words.any((w) => w.startsWith(q))) return 0;
    if (l.contains(q)) return 1;
    if (q.length >= 3 && _subsequence(q, l)) return 2;
    if (q.length >= 4) {
      final tol = q.length >= 6 ? 2 : 1;
      for (final w in [l, ...words]) {
        for (final len in {q.length - 1, q.length, q.length + 1}) {
          if (len <= 0 || len > w.length) continue;
          if (_distance(q, w.substring(0, len)) <= tol) return 3;
        }
      }
    }
    return null;
  }

  static bool _subsequence(String q, String l) {
    var i = 0;
    for (var k = 0; k < l.length && i < q.length; k++) {
      if (l[k] == q[i]) i++;
    }
    return i == q.length;
  }

  /// Damerau-Levenshtein (mit Vertauschung benachbarter Buchstaben).
  static int _distance(String a, String b) {
    final d = List.generate(a.length + 1, (_) => List.filled(b.length + 1, 0));
    for (var i = 0; i <= a.length; i++) {
      d[i][0] = i;
    }
    for (var j = 0; j <= b.length; j++) {
      d[0][j] = j;
    }
    for (var i = 1; i <= a.length; i++) {
      for (var j = 1; j <= b.length; j++) {
        final cost = a[i - 1] == b[j - 1] ? 0 : 1;
        var v = [d[i - 1][j] + 1, d[i][j - 1] + 1, d[i - 1][j - 1] + cost].reduce((x, y) => x < y ? x : y);
        if (i > 1 && j > 1 && a[i - 1] == b[j - 2] && a[i - 2] == b[j - 1]) {
          final t = d[i - 2][j - 2] + 1;
          if (t < v) v = t;
        }
        d[i][j] = v;
      }
    }
    return d[a.length][b.length];
  }
}
