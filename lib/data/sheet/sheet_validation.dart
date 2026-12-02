import 'package:saber/data/sheet/sheet_format.dart';

/// Datenüberprüfung für einen Zellbereich: Auswahlliste (Dropdown) oder
/// Regel für Zahl, Datum und Textlänge. Wird nur beim Eingeben geprüft.
class DataValidation {
  DataValidation({
    required this.c1,
    required this.r1,
    required this.c2,
    required this.r2,
    this.kind = 'list',
    this.op = 'between',
    this.a = '',
    this.b = '',
    this.allowBlank = true,
    this.stop = true,
    this.message = '',
  });

  /// Bereich (0-basiert, inklusive).
  int c1, r1, c2, r2;

  /// `list`, `whole`, `decimal`, `date` oder `len`.
  String kind;

  /// `between`, `notBetween`, `eq`, `ne`, `gt`, `lt`, `ge`, `le`.
  String op;

  /// Liste: Einträge mit `;` getrennt oder `=Bereich`. Sonst: untere Grenze bzw. Vergleichswert.
  String a;

  /// Obere Grenze (nur bei zwischen / nicht zwischen).
  String b;
  bool allowBlank;

  /// `true`: falsche Eingabe wird abgelehnt, sonst nur gewarnt.
  bool stop;

  /// Eigene Fehlermeldung (leer = automatische).
  String message;

  static const kindNames = {
    'list': 'Auswahlliste (Dropdown)',
    'whole': 'Ganze Zahl',
    'decimal': 'Dezimalzahl',
    'date': 'Datum',
    'len': 'Textlänge',
  };

  static const opNames = {
    'between': 'zwischen',
    'notBetween': 'nicht zwischen',
    'eq': 'gleich',
    'ne': 'ungleich',
    'gt': 'größer als',
    'lt': 'kleiner als',
    'ge': 'größer oder gleich',
    'le': 'kleiner oder gleich',
  };

  bool get isList => kind == 'list';
  bool get _needsB => op == 'between' || op == 'notBetween';

  bool contains(int c, int r) => c >= c1 && c <= c2 && r >= r1 && r <= r2;
  bool overlaps(int a1, int b1, int a2, int b2) => !(a2 < c1 || a1 > c2 || b2 < r1 || b1 > r2);

  DataValidation copyAt(int nc1, int nr1, int nc2, int nr2) => DataValidation(
    c1: nc1,
    r1: nr1,
    c2: nc2,
    r2: nr2,
    kind: kind,
    op: op,
    a: a,
    b: b,
    allowBlank: allowBlank,
    stop: stop,
    message: message,
  );

  /// Was hier erlaubt ist, als Satz für Meldungen.
  String describe() {
    if (isList) return 'Erlaubt sind nur Einträge aus der Auswahlliste.';
    final what = switch (kind) {
      'whole' => 'eine ganze Zahl',
      'decimal' => 'eine Zahl',
      'date' => 'ein Datum',
      _ => 'ein Text mit einer Länge',
    };
    final o = opNames[op] ?? '';
    return _needsB ? 'Erlaubt ist $what $o $a und $b.' : 'Erlaubt ist $what $o $a.';
  }

  double? _bound(String s, double? Function(String formula)? eval) {
    final t = s.trim();
    if (t.isEmpty) return null;
    if (t.startsWith('=')) return eval?.call(t);
    if (kind == 'date') {
      final v = parseLiteral(t).value;
      return v is num ? v.toDouble() : null;
    }
    return parseNumber(t);
  }

  /// Prüft eine Eingabe. `null` = in Ordnung, sonst die Meldung.
  /// [options] liefert bei Listen die erlaubten Einträge.
  String? check(String input, List<String> Function() options, {double? Function(String formula)? eval}) {
    String msg(String dflt) => message.trim().isNotEmpty ? message.trim() : '$dflt ${describe()}';
    final t = input.trim();
    if (t.isEmpty) return allowBlank ? null : msg('Die Zelle darf nicht leer bleiben.');
    if (t.startsWith('=')) return null;
    if (isList) {
      final low = t.toLowerCase();
      for (final o in options()) {
        if (o.trim().toLowerCase() == low) return null;
      }
      return msg('„$t“ steht nicht in der Auswahlliste.');
    }
    double x;
    switch (kind) {
      case 'whole':
        final n = parseNumber(t);
        if (n == null || n != n.roundToDouble()) return msg('„$t“ ist keine ganze Zahl.');
        x = n;
      case 'decimal':
        final n = parseNumber(t);
        if (n == null) return msg('„$t“ ist keine Zahl.');
        x = n;
      case 'date':
        final v = parseLiteral(t).value;
        if (v is! num) return msg('„$t“ ist kein Datum (z. B. 31.12.2026).');
        x = v.toDouble();
      default:
        x = t.length.toDouble();
    }
    final lo = _bound(a, eval);
    final hi = _bound(b, eval);
    if (lo == null || (_needsB && hi == null)) return null; // unvollständige Regel
    final ok = switch (op) {
      'between' => x >= lo && x <= hi!,
      'notBetween' => x < lo || x > hi!,
      'eq' => x == lo,
      'ne' => x != lo,
      'gt' => x > lo,
      'lt' => x < lo,
      'ge' => x >= lo,
      'le' => x <= lo,
      _ => true,
    };
    return ok ? null : msg('„$t“ ist nicht zulässig.');
  }

  /// Teile dieser Regel, die nach Abzug des Rechtecks übrig bleiben.
  List<DataValidation> minus(int x1, int y1, int x2, int y2) {
    if (!overlaps(x1, y1, x2, y2)) return [this];
    final out = <DataValidation>[];
    if (r1 < y1) out.add(copyAt(c1, r1, c2, y1 - 1));
    if (r2 > y2) out.add(copyAt(c1, y2 + 1, c2, r2));
    final top = r1 > y1 ? r1 : y1;
    final bot = r2 < y2 ? r2 : y2;
    if (c1 < x1) out.add(copyAt(c1, top, x1 - 1, bot));
    if (c2 > x2) out.add(copyAt(x2 + 1, top, c2, bot));
    return out;
  }

  Map<String, dynamic> toJson() => {
    'r': [c1, r1, c2, r2],
    'k': kind,
    if (op != 'between') 'o': op,
    if (a.isNotEmpty) 'a': a,
    if (b.isNotEmpty) 'b': b,
    if (!allowBlank) 'nb': 1,
    if (!stop) 'w': 1,
    if (message.isNotEmpty) 'm': message,
  };

  static DataValidation? fromJson(Map<String, dynamic> j) {
    final r = j['r'];
    if (r is! List || r.length != 4) return null;
    final l = [for (final e in r) (e as num).toInt()];
    if (l[0] < 0 || l[1] < 0 || l[2] < l[0] || l[3] < l[1]) return null;
    final k = j['k'];
    if (k is! String || !kindNames.containsKey(k)) return null;
    final o = j['o'];
    return DataValidation(
      c1: l[0],
      r1: l[1],
      c2: l[2],
      r2: l[3],
      kind: k,
      op: o is String && opNames.containsKey(o) ? o : 'between',
      a: (j['a'] as String?) ?? '',
      b: (j['b'] as String?) ?? '',
      allowBlank: j['nb'] != 1,
      stop: j['w'] != 1,
      message: (j['m'] as String?) ?? '',
    );
  }
}
