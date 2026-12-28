import 'dart:math' as math;

import 'package:saber/data/sheet/sheet_format.dart';
import 'package:saber/data/sheet/sheet_formula.dart';
import 'package:saber/data/sheet/sheet_model.dart';

/// Was eine bedingte Formatierung an einer Zelle ändert.
class CondFmt {
  const CondFmt({
    this.fill,
    this.color,
    this.bold = false,
    this.italic = false,
    this.strike = false,
    this.underline = false,
    this.bar,
    this.barColor,
  });

  /// Datenbalken (Ergebnis einer Regel): Länge 0 bis 1 und Farbe.
  final double? bar;
  final int? barColor;

  final int? fill, color;
  final bool bold, italic, strike, underline;

  bool get isEmpty =>
      fill == null &&
      color == null &&
      !bold &&
      !italic &&
      !strike &&
      !underline &&
      bar == null;

  /// Eigene Werte gelten, Lücken werden aus [o] gefüllt (die Regel mit höherer Priorität gewinnt).
  CondFmt fillGaps(CondFmt o) => CondFmt(
    fill: fill ?? o.fill,
    color: color ?? o.color,
    bold: bold || o.bold,
    italic: italic || o.italic,
    strike: strike || o.strike,
    underline: underline || o.underline,
    bar: bar ?? o.bar,
    barColor: bar != null ? barColor : o.barColor,
  );

  /// Wendet die Änderung auf einen Zellstil an.
  CellStyle applyTo(CellStyle s) => s.copyWith(
    fill: fill ?? s.fill,
    color: color ?? s.color,
    bold: bold || s.bold,
    italic: italic || s.italic,
    strike: strike || s.strike,
    underline: underline && s.underline == 0 ? 1 : s.underline,
  );

  Map<String, dynamic> toJson() => {
    if (fill != null) 'f': fill,
    if (color != null) 'c': color,
    if (bold) 'b': 1,
    if (italic) 'i': 1,
    if (strike) 's': 1,
    if (underline) 'u': 1,
  };

  static CondFmt fromJson(Map<String, dynamic> j) => CondFmt(
    fill: (j['f'] as num?)?.toInt(),
    color: (j['c'] as num?)?.toInt(),
    bold: j['b'] == 1,
    italic: j['i'] == 1,
    strike: j['s'] == 1,
    underline: j['u'] == 1,
  );

  @override
  bool operator ==(Object o) =>
      o is CondFmt &&
      o.fill == fill &&
      o.color == color &&
      o.bold == bold &&
      o.italic == italic &&
      o.strike == strike &&
      o.underline == underline &&
      o.bar == bar &&
      o.barColor == barColor;

  @override
  int get hashCode =>
      Object.hash(fill, color, bold, italic, strike, underline, bar, barColor);
}

/// Eine Regel der bedingten Formatierung für einen rechteckigen Bereich.
///
/// type: cell (Zellwert), text, expr (Formel), scale (Farbskala), top
/// (Beste/Schlechteste), avg (Durchschnitt), dup (Duplikate/Eindeutige), blank.
class CondRule {
  CondRule({
    required this.c1,
    required this.r1,
    required this.c2,
    required this.r2,
    required this.type,
    this.op = '',
    List<String>? args,
    this.fmt = const CondFmt(),
    List<int>? colors,
    List<String>? kinds,
    List<String>? vals,
    this.stop = false,
    this.rank = 10,
    this.percent = false,
  }) : args = args ?? [],
       colors = colors ?? [],
       kinds = kinds ?? [],
       vals = vals ?? [];

  int c1, r1, c2, r2;
  final String type, op;

  /// Formeln (deutsche Schreibweise ohne „=“, relativ zur Zelle oben links des Bereichs) oder Text.
  List<String> args;
  CondFmt fmt;

  /// Farbskala: Farben, Punktarten (min, max, num, percent, percentile) und Werte.
  final List<int> colors;
  final List<String> kinds, vals;
  final bool stop, percent;
  final int rank;

  final _parsed = <String, Node?>{};

  bool contains(int c, int r) => c >= c1 && c <= c2 && r >= r1 && r <= r2;

  /// Ausgewerteter Ausdruck (null bei Fehlern in der Formel).
  Node? node(String text) {
    if (_parsed.containsKey(text)) return _parsed[text];
    Node? n;
    try {
      n = FormulaParser.parse(text);
    } catch (_) {
      n = null;
    }
    return _parsed[text] = n;
  }

  CondRule copy() => CondRule(
    c1: c1,
    r1: r1,
    c2: c2,
    r2: r2,
    type: type,
    op: op,
    args: [...args],
    fmt: fmt,
    colors: [...colors],
    kinds: [...kinds],
    vals: [...vals],
    stop: stop,
    rank: rank,
    percent: percent,
  );

  Map<String, dynamic> toJson() => {
    'r': [c1, r1, c2, r2],
    't': type,
    if (op.isNotEmpty) 'o': op,
    if (args.isNotEmpty) 'a': args,
    if (!fmt.isEmpty) 'f': fmt.toJson(),
    if (colors.isNotEmpty) 'c': colors,
    if (kinds.isNotEmpty) 'k': kinds,
    if (vals.isNotEmpty) 'v': vals,
    if (stop) 's': 1,
    if (type == 'top') 'n': rank,
    if (percent) 'p': 1,
  };

  static CondRule? fromJson(Map<String, dynamic> j) {
    final r = (j['r'] as List?)?.map((e) => (e as num).toInt()).toList();
    final t = j['t'] as String?;
    if (r == null || r.length != 4 || t == null) return null;
    if (r[0] < 0 || r[1] < 0 || r[2] < r[0] || r[3] < r[1] || r[2] >= maxSheetCols || r[3] >= maxSheetRows) {
      return null;
    }
    return CondRule(
      c1: r[0],
      r1: r[1],
      c2: r[2],
      r2: r[3],
      type: t,
      op: (j['o'] as String?) ?? '',
      args: [for (final a in (j['a'] as List? ?? const [])) '$a'],
      fmt: j['f'] is Map ? CondFmt.fromJson((j['f'] as Map).cast<String, dynamic>()) : const CondFmt(),
      colors: [for (final a in (j['c'] as List? ?? const [])) (a as num).toInt()],
      kinds: [for (final a in (j['k'] as List? ?? const [])) '$a'],
      vals: [for (final a in (j['v'] as List? ?? const [])) '$a'],
      stop: j['s'] == 1,
      rank: (j['n'] as num?)?.toInt() ?? 10,
      percent: j['p'] == 1,
    );
  }

  static const cellOps = {
    'gt': 'größer als',
    'ge': 'größer oder gleich',
    'lt': 'kleiner als',
    'le': 'kleiner oder gleich',
    'eq': 'gleich',
    'ne': 'ungleich',
    'between': 'zwischen',
    'nbetween': 'nicht zwischen',
  };

  static const textOps = {
    'contains': 'enthält',
    'notContains': 'enthält nicht',
    'begins': 'beginnt mit',
    'ends': 'endet mit',
  };

  /// Kurzbeschreibung für die Liste.
  String get label {
    final area = c1 == c2 && r1 == r2 ? cellName(c1, r1) : '${cellName(c1, r1)}:${cellName(c2, r2)}';
    final what = switch (type) {
      'cell' => 'Zellwert ${cellOps[op] ?? op} ${args.join(' und ')}',
      'text' => 'Text ${textOps[op] ?? op} „${args.firstOrNull ?? ''}“',
      'expr' => 'Formel =${args.firstOrNull ?? ''}',
      'scale' => '${colors.length}-Farben-Skala',
      'bar' => 'Datenbalken',
      'top' => '${op == 'bottom' ? 'Niedrigste' : 'Höchste'} $rank${percent ? ' %' : ''}',
      'avg' => switch (op) {
        'below' => 'Unter dem Durchschnitt',
        'aboveEq' => 'Mindestens Durchschnitt',
        'belowEq' => 'Höchstens Durchschnitt',
        _ => 'Über dem Durchschnitt',
      },
      'dup' => op == 'unique' ? 'Eindeutige Werte' : 'Doppelte Werte',
      'blank' => op == 'notblank' ? 'Nicht leer' : 'Leer',
      _ => type,
    };
    return '$area: $what';
  }
}

// ------------------------------------------------------------------ Auswertung

class _Stats {
  _Stats(this.nums, this.counts);
  final List<double> nums; // aufsteigend
  final Map<String, int> counts;

  double get min => nums.first;
  double get max => nums.last;
  double get mean => nums.fold<double>(0, (a, b) => a + b) / nums.length;

  double percentile(double p) {
    if (nums.length == 1) return nums.first;
    final pos = (p / 100).clamp(0.0, 1.0) * (nums.length - 1);
    final lo = pos.floor();
    final hi = pos.ceil();
    return nums[lo] + (nums[hi] - nums[lo]) * (pos - lo);
  }
}

_Stats _stats(Workbook wb, int si, CondRule rule) {
  final cached = wb.condCache[rule];
  if (cached is _Stats) return cached;
  final sh = wb.sheets[si];
  final nums = <double>[];
  final counts = <String, int>{};
  sh.cells.forEach((k, cell) {
    final c = Sheet.colOf(k);
    final r = Sheet.rowOf(k);
    if (!rule.contains(c, r) || cell.raw.isEmpty) return;
    final v = wb.valueAt(si, c, r);
    if (v is double) nums.add(v);
    if (v != null) {
      final key = '${v is String ? v.toLowerCase() : v}';
      counts[key] = (counts[key] ?? 0) + 1;
    }
  });
  nums.sort();
  return wb.condCache[rule] = _Stats(nums, counts);
}

Object? _evalArg(Workbook wb, int si, CondRule rule, String text, int c, int r) {
  final n = rule.node(text);
  if (n == null) return null;
  try {
    final v = evalNode(shiftFormula(n, c - rule.c1, r - rule.r1), EvalCtx(wb, si));
    if (v is RangeVal) return wb.valueAt(v.sheet, v.c1, v.r1);
    return v;
  } catch (_) {
    return SheetError.value;
  }
}

int _cmp(Object? a, Object? b) {
  int rank(Object? x) => x is double ? 1 : (x is String ? 2 : 3);
  final ra = rank(a), rb = rank(b);
  if (ra != rb) return ra.compareTo(rb);
  if (a is double && b is double) return a.compareTo(b);
  if (a is String && b is String) return a.toLowerCase().compareTo(b.toLowerCase());
  if (a is bool && b is bool) return (a ? 1 : 0).compareTo(b ? 1 : 0);
  return 0;
}

bool _isBlank(Object? v) => v == null || (v is String && v.isEmpty);

bool _matches(Workbook wb, int si, CondRule rule, int c, int r, Object? v) {
  switch (rule.type) {
    case 'cell':
      if (v is SheetError) return false;
      final a = rule.args.isEmpty ? null : _evalArg(wb, si, rule, rule.args[0], c, r);
      if (a is SheetError) return false;
      if (rule.op == 'between' || rule.op == 'nbetween') {
        if (_isBlank(v) || rule.args.length < 2) return false;
        final b = _evalArg(wb, si, rule, rule.args[1], c, r);
        if (b is SheetError) return false;
        final inside = _cmp(v, a) >= 0 && _cmp(v, b) <= 0;
        return rule.op == 'between' ? inside : !inside;
      }
      if (_isBlank(v)) return rule.op == 'eq' && _isBlank(a);
      final k = _cmp(v, a);
      return switch (rule.op) {
        'gt' => k > 0,
        'ge' => k >= 0,
        'lt' => k < 0,
        'le' => k <= 0,
        'eq' => k == 0,
        'ne' => k != 0,
        _ => false,
      };
    case 'text':
      final needle = (rule.args.firstOrNull ?? '').toLowerCase();
      final hay = v == null ? '' : (v is String ? v : wb.displayAt(si, c, r)).toLowerCase();
      return switch (rule.op) {
        'begins' => hay.startsWith(needle),
        'ends' => hay.endsWith(needle),
        'notContains' => !hay.contains(needle),
        _ => hay.contains(needle),
      };
    case 'expr':
      if (rule.args.isEmpty) return false;
      final x = _evalArg(wb, si, rule, rule.args[0], c, r);
      if (x is double) return x != 0;
      if (x is bool) return x;
      return false;
    case 'blank':
      return rule.op == 'notblank' ? !_isBlank(v) : _isBlank(v);
    case 'top':
      if (v is! double) return false;
      final st = _stats(wb, si, rule);
      if (st.nums.isEmpty) return false;
      final n = math.max(1, math.min(st.nums.length, rule.percent ? (st.nums.length * rule.rank / 100).floor() : rule.rank));
      return rule.op == 'bottom' ? v <= st.nums[n - 1] : v >= st.nums[st.nums.length - n];
    case 'avg':
      if (v is! double) return false;
      final st = _stats(wb, si, rule);
      if (st.nums.isEmpty) return false;
      final m = st.mean;
      return switch (rule.op) {
        'below' => v < m,
        'aboveEq' => v >= m,
        'belowEq' => v <= m,
        _ => v > m,
      };
    case 'dup':
      if (_isBlank(v) || v is SheetError) return false;
      final key = '${v is String ? v.toLowerCase() : v}';
      final n = _stats(wb, si, rule).counts[key] ?? 0;
      return rule.op == 'unique' ? n == 1 : n > 1;
  }
  return false;
}

double _point(_Stats st, String kind, String val) {
  final x = parseNumber(val) ?? double.tryParse(val) ?? 0;
  return switch (kind) {
    'min' => st.min,
    'max' => st.max,
    'percent' => st.min + (st.max - st.min) * x / 100,
    'percentile' => st.percentile(x),
    _ => x,
  };
}

int _mix(int a, int b, double t) {
  int ch(int s) => (((a >> s) & 255) + (((b >> s) & 255) - ((a >> s) & 255)) * t).round().clamp(0, 255);
  return 0xFF000000 | (ch(16) << 16) | (ch(8) << 8) | ch(0);
}

int? _scaleColor(Workbook wb, int si, CondRule rule, double v) {
  final n = rule.colors.length;
  if (n < 2 || rule.kinds.length < n || rule.vals.length < n) return null;
  final st = _stats(wb, si, rule);
  if (st.nums.isEmpty) return null;
  final p = [for (var i = 0; i < n; i++) _point(st, rule.kinds[i], rule.vals[i])];
  if (v <= p.first) return rule.colors.first;
  if (v >= p.last) return rule.colors.last;
  for (var i = 0; i < n - 1; i++) {
    if (v <= p[i + 1]) {
      final span = p[i + 1] - p[i];
      return _mix(rule.colors[i], rule.colors[i + 1], span <= 0 ? 0 : (v - p[i]) / span);
    }
  }
  return rule.colors.last;
}

/// Länge eines Datenbalkens: wie Excel zwischen 10 und 90 Prozent der Zelle.
double? _barLength(Workbook wb, int si, CondRule rule, double v) {
  if (rule.colors.isEmpty || rule.kinds.length < 2 || rule.vals.length < 2) {
    return null;
  }
  final st = _stats(wb, si, rule);
  if (st.nums.isEmpty) return null;
  final lo = _point(st, rule.kinds[0], rule.vals[0]);
  final hi = _point(st, rule.kinds[1], rule.vals[1]);
  final t = hi <= lo ? 1.0 : ((v - lo) / (hi - lo)).clamp(0.0, 1.0);
  return 0.1 + 0.8 * t;
}

/// Bedingte Formatierung an einer Zelle: Regeln in Reihenfolge, die erste gewinnt je Eigenschaft.
CondFmt? evaluateConditional(Workbook wb, int si, int c, int r) {
  final rules = wb.sheets[si].condRules;
  CondFmt? acc;
  Object? v;
  var loaded = false;
  for (final rule in rules) {
    if (!rule.contains(c, r)) continue;
    if (!loaded) {
      v = wb.valueAt(si, c, r);
      loaded = true;
    }
    CondFmt? hit;
    if (rule.type == 'scale') {
      if (v is double) {
        final col = _scaleColor(wb, si, rule, v);
        if (col != null) hit = CondFmt(fill: col);
      }
    } else if (rule.type == 'bar') {
      if (v is double) {
        final len = _barLength(wb, si, rule, v);
        if (len != null) {
          hit = CondFmt(bar: len, barColor: rule.colors.first);
        }
      }
    } else if (_matches(wb, si, rule, c, r, v)) {
      hit = rule.fmt;
    }
    if (hit == null) continue;
    acc = acc == null ? hit : acc.fillGaps(hit);
    if (rule.stop) break;
  }
  return acc;
}

/// Passt Bereiche und Formeln aller Regeln eines Blatts an, wenn Zeilen/Spalten eingefügt oder gelöscht werden.
void restructureRules(
  List<CondRule> rules, {
  required String own,
  required String target,
  required bool rows,
  required int at,
  required int delta,
  required int limit,
}) {
  final out = <CondRule>[];
  for (final rule in rules) {
    final a = rows ? rule.r1 : rule.c1;
    final b = rows ? rule.r2 : rule.c2;
    int na, nb;
    if (delta > 0) {
      na = a >= at ? a + delta : a;
      nb = b >= at ? b + delta : b;
    } else {
      final k = -delta;
      na = a < at ? a : (a >= at + k ? a - k : at);
      nb = b < at ? b : (b >= at + k ? b - k : at - 1);
    }
    if (nb < na || nb >= limit) continue;
    if (rows) {
      rule.r1 = na;
      rule.r2 = nb;
    } else {
      rule.c1 = na;
      rule.c2 = nb;
    }
    if (rule.type == 'cell' || rule.type == 'expr') {
      for (var i = 0; i < rule.args.length; i++) {
        final n = rule.node(rule.args[i]);
        if (n == null) continue;
        var changed = false;
        final m = restructureFormula(
          n,
          own: own,
          target: target,
          rows: rows,
          at: at,
          delta: delta,
          onChange: () => changed = true,
        );
        if (changed) {
          rule.args[i] = formulaText(m);
          rule._parsed.clear();
        }
      }
    }
    out.add(rule);
  }
  rules
    ..clear()
    ..addAll(out);
}
