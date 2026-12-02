import 'dart:math' as math;

/// Eine Zeile des Papierstreifens: [op] steht rechts neben der Zahl
/// (`+ − × ÷ ( ) % = M+ M− MR MC C`), [value] kann fehlen (z. B. bei Klammern).
class TapeLine {
  const TapeLine(this.op, this.value);

  final String op;
  final double? value;

  bool get isTotal => op == '=';
  bool get isError => op == 'E';
}

/// Rechenkern des Tischrechners: Punkt-vor-Strich, Klammern, Speicher,
/// Prozent wie bei der Registrierkasse und ein Papierstreifen.
class CalcEngine {
  /// Gemeinsamer Zustand, damit der Streifen beim Verlassen der Seite bleibt.
  static final CalcEngine shared = CalcEngine();

  final List<TapeLine> tape = [];

  /// Feste Nachkommastellen (`null` = Gleitkomma).
  int? decimals = 2;

  double memory = 0;
  bool get hasMemory => memory != 0;

  final List<Object> _tokens = []; // double | '+' '-' '*' '/' '(' ')'
  String _entry = '';
  bool _fresh = false; // Ergebnis steht an, nächste Ziffer beginnt neu
  bool _stale = false; // Anzeige stammt aus Speicher: nächste Ziffer ersetzt sie
  double? _last;
  bool error = false;
  int _depth = 0;

  int get depth => _depth;

  static const _sym = {'+': '+', '-': '−', '*': '×', '/': '÷'};

  // ---------------------------------------------------------------- Format

  String format(double v) {
    if (v.isNaN || v.isInfinite) return 'Fehler';
    if (v.abs() >= 1e15) return v.toStringAsExponential(6).replaceAll('.', ',');
    var s = decimals != null
        ? v.toStringAsFixed(decimals!)
        : _trim(double.parse(v.toStringAsFixed(10)).toString());
    if (s.contains('e')) s = v.toStringAsFixed(10);
    if (decimals == null) s = _trim(s);
    return _group(s);
  }

  static String _trim(String s) {
    if (!s.contains('.')) return s;
    s = s.replaceFirst(RegExp(r'0+$'), '');
    return s.endsWith('.') ? s.substring(0, s.length - 1) : s;
  }

  /// '-1234567.5' → '-1.234.567,5'.
  static String _group(String s) {
    var neg = false;
    if (s.startsWith('-')) {
      neg = true;
      s = s.substring(1);
    }
    final i = s.indexOf('.');
    final ip = i < 0 ? s : s.substring(0, i);
    final fp = i < 0 ? '' : s.substring(i + 1);
    final b = StringBuffer();
    for (var k = 0; k < ip.length; k++) {
      if (k > 0 && (ip.length - k) % 3 == 0) b.write('.');
      b.write(ip[k]);
    }
    final out = fp.isEmpty ? b.toString() : '$b,$fp';
    final zero = out.replaceAll(RegExp(r'[0.,]'), '').isEmpty;
    return neg && !zero ? '-$out' : out;
  }

  String lineText(TapeLine l) => l.value == null ? '' : format(l.value!);

  /// Anzeige (Eingabe, Ergebnis oder 0).
  String get display {
    if (error) return 'Fehler';
    if (_entry.isNotEmpty) return _entryText();
    if (_last != null && _fresh) return format(_last!);
    for (var i = _tokens.length - 1; i >= 0; i--) {
      final t = _tokens[i];
      if (t is double) return format(t);
    }
    return format(0);
  }

  String _entryText() {
    var e = _entry;
    final neg = e.startsWith('-');
    if (neg) e = e.substring(1);
    final i = e.indexOf(',');
    final ip = i < 0 ? e : e.substring(0, i);
    final rest = i < 0 ? '' : e.substring(i);
    final g = _group(ip.isEmpty ? '0' : ip);
    return '${neg ? '-' : ''}$g$rest';
  }

  /// Offener Ausdruck als Text, z. B. `2 + (3 × 4`.
  String get expression {
    final b = StringBuffer();
    for (final t in _tokens) {
      if (t is double) {
        b.write(format(t));
      } else if (t == '(' || t == ')') {
        b.write(t);
      } else {
        b.write(' ${_sym[t]} ');
      }
    }
    return b.toString();
  }

  double _entryValue() => double.tryParse(_entry.replaceAll(',', '.')) ?? 0;

  // ------------------------------------------------------------- Eingabe

  void _reset() {
    _tokens.clear();
    _entry = '';
    _fresh = false;
    _stale = false;
    _depth = 0;
    error = false;
  }

  void _startIfFresh() {
    if (error) _reset();
    if (_fresh) {
      _tokens.clear();
      _entry = '';
      _fresh = false;
    }
  }

  void digit(int d) {
    _startIfFresh();
    if (_stale) {
      _entry = '';
      _stale = false;
    }
    if (_entry.isEmpty && _tokens.isNotEmpty && _tokens.last == ')') {
      _tokens.add('*');
      tape.add(const TapeLine('×', null));
    }
    if (_entry == '0') {
      _entry = '$d';
    } else if (_entry == '-0') {
      _entry = '-$d';
    } else if (_entry.replaceAll(RegExp(r'[-,]'), '').length < 15) {
      _entry += '$d';
    }
  }

  void dot() {
    _startIfFresh();
    if (_stale) {
      _entry = '';
      _stale = false;
    }
    if (_entry.contains(',')) return;
    if (_entry.isEmpty) {
      _entry = '0,';
    } else if (_entry == '-') {
      _entry = '-0,';
    } else {
      _entry += ',';
    }
  }

  void backspace() {
    if (error) return _reset();
    if (_entry.isEmpty) return;
    _entry = _entry.substring(0, _entry.length - 1);
    if (_entry == '-') _entry = '';
  }

  void negate() {
    if (error) return;
    if (_entry.isNotEmpty) {
      _entry = _entry.startsWith('-') ? _entry.substring(1) : '-$_entry';
    } else if (_fresh && _last != null) {
      _last = -_last!;
    } else {
      _entry = '-0';
      _stale = false;
    }
  }

  /// `+ - * /`
  void op(String o) {
    if (error) return;
    if (_entry.isNotEmpty) {
      final v = _entryValue();
      _tokens.add(v);
      tape.add(TapeLine(_sym[o]!, v));
      _entry = '';
      _stale = false;
      _tokens.add(o);
      return;
    }
    if (_fresh && _last != null) {
      _tokens
        ..clear()
        ..add(_last!);
      _fresh = false;
      tape.add(TapeLine(_sym[o]!, _last));
      _tokens.add(o);
      return;
    }
    if (_tokens.isEmpty) {
      _tokens.add(0.0);
      tape.add(TapeLine(_sym[o]!, 0));
      _tokens.add(o);
      return;
    }
    final last = _tokens.last;
    if (last == ')') {
      tape.add(TapeLine(_sym[o]!, null));
      _tokens.add(o);
    } else if (last == '(') {
      return;
    } else if (last is String) {
      _tokens[_tokens.length - 1] = o;
      for (var i = tape.length - 1; i >= 0; i--) {
        if (_sym.containsValue(tape[i].op)) {
          tape[i] = TapeLine(_sym[o]!, tape[i].value);
          break;
        }
        if (tape[i].op != '%') break;
      }
    } else {
      _tokens.add(o);
    }
  }

  void lparen() {
    _startIfFresh();
    if (_entry.isNotEmpty) {
      final v = _entryValue();
      _tokens.add(v);
      tape.add(TapeLine('×', v));
      _tokens.add('*');
      _entry = '';
      _stale = false;
    } else if (_tokens.isNotEmpty && (_tokens.last is double || _tokens.last == ')')) {
      _tokens.add('*');
      tape.add(const TapeLine('×', null));
    }
    _tokens.add('(');
    _depth++;
    tape.add(const TapeLine('(', null));
  }

  void rparen() {
    if (error || _depth == 0) return;
    if (_entry.isNotEmpty) {
      final v = _entryValue();
      _tokens.add(v);
      tape.add(TapeLine(')', v));
      _entry = '';
      _stale = false;
    } else {
      final last = _tokens.isEmpty ? null : _tokens.last;
      if (last == null || last is String && last != ')') return; // Operator/( davor
      tape.add(const TapeLine(')', null));
    }
    _tokens.add(')');
    _depth--;
  }

  void percent() {
    if (error || _entry.isEmpty) return;
    final v = _entryValue();
    var r = v / 100;
    if (_tokens.isNotEmpty && (_tokens.last == '+' || _tokens.last == '-')) {
      try {
        final base = _eval(_closed(_tokens.sublist(0, _tokens.length - 1)));
        r = base * v / 100;
      } catch (_) {}
    }
    tape.add(TapeLine('%', v));
    _entry = _entryOf(r);
  }

  static String _entryOf(double v) {
    var s = double.parse(v.toStringAsFixed(10)).toString();
    if (s.contains('e')) s = v.toStringAsFixed(10);
    s = _trim(s);
    return s.replaceAll('.', ',');
  }

  void equals() {
    if (error) return;
    if (_entry.isNotEmpty) {
      final v = _entryValue();
      _tokens.add(v);
      tape.add(TapeLine('', v));
      _entry = '';
      _stale = false;
    }
    if (_tokens.isEmpty) return;
    while (_tokens.isNotEmpty && _tokens.last is String && _tokens.last != ')') {
      // ein hängender Operator oder eine leere offene Klammer wird verworfen
      if (_tokens.removeLast() == '(') _depth--;
    }
    if (_tokens.isEmpty) {
      _reset();
      return;
    }
    while (_depth > 0) {
      _tokens.add(')');
      tape.add(const TapeLine(')', null));
      _depth--;
    }
    try {
      final r = _eval(_tokens);
      if (r.isNaN || r.isInfinite) throw StateError('Wert');
      tape.add(TapeLine('=', r));
      _last = r;
      _tokens.clear();
      _fresh = true;
      _stale = false;
    } catch (_) {
      tape.add(const TapeLine('E', null));
      _reset();
      error = true;
    }
  }

  /// C: alles löschen (der Streifen und der Speicher bleiben).
  void clearAll() {
    if (tape.isNotEmpty && tape.last.op != 'C') tape.add(const TapeLine('C', null));
    _reset();
    _last = null;
  }

  /// CE: nur die laufende Eingabe löschen.
  void clearEntry() {
    if (error) return _reset();
    _entry = '';
    _stale = false;
  }

  void clearTape() {
    tape.clear();
  }

  // -------------------------------------------------------------- Speicher

  double get _current {
    if (_entry.isNotEmpty) return _entryValue();
    if (_fresh && _last != null) return _last!;
    for (var i = _tokens.length - 1; i >= 0; i--) {
      final t = _tokens[i];
      if (t is double) return t;
    }
    return 0;
  }

  void mPlus() {
    if (error) return;
    final v = _current;
    memory += v;
    tape.add(TapeLine('M+', v));
    if (_entry.isNotEmpty) _stale = true;
  }

  void mMinus() {
    if (error) return;
    final v = _current;
    memory -= v;
    tape.add(TapeLine('M−', v));
    if (_entry.isNotEmpty) _stale = true;
  }

  void mRecall() {
    _startIfFresh();
    tape.add(TapeLine('MR', memory));
    _entry = _entryOf(memory);
    _stale = true;
  }

  void mClear() {
    memory = 0;
    tape.add(const TapeLine('MC', null));
  }

  // ------------------------------------------------------------ Auswertung

  List<Object> _closed(List<Object> t) {
    var open = 0;
    for (final x in t) {
      if (x == '(') open++;
      if (x == ')') open--;
    }
    return [...t, for (var i = 0; i < open; i++) ')'];
  }

  static int _prec(String o) => (o == '+' || o == '-') ? 1 : 2;

  static double _eval(List<Object> tokens) {
    final out = <double>[];
    final ops = <String>[];
    void apply() {
      final o = ops.removeLast();
      if (out.length < 2) throw StateError('Ausdruck');
      final b = out.removeLast();
      final a = out.removeLast();
      switch (o) {
        case '+':
          out.add(a + b);
        case '-':
          out.add(a - b);
        case '*':
          out.add(a * b);
        case '/':
          if (b == 0) throw StateError('Division durch 0');
          out.add(a / b);
      }
    }

    for (final t in tokens) {
      if (t is double) {
        out.add(t);
      } else if (t == '(') {
        ops.add('(');
      } else if (t == ')') {
        while (ops.isNotEmpty && ops.last != '(') {
          apply();
        }
        if (ops.isEmpty) throw StateError('Klammer');
        ops.removeLast();
      } else {
        final o = t as String;
        while (ops.isNotEmpty && ops.last != '(' && _prec(ops.last) >= _prec(o)) {
          apply();
        }
        ops.add(o);
      }
    }
    while (ops.isNotEmpty) {
      if (ops.last == '(') throw StateError('Klammer');
      apply();
    }
    if (out.length != 1) throw StateError('Ausdruck');
    return out.single;
  }

  /// Hilfe für Tests/Export: Anzahl der Nachkommastellen, die die Werte brauchen (2–6).
  int neededDecimals() {
    var n = decimals ?? 2;
    for (final l in tape) {
      final v = l.value;
      if (v == null) continue;
      final s = _trim(double.parse(v.toStringAsFixed(10)).toString());
      final i = s.indexOf('.');
      if (i >= 0) n = math.max(n, s.length - i - 1);
    }
    return n.clamp(0, 6);
  }
}
