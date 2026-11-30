import 'dart:math' as math;

import 'package:saber/data/sheet/sheet_format.dart';

// ---------------------------------------------------------------- Bezüge

String colNameOf(int c) {
  var n = c + 1;
  var s = '';
  while (n > 0) {
    final m = (n - 1) % 26;
    s = String.fromCharCode(65 + m) + s;
    n = (n - 1) ~/ 26;
  }
  return s;
}

int colIndexOf(String letters) {
  var r = 0;
  for (final u in letters.toUpperCase().codeUnits) {
    r = r * 26 + (u - 64);
  }
  return r - 1;
}

const maxSheetCols = 16384;
const maxSheetRows = 1048576;

String cellName(int col, int row) => '${colNameOf(col)}${row + 1}';

final _refRe = RegExp(r'^(\$?)([A-Za-z]{1,3})(\$?)(\d+)$');

/// Zellbezug aus Text wie `$B$7`; sonst null.
({int col, int row, bool absCol, bool absRow})? parseCellRef(String word) {
  final m = _refRe.firstMatch(word);
  if (m == null) return null;
  final col = colIndexOf(m.group(2)!);
  final row = (int.tryParse(m.group(4)!) ?? 0) - 1;
  if (col < 0 || col >= maxSheetCols || row < 0 || row >= maxSheetRows) {
    return null;
  }
  return (col: col, row: row, absCol: m.group(1) == r'$', absRow: m.group(3) == r'$');
}

String quoteSheetName(String n) {
  final plain = RegExp(r'^[\p{L}_][\p{L}\p{N}_]*$', unicode: true).hasMatch(n);
  final looksLikeRef = RegExp(r'^[A-Za-z]{1,3}\d+$').hasMatch(n);
  if (plain && !looksLikeRef) return n;
  return "'${n.replaceAll("'", "''")}'";
}

// ------------------------------------------------------------------- AST

abstract class Node {
  const Node();
}

class NumNode extends Node {
  const NumNode(this.v);
  final double v;
}

class StrNode extends Node {
  const StrNode(this.v);
  final String v;
}

class BoolNode extends Node {
  const BoolNode(this.v);
  final bool v;
}

class ErrNode extends Node {
  const ErrNode(this.err);
  final SheetError err;
}

class EmptyNode extends Node {
  const EmptyNode();
}

class NameNode extends Node {
  const NameNode(this.name);
  final String name;
}

class ParenNode extends Node {
  const ParenNode(this.e);
  final Node e;
}

class RefNode extends Node {
  const RefNode(
    this.col,
    this.row, {
    this.sheet,
    this.absCol = false,
    this.absRow = false,
  });
  final int col, row;
  final String? sheet;
  final bool absCol, absRow;

  RefNode withSheet(String? s) =>
      RefNode(col, row, sheet: s, absCol: absCol, absRow: absRow);
}

class RangeNode extends Node {
  const RangeNode(this.a, this.b);
  final RefNode a, b;
}

class UnaryNode extends Node {
  const UnaryNode(this.op, this.e);
  final String op;
  final Node e;
}

class PercentNode extends Node {
  const PercentNode(this.e);
  final Node e;
}

class BinaryNode extends Node {
  const BinaryNode(this.op, this.l, this.r);
  final String op;
  final Node l, r;
}

class CallNode extends Node {
  const CallNode(this.name, this.args);
  final String name;
  final List<Node> args;
}

// -------------------------------------------------- Funktionsnamen (de/en)

/// Deutsche Namen -> interne (englische) Namen. Englische Namen werden in der
/// deutschen Eingabe ebenfalls verstanden.
const Map<String, String> _deToEn = {
  'SUMME': 'SUM',
  'MITTELWERT': 'AVERAGE',
  'ANZAHL': 'COUNT',
  'ANZAHL2': 'COUNTA',
  'RUNDEN': 'ROUND',
  'AUFRUNDEN': 'ROUNDUP',
  'ABRUNDEN': 'ROUNDDOWN',
  'GANZZAHL': 'INT',
  'WURZEL': 'SQRT',
  'POTENZ': 'POWER',
  'REST': 'MOD',
  'WENN': 'IF',
  'UND': 'AND',
  'ODER': 'OR',
  'NICHT': 'NOT',
  'WENNFEHLER': 'IFERROR',
  'SUMMEWENN': 'SUMIF',
  'ZÄHLENWENN': 'COUNTIF',
  'ZAEHLENWENN': 'COUNTIF',
  'MITTELWERTWENN': 'AVERAGEIF',
  'HEUTE': 'TODAY',
  'JETZT': 'NOW',
  'VERKETTEN': 'CONCATENATE',
  'LÄNGE': 'LEN',
  'LAENGE': 'LEN',
  'GROSS': 'UPPER',
  'KLEIN': 'LOWER',
  'PRODUKT': 'PRODUCT',
  'SVERWEIS': 'VLOOKUP',
  'WVERWEIS': 'HLOOKUP',
  'XVERWEIS': 'XLOOKUP',
  'VERGLEICH': 'MATCH',
  'WAHL': 'CHOOSE',
  'WENNS': 'IFS',
  'SUMMEWENNS': 'SUMIFS',
  'ZÄHLENWENNS': 'COUNTIFS',
  'ZAEHLENWENNS': 'COUNTIFS',
  'MITTELWERTWENNS': 'AVERAGEIFS',
  'KGRÖSSTE': 'LARGE',
  'KGROESSTE': 'LARGE',
  'KKLEINSTE': 'SMALL',
  'RANG': 'RANK',
  'VORZEICHEN': 'SIGN',
  'WECHSELN': 'SUBSTITUTE',
  'FINDEN': 'FIND',
  'SUCHEN': 'SEARCH',
  'WERT': 'VALUE',
  'WIEDERHOLEN': 'REPT',
  'TEXTVERKETTEN': 'TEXTJOIN',
  'WOCHENTAG': 'WEEKDAY',
  'EDATUM': 'EDATE',
  'MONATSENDE': 'EOMONTH',
  'TAGE': 'DAYS',
  'RMZ': 'PMT',
  'BW': 'PV',
  'ZW': 'FV',
  'ZZR': 'NPER',
  'ZINS': 'RATE',
  'ZINSZ': 'IPMT',
  'KAPZ': 'PPMT',
  'NBW': 'NPV',
  'ISTLEER': 'ISBLANK',
  'ISTZAHL': 'ISNUMBER',
  'ISTTEXT': 'ISTEXT',
  'ISTFEHLER': 'ISERROR',
  'LINKS': 'LEFT',
  'RECHTS': 'RIGHT',
  'TEIL': 'MID',
  'GLÄTTEN': 'TRIM',
  'GLAETTEN': 'TRIM',
  'DATUM': 'DATE',
  'JAHR': 'YEAR',
  'MONAT': 'MONTH',
  'TAG': 'DAY',
  'SUMMENPRODUKT': 'SUMPRODUCT',
  'WAHR': 'TRUE',
  'FALSCH': 'FALSE',
};

final Map<String, String> _enToDe = () {
  final m = <String, String>{};
  for (final e in _deToEn.entries) {
    if (e.key.contains('AE')) continue;
    m[e.value] = e.key;
  }
  return m;
}();

/// Alle Funktionen (deutsch) für die Einfügehilfe, mit Kurzbeschreibung.
const List<(String, String)> sheetFunctionHelp = [
  ('SUMME', 'SUMME(Bereich; …) addiert Zahlen'),
  ('MITTELWERT', 'MITTELWERT(Bereich; …) Durchschnitt'),
  ('MIN', 'MIN(Bereich; …) kleinster Wert'),
  ('MAX', 'MAX(Bereich; …) größter Wert'),
  ('ANZAHL', 'ANZAHL(Bereich; …) zählt Zahlen'),
  ('ANZAHL2', 'ANZAHL2(Bereich; …) zählt nicht leere Zellen'),
  ('RUNDEN', 'RUNDEN(Zahl; Stellen)'),
  ('AUFRUNDEN', 'AUFRUNDEN(Zahl; Stellen)'),
  ('ABRUNDEN', 'ABRUNDEN(Zahl; Stellen)'),
  ('GANZZAHL', 'GANZZAHL(Zahl) rundet nach unten'),
  ('ABS', 'ABS(Zahl) Betrag'),
  ('WURZEL', 'WURZEL(Zahl)'),
  ('POTENZ', 'POTENZ(Basis; Exponent)'),
  ('REST', 'REST(Zahl; Divisor)'),
  ('PRODUKT', 'PRODUKT(Bereich; …) multipliziert'),
  ('MEDIAN', 'MEDIAN(Bereich; …)'),
  ('WENN', 'WENN(Prüfung; Dann; Sonst)'),
  ('UND', 'UND(Wahr1; Wahr2; …)'),
  ('ODER', 'ODER(Wahr1; Wahr2; …)'),
  ('NICHT', 'NICHT(Wahrheitswert)'),
  ('WENNFEHLER', 'WENNFEHLER(Wert; Ersatz)'),
  ('SUMMEWENN', 'SUMMEWENN(Bereich; Kriterium; Summenbereich)'),
  ('ZÄHLENWENN', 'ZÄHLENWENN(Bereich; Kriterium)'),
  ('MITTELWERTWENN', 'MITTELWERTWENN(Bereich; Kriterium; Mittelwertbereich)'),
  ('SVERWEIS', 'SVERWEIS(Suchkriterium; Matrix; Spalte; Bereich_Verweis)'),
  ('INDEX', 'INDEX(Matrix; Zeile; Spalte)'),
  ('SUMMENPRODUKT', 'SUMMENPRODUKT(Bereich1; Bereich2; …)'),
  ('HEUTE', 'HEUTE() aktuelles Datum'),
  ('JETZT', 'JETZT() Datum und Uhrzeit'),
  ('DATUM', 'DATUM(Jahr; Monat; Tag)'),
  ('JAHR', 'JAHR(Datum)'),
  ('MONAT', 'MONAT(Datum)'),
  ('TAG', 'TAG(Datum)'),
  ('TEXT', 'TEXT(Wert; "0,00")'),
  ('VERKETTEN', 'VERKETTEN(Text1; Text2; …)'),
  ('LÄNGE', 'LÄNGE(Text)'),
  ('LINKS', 'LINKS(Text; Anzahl)'),
  ('RECHTS', 'RECHTS(Text; Anzahl)'),
  ('TEIL', 'TEIL(Text; Start; Anzahl)'),
  ('GROSS', 'GROSS(Text)'),
  ('KLEIN', 'KLEIN(Text)'),
  ('GLÄTTEN', 'GLÄTTEN(Text)'),
  ('ISTLEER', 'ISTLEER(Zelle)'),
  ('ISTZAHL', 'ISTZAHL(Wert)'),
  ('ISTTEXT', 'ISTTEXT(Wert)'),
  ('ISTFEHLER', 'ISTFEHLER(Wert)'),
  ('PI', 'PI()'),
  ('SUMMEWENNS', 'SUMMEWENNS(Summenbereich; Bereich1; Kriterium1; …)'),
  ('ZÄHLENWENNS', 'ZÄHLENWENNS(Bereich1; Kriterium1; …)'),
  ('MITTELWERTWENNS', 'MITTELWERTWENNS(Mittelwertbereich; Bereich1; Kriterium1; …)'),
  ('WENNS', 'WENNS(Prüfung1; Wert1; Prüfung2; Wert2; …)'),
  ('WAHL', 'WAHL(Index; Wert1; Wert2; …)'),
  ('WVERWEIS', 'WVERWEIS(Suchkriterium; Matrix; Zeile; Bereich_Verweis)'),
  ('VERGLEICH', 'VERGLEICH(Suchkriterium; Bereich; Typ) Position'),
  ('XVERWEIS', 'XVERWEIS(Suchkriterium; Suchbereich; Rückgabebereich; Wenn_nicht_gefunden)'),
  ('KGRÖSSTE', 'KGRÖSSTE(Bereich; k)'),
  ('KKLEINSTE', 'KKLEINSTE(Bereich; k)'),
  ('RANG', 'RANG(Wert; Bereich; Reihenfolge)'),
  ('VORZEICHEN', 'VORZEICHEN(Zahl)'),
  ('EXP', 'EXP(Zahl)'),
  ('LN', 'LN(Zahl)'),
  ('LOG', 'LOG(Zahl; Basis)'),
  ('WECHSELN', 'WECHSELN(Text; Alt; Neu; Nr)'),
  ('FINDEN', 'FINDEN(Suchtext; Text; Start) mit Groß/Klein'),
  ('SUCHEN', 'SUCHEN(Suchtext; Text; Start) ohne Groß/Klein'),
  ('WERT', 'WERT(Text) Text in Zahl'),
  ('WIEDERHOLEN', 'WIEDERHOLEN(Text; Anzahl)'),
  ('TEXTVERKETTEN', 'TEXTVERKETTEN(Trenner; Leere_ignorieren; Text1; …)'),
  ('WOCHENTAG', 'WOCHENTAG(Datum; Typ)'),
  ('EDATUM', 'EDATUM(Datum; Monate)'),
  ('MONATSENDE', 'MONATSENDE(Datum; Monate)'),
  ('TAGE', 'TAGE(Enddatum; Startdatum)'),
  ('RMZ', 'RMZ(Zins; Zzr; Bw; Zw; Typ) Rate'),
  ('BW', 'BW(Zins; Zzr; Rmz; Zw; Typ) Barwert'),
  ('ZW', 'ZW(Zins; Zzr; Rmz; Bw; Typ) Endwert'),
  ('ZZR', 'ZZR(Zins; Rmz; Bw; Zw; Typ) Laufzeit'),
  ('ZINS', 'ZINS(Zzr; Rmz; Bw; Zw; Typ; Schätzwert)'),
  ('ZINSZ', 'ZINSZ(Zins; Zr; Zzr; Bw; Zw; Typ) Zinsanteil'),
  ('KAPZ', 'KAPZ(Zins; Zr; Zzr; Bw; Zw; Typ) Tilgungsanteil'),
  ('NBW', 'NBW(Zins; Wert1; Wert2; …) Nettobarwert'),
];


/// Funktionen, die der Rechner kennt (interne, englische Namen).
const Set<String> sheetFunctionNames = {
  'SUM', 'AVERAGE', 'MIN', 'MAX', 'PRODUCT', 'MEDIAN', 'COUNT', 'COUNTA',
  'ROUND', 'ROUNDUP', 'ROUNDDOWN', 'INT', 'ABS', 'SQRT', 'POWER', 'MOD', 'PI',
  'IF', 'AND', 'OR', 'NOT', 'IFERROR', 'SUMIF', 'AVERAGEIF', 'COUNTIF',
  'VLOOKUP', 'INDEX', 'SUMPRODUCT', 'TODAY', 'NOW', 'DATE', 'YEAR', 'MONTH',
  'SUMIFS', 'COUNTIFS', 'AVERAGEIFS', 'IFS', 'CHOOSE', 'HLOOKUP', 'MATCH',
  'XLOOKUP', 'LARGE', 'SMALL', 'RANK', 'SIGN', 'EXP', 'LN', 'LOG', 'SUBSTITUTE',
  'FIND', 'SEARCH', 'VALUE', 'REPT', 'TEXTJOIN', 'WEEKDAY', 'EDATE', 'EOMONTH',
  'DAYS', 'PMT', 'PV', 'FV', 'NPER', 'RATE', 'IPMT', 'PPMT', 'NPV',
  'DAY', 'TEXT', 'CONCATENATE', 'LEN', 'UPPER', 'LOWER', 'TRIM', 'LEFT',
  'RIGHT', 'MID', 'ISBLANK', 'ISNUMBER', 'ISTEXT', 'ISERROR', 'TRUE', 'FALSE',
};

/// Ob alle Funktionen und Namen der Formel bekannt sind (für den Import).
bool formulaSupported(Node n) {
  if (n is NameNode) return false;
  if (n is CallNode) {
    return sheetFunctionNames.contains(n.name) && n.args.every(formulaSupported);
  }
  if (n is ParenNode) return formulaSupported(n.e);
  if (n is UnaryNode) return formulaSupported(n.e);
  if (n is PercentNode) return formulaSupported(n.e);
  if (n is BinaryNode) return formulaSupported(n.l) && formulaSupported(n.r);
  return true;
}

// ---------------------------------------------------------------- Parser

class FormulaParseException implements Exception {
  FormulaParseException(this.message);
  final String message;
  @override
  String toString() => message;
}

final _identStart = RegExp(r'[\p{L}_$]', unicode: true);
final _identPart = RegExp(r'[\p{L}\p{N}_$.]', unicode: true);

class FormulaParser {
  FormulaParser._(this.src, this.english);

  final String src;
  final bool english;
  int _i = 0;

  /// Formel ohne führendes `=`. Deutsch: `;` trennt Argumente, `,` ist das
  /// Dezimalzeichen. Englisch (xlsx): `,` trennt, `.` ist das Dezimalzeichen.
  static Node parse(String text, {bool english = false}) {
    final p = FormulaParser._(text, english);
    final n = p._expr();
    p._ws();
    if (p._i < p.src.length) {
      throw FormulaParseException('Unerwartetes Zeichen „${p.src[p._i]}“');
    }
    return n;
  }

  String get _sep => english ? ',' : ';';

  void _ws() {
    while (_i < src.length) {
      final c = src[_i];
      if (c == ' ' || c == '\t' || c == '\n' || c == '\r') {
        _i++;
      } else {
        break;
      }
    }
  }

  bool _eat(String t) {
    _ws();
    if (src.startsWith(t, _i)) {
      _i += t.length;
      return true;
    }
    return false;
  }

  String _peek() {
    _ws();
    return _i < src.length ? src[_i] : '';
  }

  Node _expr() {
    var l = _concat();
    while (true) {
      _ws();
      String? op;
      for (final c in const ['<>', '<=', '>=', '=', '<', '>']) {
        if (src.startsWith(c, _i)) {
          op = c;
          break;
        }
      }
      if (op == null) return l;
      _i += op.length;
      l = BinaryNode(op, l, _concat());
    }
  }

  Node _concat() {
    var l = _add();
    while (_eat('&')) {
      l = BinaryNode('&', l, _add());
    }
    return l;
  }

  Node _add() {
    var l = _mul();
    while (true) {
      final c = _peek();
      if (c == '+' || c == '-') {
        _i++;
        l = BinaryNode(c, l, _mul());
      } else {
        return l;
      }
    }
  }

  Node _mul() {
    var l = _pow();
    while (true) {
      final c = _peek();
      if (c == '*' || c == '/') {
        _i++;
        l = BinaryNode(c, l, _pow());
      } else {
        return l;
      }
    }
  }

  Node _pow() {
    var l = _unary();
    while (_eat('^')) {
      l = BinaryNode('^', l, _unary());
    }
    return l;
  }

  Node _unary() {
    final c = _peek();
    if (c == '-') {
      _i++;
      return UnaryNode('-', _unary());
    }
    if (c == '+') {
      _i++;
      return _unary();
    }
    return _postfix();
  }

  Node _postfix() {
    var e = _primary();
    while (_peek() == '%') {
      _i++;
      e = PercentNode(e);
    }
    return e;
  }

  bool _isDigit(String c) => c.isNotEmpty && c.codeUnitAt(0) >= 48 && c.codeUnitAt(0) <= 57;

  Node _primary() {
    final c = _peek();
    if (c.isEmpty) throw FormulaParseException('Die Formel ist unvollständig');
    if (c == '(') {
      _i++;
      final e = _expr();
      if (!_eat(')')) throw FormulaParseException('Schließende Klammer fehlt');
      return ParenNode(e);
    }
    if (c == '"') return _string();
    final next = _i + 1 < src.length ? src[_i + 1] : '';
    if (_isDigit(c) || ((c == '.' || (!english && c == ',')) && _isDigit(next))) {
      return _number();
    }
    if (c == '#') return _errorLiteral();
    if (c == "'" || _identStart.hasMatch(c)) return _ident();
    throw FormulaParseException('Unerwartetes Zeichen „$c“');
  }

  Node _number() {
    final re = english
        ? RegExp(r'(?:\d+(?:\.\d+)?|\.\d+)(?:[eE][+-]?\d+)?')
        : RegExp(r'(?:\d+(?:[.,]\d+)?|[.,]\d+)(?:[eE][+-]?\d+)?');
    final m = re.matchAsPrefix(src, _i);
    if (m == null) throw FormulaParseException('Zahl erwartet');
    _i = m.end;
    final v = double.tryParse(m.group(0)!.replaceAll(',', '.'));
    if (v == null) throw FormulaParseException('Ungültige Zahl');
    return NumNode(v);
  }

  Node _string() {
    _i++;
    final b = StringBuffer();
    while (true) {
      if (_i >= src.length) throw FormulaParseException('Anführungszeichen fehlt');
      final c = src[_i];
      if (c == '"') {
        if (_i + 1 < src.length && src[_i + 1] == '"') {
          b.write('"');
          _i += 2;
          continue;
        }
        _i++;
        break;
      }
      b.write(c);
      _i++;
    }
    return StrNode(b.toString());
  }

  Node _errorLiteral() {
    final m = RegExp(
      r'#(?:DIV/0!|WERT!|BEZUG!|NAME\?|ZAHL!|NV|ZIRKEL!|FORMEL!|VALUE!|REF!|N/A|NUM!|NULL!)',
    ).matchAsPrefix(src, _i);
    if (m == null) throw FormulaParseException('Unbekannter Fehlerwert');
    _i = m.end;
    switch (m.group(0)) {
      case '#DIV/0!':
        return const ErrNode(SheetError.div0);
      case '#WERT!' || '#VALUE!':
        return const ErrNode(SheetError.value);
      case '#BEZUG!' || '#REF!':
        return const ErrNode(SheetError.ref);
      case '#NAME?':
        return const ErrNode(SheetError.name);
      case '#ZAHL!' || '#NUM!':
        return const ErrNode(SheetError.number);
      case '#ZIRKEL!':
        return const ErrNode(SheetError.circular);
      case '#FORMEL!':
        return const ErrNode(SheetError.formula);
      default:
        return const ErrNode(SheetError.na);
    }
  }

  String _word() {
    final start = _i;
    while (_i < src.length && _identPart.hasMatch(src[_i])) {
      _i++;
    }
    return src.substring(start, _i);
  }

  String _canonical(String word) {
    final up = word.toUpperCase();
    if (english) return up;
    return _deToEn[up] ?? up;
  }

  Node _ident() {
    if (src[_i] == "'") {
      _i++;
      final b = StringBuffer();
      while (true) {
        if (_i >= src.length) throw FormulaParseException('Tabellenname nicht beendet');
        final ch = src[_i];
        if (ch == "'") {
          if (_i + 1 < src.length && src[_i + 1] == "'") {
            b.write("'");
            _i += 2;
            continue;
          }
          _i++;
          break;
        }
        b.write(ch);
        _i++;
      }
      if (_i >= src.length || src[_i] != '!') {
        throw FormulaParseException('„!“ nach dem Tabellennamen erwartet');
      }
      _i++;
      return _refTail(_word(), b.toString());
    }
    final word = _word();
    if (_i < src.length && src[_i] == '!') {
      _i++;
      return _refTail(_word(), word);
    }
    if (_i < src.length && src[_i] == '(') {
      _i++;
      return CallNode(_canonical(word), _args());
    }
    final up = word.toUpperCase();
    if (up == 'WAHR' || up == 'TRUE') return const BoolNode(true);
    if (up == 'FALSCH' || up == 'FALSE') return const BoolNode(false);
    if (parseCellRef(word) != null) return _refTail(word, null);
    return NameNode(word);
  }

  List<Node> _args() {
    final args = <Node>[];
    _ws();
    if (_i < src.length && src[_i] == ')') {
      _i++;
      return args;
    }
    while (true) {
      _ws();
      if (_i >= src.length) throw FormulaParseException('Schließende Klammer fehlt');
      if (src[_i] == _sep || src[_i] == ')') {
        args.add(const EmptyNode());
      } else {
        args.add(_expr());
      }
      _ws();
      if (_i >= src.length) throw FormulaParseException('Schließende Klammer fehlt');
      if (src[_i] == _sep) {
        _i++;
        continue;
      }
      if (src[_i] == ')') {
        _i++;
        return args;
      }
      throw FormulaParseException('Unerwartetes Zeichen „${src[_i]}“');
    }
  }

  RefNode _toRef(String word, String? sheet) {
    final r = parseCellRef(word);
    if (r == null) throw FormulaParseException('Ungültiger Bezug „$word“');
    return RefNode(r.col, r.row, sheet: sheet, absCol: r.absCol, absRow: r.absRow);
  }

  Node _refTail(String word, String? sheet) {
    final a = _toRef(word, sheet);
    if (_i < src.length && src[_i] == ':') {
      _i++;
      final w2 = _word();
      return RangeNode(a, _toRef(w2, sheet));
    }
    return a;
  }
}

// ---------------------------------------------------------- Text aus AST

String _numText(double v, bool english) {
  final s = v == v.roundToDouble() && v.abs() < 1e15 ? v.toInt().toString() : v.toString();
  return english ? s : s.replaceAll('.', ',');
}

String _refText(RefNode r) {
  final sheet = r.sheet == null ? '' : '${quoteSheetName(r.sheet!)}!';
  return '$sheet${r.absCol ? r'$' : ''}${colNameOf(r.col)}${r.absRow ? r'$' : ''}${r.row + 1}';
}

/// Formel als Text (deutsch oder englisch/xlsx), ohne führendes `=`.
String formulaText(Node n, {bool english = false}) {
  final sep = english ? ',' : ';';
  String go(Node n) {
    if (n is NumNode) return _numText(n.v, english);
    if (n is StrNode) return '"${n.v.replaceAll('"', '""')}"';
    if (n is BoolNode) return english ? (n.v ? 'TRUE' : 'FALSE') : (n.v ? 'WAHR' : 'FALSCH');
    if (n is ErrNode) return n.err.code;
    if (n is EmptyNode) return '';
    if (n is NameNode) return n.name;
    if (n is ParenNode) return '(${go(n.e)})';
    if (n is RefNode) return _refText(n);
    if (n is RangeNode) {
      final b = n.b.withSheet(null);
      return '${_refText(n.a)}:${_refText(b)}';
    }
    if (n is UnaryNode) return '${n.op}${go(n.e)}';
    if (n is PercentNode) return '${go(n.e)}%';
    if (n is BinaryNode) return '${go(n.l)}${n.op}${go(n.r)}';
    if (n is CallNode) {
      final name = english ? n.name : (_enToDe[n.name] ?? n.name);
      return '$name(${n.args.map(go).join(sep)})';
    }
    return '';
  }

  return go(n);
}

/// Wendet [f] auf jeden Bezug an; `null` als Ergebnis macht daraus `#BEZUG!`.
Node mapRefs(Node n, RefNode? Function(RefNode r) f) {
  Node go(Node n) {
    if (n is RefNode) {
      final r = f(n);
      return r ?? const ErrNode(SheetError.ref);
    }
    if (n is RangeNode) {
      final a = f(n.a);
      final b = f(n.b);
      if (a == null || b == null) return const ErrNode(SheetError.ref);
      return RangeNode(a, b);
    }
    if (n is ParenNode) return ParenNode(go(n.e));
    if (n is UnaryNode) return UnaryNode(n.op, go(n.e));
    if (n is PercentNode) return PercentNode(go(n.e));
    if (n is BinaryNode) return BinaryNode(n.op, go(n.l), go(n.r));
    if (n is CallNode) return CallNode(n.name, [for (final a in n.args) go(a)]);
    return n;
  }

  return go(n);
}

/// Verschiebt die relativen Bezüge (Kopieren, Ausfüllen).
Node shiftFormula(Node n, int dc, int dr) => mapRefs(n, (r) {
  final c = r.absCol ? r.col : r.col + dc;
  final w = r.absRow ? r.row : r.row + dr;
  if (c < 0 || w < 0 || c >= maxSheetCols || w >= maxSheetRows) return null;
  return RefNode(c, w, sheet: r.sheet, absCol: r.absCol, absRow: r.absRow);
});

// ------------------------------------------------------------ Auswertung

/// Ein Zellbereich als Argument.
class RangeVal {
  const RangeVal(this.sheet, this.c1, this.r1, this.c2, this.r2);
  final int sheet, c1, r1, c2, r2;
  int get rows => r2 - r1 + 1;
  int get cols => c2 - c1 + 1;
}

/// Was der Rechner von der Arbeitsmappe braucht.
abstract interface class EvalHost {
  int? sheetIndexByName(String name);
  Object? valueAt(int sheet, int col, int row);
  int maxRow(int sheet);
  int maxCol(int sheet);
  DateTime now();
}

class EvalCtx {
  const EvalCtx(this.host, this.sheet);
  final EvalHost host;
  final int sheet;
}

class SheetEx implements Exception {
  SheetEx(this.err);
  final SheetError err;
}

double _num(Object? v) {
  if (v == null) return 0;
  if (v is double) return v;
  if (v is bool) return v ? 1 : 0;
  if (v is SheetError) throw SheetEx(v);
  if (v is String) {
    final p = parseNumber(v);
    if (p == null) throw SheetEx(SheetError.value);
    return p;
  }
  throw SheetEx(SheetError.value);
}

String _str(Object? v) {
  if (v == null) return '';
  if (v is String) return v;
  if (v is double) return formatGeneral(v);
  if (v is bool) return v ? 'WAHR' : 'FALSCH';
  if (v is SheetError) throw SheetEx(v);
  throw SheetEx(SheetError.value);
}

bool _bool(Object? v) {
  if (v == null) return false;
  if (v is bool) return v;
  if (v is double) return v != 0;
  if (v is SheetError) throw SheetEx(v);
  if (v is String) {
    final u = v.toUpperCase();
    if (u == 'WAHR' || u == 'TRUE') return true;
    if (u == 'FALSCH' || u == 'FALSE') return false;
  }
  throw SheetEx(SheetError.value);
}

int _rank(Object? v) => v is double ? 1 : (v is String ? 2 : 3);

int _compare(Object? a, Object? b) {
  if (a is SheetError) throw SheetEx(a);
  if (b is SheetError) throw SheetEx(b);
  var x = a;
  var y = b;
  if (x == null) x = (y is String) ? '' : (y is bool ? false : 0.0);
  if (y == null) y = (x is String) ? '' : (x is bool ? false : 0.0);
  final rx = _rank(x);
  final ry = _rank(y);
  if (rx != ry) return rx.compareTo(ry);
  if (x is double && y is double) return x.compareTo(y);
  if (x is String && y is String) return x.toLowerCase().compareTo(y.toLowerCase());
  if (x is bool && y is bool) return (x ? 1 : 0).compareTo(y ? 1 : 0);
  return 0;
}

Object? _scalar(Object? v, EvalCtx x) {
  if (v is RangeVal) {
    if (v.rows == 1 && v.cols == 1) return x.host.valueAt(v.sheet, v.c1, v.r1);
    throw SheetEx(SheetError.value);
  }
  return v;
}

int _sheetOf(RefNode r, EvalCtx x) {
  if (r.sheet == null) return x.sheet;
  final i = x.host.sheetIndexByName(r.sheet!);
  if (i == null) throw SheetEx(SheetError.ref);
  return i;
}

/// Wertet [n] aus; Fehler als [SheetEx]. Das Ergebnis ist null, double,
/// String, bool, [SheetError] (als Zellwert) oder [RangeVal].
Object? evalNode(Node n, EvalCtx x) {
  if (n is NumNode) return n.v;
  if (n is StrNode) return n.v;
  if (n is BoolNode) return n.v;
  if (n is ErrNode) throw SheetEx(n.err);
  if (n is EmptyNode) return null;
  if (n is NameNode) throw SheetEx(SheetError.name);
  if (n is ParenNode) return evalNode(n.e, x);
  if (n is RefNode) return x.host.valueAt(_sheetOf(n, x), n.col, n.row);
  if (n is RangeNode) {
    final si = _sheetOf(n.a, x);
    return RangeVal(
      si,
      math.min(n.a.col, n.b.col),
      math.min(n.a.row, n.b.row),
      math.max(n.a.col, n.b.col),
      math.max(n.a.row, n.b.row),
    );
  }
  if (n is UnaryNode) return -_num(_scalar(evalNode(n.e, x), x));
  if (n is PercentNode) return _num(_scalar(evalNode(n.e, x), x)) / 100;
  if (n is BinaryNode) return _binary(n, x);
  if (n is CallNode) return _call(n, x);
  throw SheetEx(SheetError.formula);
}

Object? _binary(BinaryNode n, EvalCtx x) {
  final a = _scalar(evalNode(n.l, x), x);
  final b = _scalar(evalNode(n.r, x), x);
  switch (n.op) {
    case '&':
      return _str(a) + _str(b);
    case '=':
      return _compare(a, b) == 0;
    case '<>':
      return _compare(a, b) != 0;
    case '<':
      return _compare(a, b) < 0;
    case '>':
      return _compare(a, b) > 0;
    case '<=':
      return _compare(a, b) <= 0;
    case '>=':
      return _compare(a, b) >= 0;
  }
  final p = _num(a);
  final q = _num(b);
  double r;
  switch (n.op) {
    case '+':
      r = p + q;
    case '-':
      r = p - q;
    case '*':
      r = p * q;
    case '/':
      if (q == 0) throw SheetEx(SheetError.div0);
      r = p / q;
    case '^':
      r = math.pow(p, q).toDouble();
    default:
      throw SheetEx(SheetError.formula);
  }
  if (r.isNaN || r.isInfinite) throw SheetEx(SheetError.number);
  return r;
}

Iterable<Object?> _cells(RangeVal r, EvalHost h) sync* {
  final mr = math.min(r.r2, h.maxRow(r.sheet));
  final mc = math.min(r.c2, h.maxCol(r.sheet));
  for (var row = r.r1; row <= mr; row++) {
    for (var col = r.c1; col <= mc; col++) {
      yield h.valueAt(r.sheet, col, row);
    }
  }
}

/// Zahlen aus Argumenten (Bereiche: nur Zahlenzellen; Einzelwerte: umgewandelt).
List<double> _numbers(List<Object?> vals, EvalCtx x) {
  final out = <double>[];
  for (final v in vals) {
    if (v is RangeVal) {
      for (final c in _cells(v, x.host)) {
        if (c is SheetError) throw SheetEx(c);
        if (c is double) out.add(c);
      }
    } else if (v == null) {
      continue;
    } else {
      out.add(_num(v));
    }
  }
  return out;
}

bool Function(Object?) _criteria(Object? c) {
  if (c is String) {
    var op = '=';
    var rest = c;
    for (final o in const ['<>', '<=', '>=', '=', '<', '>']) {
      if (c.startsWith(o)) {
        op = o;
        rest = c.substring(o.length);
        break;
      }
    }
    final nrest = parseNumber(rest);
    bool test(int cmp) => switch (op) {
      '=' => cmp == 0,
      '<>' => cmp != 0,
      '<' => cmp < 0,
      '>' => cmp > 0,
      '<=' => cmp <= 0,
      _ => cmp >= 0,
    };
    if (nrest != null) {
      return (v) {
        if (v is double) return test(v.compareTo(nrest));
        return op == '<>';
      };
    }
    final re = RegExp(
      '^${RegExp.escape(rest).replaceAll(r'\*', '.*').replaceAll(r'\?', '.')}\$',
      caseSensitive: false,
    );
    return (v) {
      final s = v is String ? v : (v == null ? '' : null);
      if (op == '=') return s != null && re.hasMatch(s);
      if (op == '<>') return s == null || !re.hasMatch(s);
      if (s == null) return false;
      return test(s.toLowerCase().compareTo(rest.toLowerCase()));
    };
  }
  if (c is double) return (v) => v is double && v == c;
  if (c is bool) return (v) => v is bool && v == c;
  return (v) => v == null;
}

String _textFormat(double v, String f) {
  final lower = f.toLowerCase();
  if (RegExp(r'jj|yy|tt|dd').hasMatch(lower)) {
    if (v < 0 || v > 2958465) throw SheetEx(SheetError.number);
    final d = serialToDate(v);
    String two(int n) => n.toString().padLeft(2, '0');
    return f.replaceAllMapped(
      RegExp(r'jjjj|yyyy|jj|yy|mm|tt|dd|t|d|m', caseSensitive: false),
      (m) {
        switch (m.group(0)!.toLowerCase()) {
          case 'jjjj' || 'yyyy':
            return d.year.toString().padLeft(4, '0');
          case 'jj' || 'yy':
            return two(d.year % 100);
          case 'mm':
            return two(d.month);
          case 'tt' || 'dd':
            return two(d.day);
          case 't' || 'd':
            return '${d.day}';
          default:
            return '${d.month}';
        }
      },
    );
  }
  final firstDigit = f.indexOf(RegExp(r'[0#]'));
  if (firstDigit < 0) return f;
  var lastDigit = firstDigit;
  for (var i = firstDigit; i < f.length; i++) {
    if ('0#.,%'.contains(f[i])) lastDigit = i;
  }
  final prefix = f.substring(0, firstDigit);
  final suffix = f.substring(lastDigit + 1);
  final core = f.substring(firstDigit, lastDigit + 1);
  final percent = core.contains('%');
  final comma = core.indexOf(',');
  final dec = comma < 0 ? 0 : core.substring(comma + 1).replaceAll('%', '').length;
  final intPart = comma < 0 ? core : core.substring(0, comma);
  final thousands = intPart.contains('.');
  final out = formatFixed(percent ? v * 100 : v, dec, thousands: thousands);
  return '$prefix$out${percent ? '%' : ''}$suffix';
}

Object? _call(CallNode n, EvalCtx x) {
  final args = n.args;
  void need(int lo, [int? hi]) {
    if (args.length < lo || (hi != null && args.length > hi)) {
      throw SheetEx(SheetError.value);
    }
  }

  Object? av(int i) => i < args.length ? evalNode(args[i], x) : null;
  Object? sv(int i) => _scalar(av(i), x);
  double nv(int i) => _num(sv(i));
  bool has(int i) => i < args.length && args[i] is! EmptyNode;
  List<Object?> all() => [for (final a in args) evalNode(a, x)];
  RangeVal rv(int i) {
    final v = av(i);
    if (v is RangeVal) return v;
    throw SheetEx(SheetError.value);
  }

  double ok(double r) {
    if (r.isNaN || r.isInfinite) throw SheetEx(SheetError.number);
    return r;
  }

  switch (n.name) {
    case 'SUM':
      need(1);
      return _numbers(all(), x).fold<double>(0, (a, b) => a + b);
    case 'AVERAGE':
      need(1);
      final l = _numbers(all(), x);
      if (l.isEmpty) throw SheetEx(SheetError.div0);
      return l.fold<double>(0, (a, b) => a + b) / l.length;
    case 'MIN':
      need(1);
      final l = _numbers(all(), x);
      return l.isEmpty ? 0.0 : l.reduce(math.min);
    case 'MAX':
      need(1);
      final l = _numbers(all(), x);
      return l.isEmpty ? 0.0 : l.reduce(math.max);
    case 'PRODUCT':
      need(1);
      final l = _numbers(all(), x);
      return l.isEmpty ? 0.0 : ok(l.fold<double>(1, (a, b) => a * b));
    case 'MEDIAN':
      need(1);
      final l = _numbers(all(), x)..sort();
      if (l.isEmpty) throw SheetEx(SheetError.number);
      final m = l.length ~/ 2;
      return l.length.isOdd ? l[m] : (l[m - 1] + l[m]) / 2;
    case 'COUNT':
      need(1);
      var c = 0;
      for (final v in all()) {
        if (v is RangeVal) {
          for (final e in _cells(v, x.host)) {
            if (e is double) c++;
          }
        } else if (v is double || v is bool || (v is String && parseNumber(v) != null)) {
          c++;
        }
      }
      return c.toDouble();
    case 'COUNTA':
      need(1);
      var c = 0;
      for (final v in all()) {
        if (v is RangeVal) {
          for (final e in _cells(v, x.host)) {
            if (e != null) c++;
          }
        } else if (v != null) {
          c++;
        }
      }
      return c.toDouble();
    case 'ROUND':
      need(1, 2);
      return roundTo(nv(0), has(1) ? nv(1).truncate() : 0);
    case 'ROUNDUP' || 'ROUNDDOWN':
      need(1, 2);
      final d = has(1) ? nv(1).truncate() : 0;
      final v = nv(0);
      final f = math.pow(10, d).toDouble();
      final s = round15(v.abs() * f);
      final r = (n.name == 'ROUNDUP' ? s.ceilToDouble() : s.floorToDouble()) / f;
      return v < 0 ? -r : r;
    case 'INT':
      need(1, 1);
      return nv(0).floorToDouble();
    case 'ABS':
      need(1, 1);
      return nv(0).abs();
    case 'SQRT':
      need(1, 1);
      final v = nv(0);
      if (v < 0) throw SheetEx(SheetError.number);
      return math.sqrt(v);
    case 'POWER':
      need(2, 2);
      return ok(math.pow(nv(0), nv(1)).toDouble());
    case 'MOD':
      need(2, 2);
      final a = nv(0);
      final b = nv(1);
      if (b == 0) throw SheetEx(SheetError.div0);
      return a - b * (a / b).floorToDouble();
    case 'PI':
      return math.pi;
    case 'IF':
      need(2, 3);
      if (_bool(sv(0))) return has(1) ? sv(1) : 0.0;
      return args.length > 2 ? (has(2) ? sv(2) : 0.0) : false;
    case 'AND' || 'OR':
      need(1);
      final isAnd = n.name == 'AND';
      var res = isAnd;
      for (final v in all()) {
        if (v is RangeVal) {
          for (final e in _cells(v, x.host)) {
            if (e == null || e is String) continue;
            final b = _bool(e);
            res = isAnd ? (res && b) : (res || b);
          }
        } else {
          final b = _bool(v);
          res = isAnd ? (res && b) : (res || b);
        }
      }
      return res;
    case 'NOT':
      need(1, 1);
      return !_bool(sv(0));
    case 'IFERROR':
      need(2, 2);
      try {
        final v = sv(0);
        if (v is SheetError) return sv(1);
        return v;
      } on SheetEx {
        return sv(1);
      }
    case 'SUMIF' || 'AVERAGEIF':
      need(2, 3);
      final r = rv(0);
      final test = _criteria(sv(1));
      final sum = has(2) ? rv(2) : r;
      var total = 0.0;
      var count = 0;
      final mr = math.min(r.r2, x.host.maxRow(r.sheet));
      final mc = math.min(r.c2, x.host.maxCol(r.sheet));
      for (var row = r.r1; row <= mr; row++) {
        for (var col = r.c1; col <= mc; col++) {
          if (test(x.host.valueAt(r.sheet, col, row))) {
            final v = x.host.valueAt(sum.sheet, sum.c1 + col - r.c1, sum.r1 + row - r.r1);
            if (v is SheetError) throw SheetEx(v);
            if (v is double) {
              total += v;
              count++;
            }
          }
        }
      }
      if (n.name == 'SUMIF') return total;
      if (count == 0) throw SheetEx(SheetError.div0);
      return total / count;
    case 'COUNTIF':
      need(2, 2);
      final r = rv(0);
      final test = _criteria(sv(1));
      var c = 0;
      for (final v in _cells(r, x.host)) {
        if (test(v)) c++;
      }
      return c.toDouble();
    case 'VLOOKUP':
      need(3, 4);
      final key = sv(0);
      final r = rv(1);
      final col = nv(2).truncate();
      if (col < 1 || col > r.cols) throw SheetEx(SheetError.ref);
      final exact = has(3) && !_bool(sv(3));
      final last = math.min(r.r2, x.host.maxRow(r.sheet));
      int? hit;
      for (var row = r.r1; row <= last; row++) {
        final v = x.host.valueAt(r.sheet, r.c1, row);
        if (v is SheetError) continue;
        if (exact) {
          if (v != null && _rank(v) == _rank(key) && _compare(v, key) == 0) {
            hit = row;
            break;
          }
        } else {
          if (v == null || _rank(v) != _rank(key)) continue;
          if (_compare(v, key) <= 0) {
            hit = row;
          } else {
            break;
          }
        }
      }
      if (hit == null) throw SheetEx(SheetError.na);
      final res = x.host.valueAt(r.sheet, r.c1 + col - 1, hit);
      if (res is SheetError) throw SheetEx(res);
      return res ?? 0.0;
    case 'INDEX':
      need(2, 3);
      final r = rv(0);
      final row = nv(1).truncate();
      final col = has(2) ? nv(2).truncate() : 1;
      final rr = (r.rows == 1 && !has(2)) ? 1 : row;
      final cc = (r.rows == 1 && !has(2)) ? row : col;
      if (rr < 1 || cc < 1 || rr > r.rows || cc > r.cols) throw SheetEx(SheetError.ref);
      final v = x.host.valueAt(r.sheet, r.c1 + cc - 1, r.r1 + rr - 1);
      if (v is SheetError) throw SheetEx(v);
      return v ?? 0.0;
    case 'SUMPRODUCT':
      need(1);
      final rs = [for (var i = 0; i < args.length; i++) rv(i)];
      final h = rs.first.rows;
      final w = rs.first.cols;
      for (final r in rs) {
        if (r.rows != h || r.cols != w) throw SheetEx(SheetError.value);
      }
      var total = 0.0;
      for (var dr = 0; dr < h; dr++) {
        for (var dc = 0; dc < w; dc++) {
          var p = 1.0;
          for (final r in rs) {
            final v = x.host.valueAt(r.sheet, r.c1 + dc, r.r1 + dr);
            if (v is SheetError) throw SheetEx(v);
            p *= v is double ? v : 0.0;
          }
          total += p;
        }
      }
      return total;
    case 'SUMIFS' || 'AVERAGEIFS' || 'COUNTIFS':
      final isCount = n.name == 'COUNTIFS';
      need(isCount ? 2 : 3);
      final first = isCount ? 0 : 1;
      if ((args.length - first).isOdd) throw SheetEx(SheetError.value);
      final base = rv(0);
      final crit = <(RangeVal, bool Function(Object?))>[];
      for (var i = first; i < args.length; i += 2) {
        final r = rv(i);
        if (r.rows != base.rows || r.cols != base.cols) throw SheetEx(SheetError.value);
        crit.add((r, _criteria(sv(i + 1))));
      }
      final h = math.min(base.rows, math.max(0, x.host.maxRow(base.sheet) - base.r1 + 1));
      var total = 0.0;
      var count = 0;
      for (var dr = 0; dr < h; dr++) {
        for (var dc = 0; dc < base.cols; dc++) {
          var match = true;
          for (final (r, t) in crit) {
            if (!t(x.host.valueAt(r.sheet, r.c1 + dc, r.r1 + dr))) {
              match = false;
              break;
            }
          }
          if (!match) continue;
          if (isCount) {
            count++;
            continue;
          }
          final v = x.host.valueAt(base.sheet, base.c1 + dc, base.r1 + dr);
          if (v is SheetError) throw SheetEx(v);
          if (v is double) {
            total += v;
            count++;
          }
        }
      }
      if (isCount) return count.toDouble();
      if (n.name == 'SUMIFS') return total;
      if (count == 0) throw SheetEx(SheetError.div0);
      return total / count;
    case 'IFS':
      need(2);
      if (args.length.isOdd) throw SheetEx(SheetError.value);
      for (var i = 0; i < args.length; i += 2) {
        if (_bool(sv(i))) return sv(i + 1);
      }
      throw SheetEx(SheetError.na);
    case 'CHOOSE':
      need(2);
      final k = nv(0).truncate();
      if (k < 1 || k >= args.length) throw SheetEx(SheetError.value);
      return sv(k);
    case 'HLOOKUP':
      need(3, 4);
      final key = sv(0);
      final r = rv(1);
      final rowIdx = nv(2).truncate();
      if (rowIdx < 1 || rowIdx > r.rows) throw SheetEx(SheetError.ref);
      final exact = has(3) && !_bool(sv(3));
      final lastCol = math.min(r.c2, x.host.maxCol(r.sheet));
      int? hit;
      for (var col = r.c1; col <= lastCol; col++) {
        final v = x.host.valueAt(r.sheet, col, r.r1);
        if (v is SheetError) continue;
        if (exact) {
          if (v != null && _rank(v) == _rank(key) && _compare(v, key) == 0) {
            hit = col;
            break;
          }
        } else {
          if (v == null || _rank(v) != _rank(key)) continue;
          if (_compare(v, key) <= 0) {
            hit = col;
          } else {
            break;
          }
        }
      }
      if (hit == null) throw SheetEx(SheetError.na);
      final res = x.host.valueAt(r.sheet, hit, r.r1 + rowIdx - 1);
      if (res is SheetError) throw SheetEx(res);
      return res ?? 0.0;
    case 'MATCH':
      need(2, 3);
      final key = sv(0);
      final r = rv(1);
      if (r.rows != 1 && r.cols != 1) throw SheetEx(SheetError.na);
      final mode = has(2) ? nv(2).truncate() : 1;
      final items = _cells(r, x.host).toList();
      int? hit;
      for (var i = 0; i < items.length; i++) {
        final v = items[i];
        if (v is SheetError || v == null || _rank(v) != _rank(key)) continue;
        final c = _compare(v, key);
        if (mode == 0) {
          if (c == 0) {
            hit = i;
            break;
          }
        } else if (mode > 0) {
          if (c <= 0) {
            hit = i;
          } else {
            break;
          }
        } else {
          if (c >= 0) {
            hit = i;
          } else {
            break;
          }
        }
      }
      if (hit == null) throw SheetEx(SheetError.na);
      return (hit + 1).toDouble();
    case 'XLOOKUP':
      need(3, 5);
      final key = sv(0);
      final look = rv(1);
      final ret = rv(2);
      if ((look.rows != 1 && look.cols != 1) || (ret.rows != 1 && ret.cols != 1)) {
        throw SheetEx(SheetError.value);
      }
      final mode = has(4) ? nv(4).truncate() : 0;
      final items = _cells(look, x.host).toList();
      int? hit;
      for (var i = 0; i < items.length; i++) {
        final v = items[i];
        if (v is SheetError || v == null || _rank(v) != _rank(key)) continue;
        final c = _compare(v, key);
        if (c == 0) {
          hit = i;
          break;
        }
        if (mode < 0 && c < 0 && (hit == null || _compare(v, items[hit]) > 0)) hit = i;
        if (mode > 0 && c > 0 && (hit == null || _compare(v, items[hit]) < 0)) hit = i;
      }
      if (hit == null) {
        if (has(3)) return sv(3);
        throw SheetEx(SheetError.na);
      }
      final rc = ret.rows == 1 ? ret.c1 + hit : ret.c1;
      final rr = ret.rows == 1 ? ret.r1 : ret.r1 + hit;
      if (rc > ret.c2 || rr > ret.r2) throw SheetEx(SheetError.ref);
      final res = x.host.valueAt(ret.sheet, rc, rr);
      if (res is SheetError) throw SheetEx(res);
      return res ?? 0.0;
    case 'LARGE' || 'SMALL':
      need(2, 2);
      final nums = _numbers([av(0)], x)..sort();
      final k = nv(1).truncate();
      if (k < 1 || k > nums.length) throw SheetEx(SheetError.number);
      return n.name == 'LARGE' ? nums[nums.length - k] : nums[k - 1];
    case 'RANK':
      need(2, 3);
      final v = nv(0);
      final nums = _numbers([av(1)], x);
      if (!nums.contains(v)) throw SheetEx(SheetError.na);
      final asc = has(2) && nv(2) != 0;
      final better = nums.where((e) => asc ? e < v : e > v).length;
      return (better + 1).toDouble();
    case 'SIGN':
      need(1, 1);
      final v = nv(0);
      return v > 0 ? 1.0 : (v < 0 ? -1.0 : 0.0);
    case 'EXP':
      need(1, 1);
      return ok(math.exp(nv(0)));
    case 'LN':
      need(1, 1);
      final v = nv(0);
      if (v <= 0) throw SheetEx(SheetError.number);
      return math.log(v);
    case 'LOG':
      need(1, 2);
      final v = nv(0);
      final b = has(1) ? nv(1) : 10.0;
      if (v <= 0 || b <= 0 || b == 1) throw SheetEx(SheetError.number);
      return math.log(v) / math.log(b);
    case 'SUBSTITUTE':
      need(3, 4);
      final s = _str(sv(0));
      final old = _str(sv(1));
      final neu = _str(sv(2));
      if (old.isEmpty) return s;
      if (!has(3)) return s.replaceAll(old, neu);
      final inst = nv(3).truncate();
      if (inst < 1) throw SheetEx(SheetError.value);
      var idx = -1;
      for (var i = 0; i < inst; i++) {
        idx = s.indexOf(old, idx + 1);
        if (idx < 0) return s;
      }
      return s.replaceRange(idx, idx + old.length, neu);
    case 'FIND' || 'SEARCH':
      need(2, 3);
      final what = _str(sv(0));
      final within = _str(sv(1));
      final start = has(2) ? nv(2).truncate() : 1;
      if (start < 1 || start > within.length + 1) throw SheetEx(SheetError.value);
      final i = n.name == 'FIND'
          ? within.indexOf(what, start - 1)
          : within.toLowerCase().indexOf(what.toLowerCase(), start - 1);
      if (i < 0) throw SheetEx(SheetError.value);
      return (i + 1).toDouble();
    case 'VALUE':
      need(1, 1);
      final v = sv(0);
      if (v is double) return v;
      final p = parseLiteral(_str(v)).value;
      if (p is double) return p;
      throw SheetEx(SheetError.value);
    case 'REPT':
      need(2, 2);
      final k = nv(1).truncate();
      if (k < 0 || k > 10000) throw SheetEx(SheetError.value);
      return _str(sv(0)) * k;
    case 'TEXTJOIN':
      need(3);
      final delim = _str(sv(0));
      final skip = _bool(sv(1));
      final parts = <String>[];
      for (var i = 2; i < args.length; i++) {
        final v = av(i);
        final vals = v is RangeVal ? _cells(v, x.host).toList() : [v];
        for (final e in vals) {
          if (e is SheetError) throw SheetEx(e);
          final t = _str(e);
          if (skip && t.isEmpty) continue;
          parts.add(t);
        }
      }
      return parts.join(delim);
    case 'WEEKDAY':
      need(1, 2);
      final v = nv(0);
      if (v < 0 || v > 2958465) throw SheetEx(SheetError.number);
      final wd = serialToDate(v).weekday; // Mo=1 … So=7
      final type = has(1) ? nv(1).truncate() : 1;
      return switch (type) {
        1 => (wd % 7 + 1).toDouble(),
        2 => wd.toDouble(),
        3 => (wd - 1).toDouble(),
        _ => throw SheetEx(SheetError.number),
      };
    case 'EDATE' || 'EOMONTH':
      need(2, 2);
      final v = nv(0);
      if (v < 0 || v > 2958465) throw SheetEx(SheetError.number);
      final d = serialToDate(v);
      final months = nv(1).truncate();
      final total = d.year * 12 + (d.month - 1) + months;
      final ny = total ~/ 12;
      final nm = total % 12 + 1;
      final last = DateTime.utc(ny, nm + 1, 0).day;
      final day = n.name == 'EOMONTH' ? last : math.min(d.day, last);
      return dateToSerial(DateTime.utc(ny, nm, day));
    case 'DAYS':
      need(2, 2);
      return (nv(0).floor() - nv(1).floor()).toDouble();
    case 'PMT' || 'PV' || 'FV' || 'NPER':
      need(3, 5);
      final rate = nv(0);
      final a = nv(1); // nper bzw. rmz
      final b = nv(2);
      final c = has(3) ? nv(3) : 0.0;
      final type = has(4) && nv(4) != 0 ? 1.0 : 0.0;
      switch (n.name) {
        case 'PMT':
          // a = nper, b = pv, c = fv
          if (rate == 0) return ok(-(b + c) / a);
          final p = math.pow(1 + rate, a).toDouble();
          return ok(-(c + b * p) * rate / ((1 + rate * type) * (p - 1)));
        case 'PV':
          // a = nper, b = pmt, c = fv
          if (rate == 0) return ok(-(c + b * a));
          final p = math.pow(1 + rate, a).toDouble();
          return ok(-(c + b * (1 + rate * type) * (p - 1) / rate) / p);
        case 'FV':
          // a = nper, b = pmt, c = pv
          if (rate == 0) return ok(-(c + b * a));
          final p = math.pow(1 + rate, a).toDouble();
          return ok(-(c * p + b * (1 + rate * type) * (p - 1) / rate));
        default:
          // NPER: a = pmt, b = pv, c = fv
          if (rate == 0) {
            if (a == 0) throw SheetEx(SheetError.number);
            return ok(-(b + c) / a);
          }
          final nu = a * (1 + rate * type) - c * rate;
          final de = a * (1 + rate * type) + b * rate;
          if (de == 0 || nu / de <= 0) throw SheetEx(SheetError.number);
          return ok(math.log(nu / de) / math.log(1 + rate));
      }
    case 'RATE':
      need(3, 6);
      final nper = nv(0);
      final pmt = nv(1);
      final pv = nv(2);
      final fv = has(3) ? nv(3) : 0.0;
      final type = has(4) && nv(4) != 0 ? 1.0 : 0.0;
      var r = has(5) ? nv(5) : 0.1;
      double f(double r) {
        if (r.abs() < 1e-12) return pv + pmt * nper + fv;
        final p = math.pow(1 + r, nper).toDouble();
        return pv * p + pmt * (1 + r * type) * (p - 1) / r + fv;
      }
      var found = false;
      for (var i = 0; i < 100; i++) {
        final y = f(r);
        final h = 1e-7;
        final d = (f(r + h) - y) / h;
        if (d == 0 || d.isNaN) break;
        final nr = r - y / d;
        if (nr.isNaN || nr.isInfinite || nr <= -1) break;
        if ((nr - r).abs() < 1e-11) {
          r = nr;
          found = true;
          break;
        }
        r = nr;
      }
      if (!found) throw SheetEx(SheetError.number);
      return r;
    case 'IPMT' || 'PPMT':
      need(4, 6);
      final rate = nv(0);
      final per = nv(1).truncate();
      final nper = nv(2);
      final pv = nv(3);
      final fv = has(4) ? nv(4) : 0.0;
      final type = has(5) && nv(5) != 0 ? 1 : 0;
      if (per < 1 || per > nper) throw SheetEx(SheetError.number);
      double fvAfter(int k, double pmt) {
        if (rate == 0) return -(pv + pmt * k);
        final p = math.pow(1 + rate, k).toDouble();
        return -(pv * p + pmt * (1 + rate * type) * (p - 1) / rate);
      }
      final double pmt;
      if (rate == 0) {
        pmt = -(pv + fv) / nper;
      } else {
        final p = math.pow(1 + rate, nper).toDouble();
        pmt = -(fv + pv * p) * rate / ((1 + rate * type) * (p - 1));
      }
      double interest;
      if (type == 1) {
        interest = per == 1 ? 0.0 : (fvAfter(per - 2, pmt) - pmt) * rate;
      } else {
        interest = fvAfter(per - 1, pmt) * rate;
      }
      return ok(n.name == 'IPMT' ? interest : pmt - interest);
    case 'NPV':
      need(2);
      final rate = nv(0);
      if (rate == -1) throw SheetEx(SheetError.div0);
      final flows = _numbers([for (var i = 1; i < args.length; i++) av(i)], x);
      var total = 0.0;
      for (var i = 0; i < flows.length; i++) {
        total += flows[i] / math.pow(1 + rate, i + 1);
      }
      return ok(total);
    case 'TODAY':
      return dateToSerial(x.host.now());
    case 'NOW':
      final t = x.host.now();
      return dateToSerial(t) + (t.hour * 3600 + t.minute * 60 + t.second) / 86400;
    case 'DATE':
      need(3, 3);
      final y = nv(0).truncate();
      final m = nv(1).truncate();
      final d = nv(2).truncate();
      return dateToSerial(DateTime.utc(y < 100 ? y + 1900 : y, m, d));
    case 'YEAR' || 'MONTH' || 'DAY':
      need(1, 1);
      final v = nv(0);
      if (v < 0 || v > 2958465) throw SheetEx(SheetError.number);
      final d = serialToDate(v);
      return (n.name == 'YEAR' ? d.year : (n.name == 'MONTH' ? d.month : d.day)).toDouble();
    case 'TEXT':
      need(2, 2);
      final v = sv(0);
      if (v is String) return v;
      return _textFormat(_num(v), _str(sv(1)));
    case 'CONCATENATE':
      need(1);
      final b = StringBuffer();
      for (final v in all()) {
        if (v is RangeVal) {
          for (final e in _cells(v, x.host)) {
            b.write(_str(e));
          }
        } else {
          b.write(_str(v));
        }
      }
      return b.toString();
    case 'LEN':
      need(1, 1);
      return _str(sv(0)).length.toDouble();
    case 'UPPER':
      need(1, 1);
      return _str(sv(0)).toUpperCase();
    case 'LOWER':
      need(1, 1);
      return _str(sv(0)).toLowerCase();
    case 'TRIM':
      need(1, 1);
      return _str(sv(0)).trim().replaceAll(RegExp(r' {2,}'), ' ');
    case 'LEFT' || 'RIGHT':
      need(1, 2);
      final s = _str(sv(0));
      final k = has(1) ? nv(1).truncate() : 1;
      if (k < 0) throw SheetEx(SheetError.value);
      final c = math.min(k, s.length);
      return n.name == 'LEFT' ? s.substring(0, c) : s.substring(s.length - c);
    case 'MID':
      need(3, 3);
      final s = _str(sv(0));
      final start = nv(1).truncate();
      final k = nv(2).truncate();
      if (start < 1 || k < 0) throw SheetEx(SheetError.value);
      if (start > s.length) return '';
      return s.substring(start - 1, math.min(s.length, start - 1 + k));
    case 'ISBLANK':
      need(1, 1);
      return sv(0) == null;
    case 'ISNUMBER':
      need(1, 1);
      return sv(0) is double;
    case 'ISTEXT':
      need(1, 1);
      return sv(0) is String;
    case 'ISERROR':
      need(1, 1);
      try {
        return sv(0) is SheetError;
      } on SheetEx {
        return true;
      }
    case 'TRUE':
      return true;
    case 'FALSE':
      return false;
  }
  throw SheetEx(SheetError.name);
}
