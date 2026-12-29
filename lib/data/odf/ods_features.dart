/// Teile von OpenDocument-Tabellen, die über Werte und Formate hinausgehen:
/// bedingte Formatierung, Gültigkeitsregeln, Filter, Namen, Fixierung,
/// Verknüpfungen und Diagramme.
library;

import 'dart:convert';
import 'dart:math' as math;

import 'package:saber/data/odf/odf_common.dart';
import 'package:saber/data/odf/ods_io.dart';
import 'package:saber/data/sheet/sheet_chart.dart';
import 'package:saber/data/sheet/sheet_cond.dart';
import 'package:saber/data/sheet/sheet_format.dart';
import 'package:saber/data/sheet/sheet_formula.dart';
import 'package:saber/data/sheet/sheet_link.dart';
import 'package:saber/data/sheet/sheet_model.dart';
import 'package:saber/data/sheet/sheet_validation.dart';
import 'package:xml/xml.dart';

/// Rechteck auf einem Blatt (0-basiert, einschließlich).
typedef OdsRange = ({String? sheet, int c1, int r1, int c2, int r2});

// ------------------------------------------------------------------ Adressen

String _quoted(String sheet) => "'${sheet.replaceAll("'", "''")}'";

/// `'Blatt'.A1:'Blatt'.B2`
String odsAddress(String sheet, int c1, int r1, int c2, int r2) =>
    '${_quoted(sheet)}.${colNameOf(c1)}${r1 + 1}:${_quoted(sheet)}.${colNameOf(c2)}${r2 + 1}';

final _addressRe = RegExp(
  r"\$?('(?:[^']|'')*'|[^\s'.:]*)\.\$?([A-Z]+)\$?(\d+)(?::\$?('(?:[^']|'')*'|[^\s'.:]*)\.\$?([A-Z]+)\$?(\d+))?",
);

/// Liest eine oder mehrere durch Leerzeichen getrennte ODF-Adressen.
List<OdsRange> parseOdsAddresses(String? text) {
  final out = <OdsRange>[];
  for (final m in _addressRe.allMatches(text ?? '')) {
    var sheet = m.group(1)!;
    if (sheet.startsWith("'")) sheet = sheet.substring(1, sheet.length - 1).replaceAll("''", "'");
    final a = parseCellRef('${m.group(2)}${m.group(3)}');
    final b = m.group(5) == null ? a : parseCellRef('${m.group(5)}${m.group(6)}');
    if (a == null || b == null) continue;
    out.add((
      sheet: sheet.isEmpty ? null : sheet,
      c1: math.min(a.col, b.col),
      r1: math.min(a.row, b.row),
      c2: math.max(a.col, b.col),
      r2: math.max(a.row, b.row),
    ));
  }
  return out;
}

// ------------------------------------------------------------------ Formeln

/// Feder-Formel (deutsch, ohne „=“) → ODF-Ausdruck, `null` wenn nicht lesbar.
String? odsExpression(String german) {
  try {
    final node = swapTextFormatSeparators(FormulaParser.parse(german));
    return toOdfFormula(formulaText(node, english: true)).substring(4);
  } catch (_) {
    return null;
  }
}

/// ODF-Ausdruck → Feder-Formel (deutsch, ohne „=“).
String? germanExpression(String odf) {
  final en = fromOdfFormula('of:=$odf');
  if (en == null) return null;
  try {
    return formulaText(swapTextFormatSeparators(FormulaParser.parse(en, english: true)));
  } catch (_) {
    return null;
  }
}

/// Trennt `a,b` bzw. `a;b` auf oberster Ebene.
List<String> splitArguments(String text) {
  final out = <String>[];
  var depth = 0, start = 0;
  var quoted = false;
  for (var i = 0; i < text.length; i++) {
    final ch = text[i];
    if (ch == '"') quoted = !quoted;
    if (quoted) continue;
    if (ch == '(' || ch == '[') depth++;
    if (ch == ')' || ch == ']') depth--;
    if (depth == 0 && (ch == ',' || ch == ';')) {
      out.add(text.substring(start, i).trim());
      start = i + 1;
    }
  }
  out.add(text.substring(start).trim());
  return out;
}

/// Inhalt von `name(…)`, sonst `null`.
String? _call(String value, String name) =>
    value.startsWith('$name(') && value.endsWith(')') ? value.substring(name.length + 1, value.length - 1) : null;

// ------------------------------------------------------ Bedingte Formatierung

const _cmpSigns = {'ge': '>=', 'le': '<=', 'ne': '!=', 'gt': '>', 'lt': '<', 'eq': '='};

/// Bedingung einer Regel in der Schreibweise von LibreOffice, `null` wenn nicht darstellbar.
String? condValue(CondRule r) {
  final args = [for (final a in r.args) odsExpression(a)];
  String text() => '"${(r.args.isEmpty ? '' : r.args.first).replaceAll('"', '""')}"';
  final first = '${colNameOf(r.c1)}${r.r1 + 1}';
  switch (r.type) {
    case 'cell':
      if (args.isEmpty || args.any((a) => a == null)) return null;
      if (r.op == 'between' || r.op == 'nbetween') {
        if (args.length < 2) return null;
        return '${r.op == 'between' ? 'between' : 'not-between'}(${args[0]},${args[1]})';
      }
      final sign = _cmpSigns[r.op];
      return sign == null ? null : '$sign${args[0]}';
    case 'text':
      final name = switch (r.op) {
        'notContains' => 'not-contains-text',
        'begins' => 'begins-with',
        'ends' => 'ends-with',
        _ => 'contains-text',
      };
      return '$name(${text()})';
    case 'expr':
      return args.isEmpty || args.first == null ? null : 'formula-is(${args.first})';
    case 'top':
      return '${r.op == 'bottom' ? 'bottom' : 'top'}-${r.percent ? 'percent' : 'elements'}(${r.rank})';
    case 'avg':
      return switch (r.op) {
        'below' => 'below-average',
        'aboveEq' => 'above-equal-average',
        'belowEq' => 'below-equal-average',
        _ => 'above-average',
      };
    case 'dup':
      return r.op == 'unique' ? 'unique' : 'duplicate';
    case 'blank':
      return 'formula-is(LEN(TRIM([.$first]))${r.op == 'notblank' ? '>0' : '=0'})';
  }
  return null;
}

/// Gegenstück zu [condValue].
CondRule? condFromValue(String value, OdsRange rg, CondFmt fmt) {
  CondRule make(String type, {String op = '', List<String>? args, int rank = 10, bool percent = false}) =>
      CondRule(c1: rg.c1, r1: rg.r1, c2: rg.c2, r2: rg.r2, type: type, op: op, args: args, fmt: fmt, rank: rank, percent: percent);
  final v = value.trim();
  for (final (name, op) in const [('between', 'between'), ('not-between', 'nbetween')]) {
    final inner = _call(v, name);
    if (inner == null) continue;
    final parts = [for (final p in splitArguments(inner)) germanExpression(p)];
    if (parts.length != 2 || parts.any((p) => p == null)) return null;
    return make('cell', op: op, args: [parts[0]!, parts[1]!]);
  }
  for (final (name, op) in const [('contains-text', 'contains'), ('not-contains-text', 'notContains'), ('begins-with', 'begins'), ('ends-with', 'ends')]) {
    var inner = _call(v, name);
    if (inner == null) continue;
    if (inner.length >= 2 && inner.startsWith('"') && inner.endsWith('"')) {
      inner = inner.substring(1, inner.length - 1).replaceAll('""', '"');
    }
    return make('text', op: op, args: [inner]);
  }
  for (final (name, op, percent) in const [('top-elements', 'top', false), ('bottom-elements', 'bottom', false), ('top-percent', 'top', true), ('bottom-percent', 'bottom', true)]) {
    final inner = _call(v, name);
    if (inner == null) continue;
    final rank = int.tryParse(inner.trim());
    return rank == null ? null : make('top', op: op, rank: rank, percent: percent);
  }
  const plain = {
    'above-average': ('avg', 'above'),
    'below-average': ('avg', 'below'),
    'above-equal-average': ('avg', 'aboveEq'),
    'below-equal-average': ('avg', 'belowEq'),
    'duplicate': ('dup', 'duplicate'),
    'unique': ('dup', 'unique'),
  };
  final p = plain[v];
  if (p != null) return make(p.$1, op: p.$2);
  final formula = _call(v, 'formula-is') ?? _call(v, 'is-true-formula');
  if (formula != null) {
    final blank = RegExp(r'^LEN\(TRIM\(\[\.\$?[A-Z]+\$?\d+\]\)\)(=0|>0)$').firstMatch(formula);
    if (blank != null) return make('blank', op: blank.group(1) == '>0' ? 'notblank' : 'blank');
    final german = germanExpression(formula);
    return german == null ? null : make('expr', args: [german]);
  }
  final cmp = RegExp(r'^(>=|<=|!=|>|<|=)?(.+)$', dotAll: true).firstMatch(v);
  if (cmp == null) return null;
  final sign = cmp.group(1) ?? '=';
  final german = germanExpression(cmp.group(2)!);
  if (german == null) return null;
  return make('cell', op: _cmpSigns.entries.firstWhere((e) => e.value == sign).key, args: [german]);
}

const _scaleTypes = {'min': 'minimum', 'max': 'maximum', 'num': 'number', 'percent': 'percent', 'percentile': 'percentile'};

/// Die Regeln eines Blatts als `calcext:conditional-formats`. [styleName]
/// liefert den Namen der Formatvorlage zu einer Darstellung.
String condXml(Sheet sh, String Function(CondFmt) styleName) {
  final groups = <String, List<String>>{};
  for (final r in sh.condRules) {
    // Datenbalken kennt der ODS-Schreiber noch nicht.
    if (r.type == 'bar') continue;
    final area = odsAddress(sh.name, r.c1, r.r1, r.c2, r.r2);
    final base = '${_quoted(sh.name)}.${colNameOf(r.c1)}${r.r1 + 1}';
    final String xml;
    if (r.type == 'scale') {
      final b = StringBuffer('<calcext:color-scale>');
      for (var i = 0; i < r.colors.length && i < r.kinds.length; i++) {
        final val = i < r.vals.length ? r.vals[i].replaceAll(',', '.') : '';
        b.write(
          '<calcext:color-scale-entry calcext:value="${odfEsc(val.isEmpty ? '0' : val)}" calcext:type="${_scaleTypes[r.kinds[i]] ?? 'number'}"'
          ' calcext:color="#${(r.colors[i] & 0xFFFFFF).toRadixString(16).padLeft(6, '0')}"/>',
        );
      }
      b.write('</calcext:color-scale>');
      xml = b.toString();
    } else {
      final value = condValue(r);
      if (value == null) continue;
      xml =
          '<calcext:condition calcext:apply-style-name="${styleName(r.fmt)}" calcext:value="${odfEsc(value)}"'
          ' calcext:base-cell-address="${odfEsc(base)}"/>';
    }
    (groups[area] ??= []).add(xml);
  }
  if (groups.isEmpty) return '';
  return '<calcext:conditional-formats>${[
    for (final e in groups.entries) '<calcext:conditional-format calcext:target-range-address="${odfEsc(e.key)}">${e.value.join()}</calcext:conditional-format>',
  ].join()}</calcext:conditional-formats>';
}

/// Liest die Regeln eines Blatts; liefert die Zahl der nicht lesbaren.
int readConditions(Sheet sh, XmlElement table, CondFmt Function(String style) format) {
  var skipped = 0;
  final list = odfChild(table, 'conditional-formats');
  if (list == null) return 0;
  for (final cf in odfChildren(list, 'conditional-format')) {
    final ranges = parseOdsAddresses(odfAttr(cf, 'target-range-address'));
    for (final e in cf.childElements) {
      final n = e.name.local;
      for (final rg in ranges) {
        CondRule? rule;
        if (n == 'condition') {
          rule = condFromValue(odfAttr(e, 'value') ?? '', rg, format(odfAttr(e, 'apply-style-name') ?? ''));
        } else if (n == 'color-scale') {
          final colors = <int>[], kinds = <String>[], vals = <String>[];
          for (final s in odfChildren(e, 'color-scale-entry')) {
            final c = odfColor(odfAttr(s, 'color'));
            if (c == null) continue;
            colors.add(0xFF000000 | int.parse(c.substring(1), radix: 16));
            final kind = _scaleTypes.entries.where((t) => t.value == odfAttr(s, 'type')).firstOrNull?.key ?? 'num';
            kinds.add(kind);
            vals.add(kind == 'min' || kind == 'max' ? '' : (odfAttr(s, 'value') ?? '').replaceAll('.', ','));
          }
          if (colors.length >= 2) {
            rule = CondRule(c1: rg.c1, r1: rg.r1, c2: rg.c2, r2: rg.r2, type: 'scale', colors: colors, kinds: kinds, vals: vals);
          }
        }
        if (rule == null) {
          skipped++;
        } else {
          sh.condRules.add(rule);
        }
      }
    }
  }
  return skipped;
}

// ----------------------------------------------------------- Gültigkeitsregeln

const _valOps = {'ge': '>=', 'le': '<=', 'ne': '!=', 'gt': '>', 'lt': '<', 'eq': '='};

String? _bound(DataValidation v, String s) {
  final t = s.trim();
  if (t.startsWith('=')) return odsExpression(t.substring(1));
  final n = v.kind == 'date' ? parseLiteral(t).value : parseNumber(t);
  if (n is! num) return null;
  return n == n.roundToDouble() ? '${n.round()}' : '$n';
}

/// `table:condition` einer Regel, `null` wenn nicht darstellbar.
String? validationCondition(DataValidation v) {
  if (v.kind == 'list') {
    final a = v.a.trim();
    if (a.startsWith('=')) {
      final e = odsExpression(a.substring(1));
      return e == null ? null : 'of:cell-content-is-in-list($e)';
    }
    final items = [for (final i in a.split(';')) '"${i.trim().replaceAll('"', '""')}"'];
    return 'of:cell-content-is-in-list(${items.join(';')})';
  }
  final two = v.op == 'between' || v.op == 'notBetween';
  final a = _bound(v, v.a), b = two ? _bound(v, v.b) : '';
  if (a == null || b == null) return null;
  final len = v.kind == 'len';
  final type = switch (v.kind) {
    'whole' => 'cell-content-is-whole-number() and ',
    'decimal' => 'cell-content-is-decimal-number() and ',
    'date' => 'cell-content-is-date() and ',
    _ => '',
  };
  final subject = len ? 'cell-content-text-length' : 'cell-content';
  if (two) {
    final not = v.op == 'notBetween' ? '-not' : '';
    return 'of:$type$subject-is$not-between($a,$b)';
  }
  return 'of:$type$subject()${_valOps[v.op] ?? '='}$a';
}

/// Eine Regel ohne Bereich aus `table:content-validation`.
DataValidation? validationFromXml(XmlElement e) {
  var c = (odfAttr(e, 'condition') ?? '').trim();
  if (c.startsWith('of:')) c = c.substring(3);
  final v = DataValidation(c1: 0, r1: 0, c2: 0, r2: 0, allowBlank: odfAttr(e, 'allow-empty-cell') != 'false');
  final error = odfChild(e, 'error-message');
  if (error != null) {
    v.stop = (odfAttr(error, 'message-type') ?? 'stop') == 'stop';
    v.message = [for (final p in odfChildren(error, 'p')) p.innerText].join('\n').trim();
  }
  final list = _call(c, 'cell-content-is-in-list');
  if (list != null) {
    v.kind = 'list';
    if (list.startsWith('"')) {
      v.a = [
        for (final i in splitArguments(list))
          i.length >= 2 && i.startsWith('"') ? i.substring(1, i.length - 1).replaceAll('""', '"') : i,
      ].join(';');
    } else {
      final g = germanExpression(list);
      if (g == null) return null;
      v.a = '=$g';
    }
    return v;
  }
  var kind = '';
  for (final (prefix, k) in const [('cell-content-is-whole-number() and ', 'whole'), ('cell-content-is-decimal-number() and ', 'decimal'), ('cell-content-is-date() and ', 'date')]) {
    if (c.startsWith(prefix)) {
      kind = k;
      c = c.substring(prefix.length);
    }
  }
  if (c.startsWith('cell-content-text-length')) kind = 'len';
  if (kind.isEmpty) return null;
  v.kind = kind;
  String? bound(String s) {
    final n = double.tryParse(s.trim());
    if (n != null) {
      if (kind != 'date') return rawNumber(n);
      final d = serialToDate(n);
      return '${'${d.day}'.padLeft(2, '0')}.${'${d.month}'.padLeft(2, '0')}.${d.year}';
    }
    final g = germanExpression(s.trim());
    return g == null ? null : '=$g';
  }

  final subject = kind == 'len' ? 'cell-content-text-length' : 'cell-content';
  for (final (suffix, op) in const [('-is-between', 'between'), ('-is-not-between', 'notBetween')]) {
    final inner = _call(c, '$subject$suffix');
    if (inner == null) continue;
    final parts = splitArguments(inner);
    if (parts.length != 2) return null;
    final a = bound(parts[0]), b = bound(parts[1]);
    if (a == null || b == null) return null;
    return v
      ..op = op
      ..a = a
      ..b = b;
  }
  final m = RegExp(r'^' + subject + r'\(\)(>=|<=|!=|>|<|=)(.+)$').firstMatch(c);
  if (m == null) return null;
  final a = bound(m.group(2)!);
  if (a == null) return null;
  return v
    ..op = _valOps.entries.firstWhere((x) => x.value == m.group(1)).key
    ..a = a;
}

/// Fasst Zellstreifen gleicher Breite in aufeinanderfolgenden Zeilen zu Rechtecken zusammen.
List<OdsRange> mergeRuns(List<OdsRange> runs) {
  final sorted = [...runs]..sort((a, b) => a.c1 != b.c1 ? a.c1 - b.c1 : (a.c2 != b.c2 ? a.c2 - b.c2 : a.r1 - b.r1));
  final out = <OdsRange>[];
  for (final r in sorted) {
    final last = out.isEmpty ? null : out.last;
    if (last != null && last.c1 == r.c1 && last.c2 == r.c2 && r.r1 <= last.r2 + 1) {
      out[out.length - 1] = (sheet: null, c1: last.c1, r1: last.r1, c2: last.c2, r2: math.max(last.r2, r.r2));
    } else {
      out.add(r);
    }
  }
  // Danach nebeneinanderliegende Rechtecke mit gleichen Zeilen verbinden.
  out.sort((a, b) => a.r1 != b.r1 ? a.r1 - b.r1 : (a.r2 != b.r2 ? a.r2 - b.r2 : a.c1 - b.c1));
  final wide = <OdsRange>[];
  for (final r in out) {
    final last = wide.isEmpty ? null : wide.last;
    if (last != null && last.r1 == r.r1 && last.r2 == r.r2 && r.c1 <= last.c2 + 1) {
      wide[wide.length - 1] = (sheet: null, c1: last.c1, r1: last.r1, c2: math.max(last.c2, r.c2), r2: last.r2);
    } else {
      wide.add(r);
    }
  }
  return wide;
}

// ------------------------------------------------------------ Filter und Namen

String namedRangesXml(Workbook wb) {
  final b = StringBuffer();
  for (final e in wb.names.entries) {
    final bang = e.value.lastIndexOf('!');
    if (bang < 0) continue;
    var sheet = e.value.substring(0, bang);
    if (sheet.startsWith("'")) sheet = sheet.substring(1, sheet.length - 1).replaceAll("''", "'");
    final cells = e.value.substring(bang + 1).split(':');
    final head = '\$${_quoted(sheet)}.';
    final range = cells.length > 1 ? '$head${cells[0]}:.${cells[1]}' : '$head${cells[0]}';
    b.write('<table:named-range table:name="${odfEsc(e.key)}" table:base-cell-address="${odfEsc('$head\$A\$1')}" table:cell-range-address="${odfEsc(range)}"/>');
  }
  return b.isEmpty ? '' : '<table:named-expressions>$b</table:named-expressions>';
}

/// Liest benannte Bereiche (erst wenn alle Blätter vorhanden sind).
int readNamedRanges(Workbook wb, XmlElement body) {
  var skipped = 0;
  for (final list in body.descendantElements.where((e) => e.name.local == 'named-expressions')) {
    for (final n in list.childElements) {
      final name = odfAttr(n, 'name') ?? '';
      final text = (odfAttr(n, 'cell-range-address') ?? '').replaceFirst(':.', ':\$.');
      final m = RegExp(r"^\$?('(?:[^']|'')*'|[^'.]+)\.(\$?[A-Z]+\$?\d+)(?::\$?\.(\$?[A-Z]+\$?\d+))?$").firstMatch(text);
      if (n.name.local != 'named-range' || name.isEmpty || m == null) {
        skipped++;
        continue;
      }
      var sheet = m.group(1)!;
      if (sheet.startsWith("'")) sheet = sheet.substring(1, sheet.length - 1).replaceAll("''", "'");
      final plain = RegExp(r'^[\p{L}_][\p{L}\p{N}_]*$', unicode: true).hasMatch(sheet);
      final ref = '${plain ? sheet : _quoted(sheet)}!${m.group(2)}${m.group(3) == null ? '' : ':${m.group(3)}'}';
      if (!wb.setName(name, ref)) skipped++;
    }
  }
  return skipped;
}

String databaseRangesXml(Workbook wb) {
  final b = StringBuffer();
  for (var si = 0; si < wb.sheets.length; si++) {
    final sh = wb.sheets[si];
    final f = sh.filter;
    if (f == null) continue;
    final conditions = StringBuffer();
    for (final e in f.hide.entries) {
      if (e.value.isEmpty || e.key < f.c1 || e.key > f.c2) continue;
      final shown = <String>{};
      for (var r = f.r1 + 1; r <= math.min(f.r2, sh.maxRow); r++) {
        final t = wb.displayAt(si, e.key, r);
        if (!e.value.contains(t)) shown.add(t);
      }
      final first = shown.isEmpty ? '' : shown.first;
      conditions.write(
        '<table:filter-condition table:field-number="${e.key - f.c1}" table:value="${odfEsc(first)}" table:operator="=">'
        '${[for (final s in shown) '<table:filter-set-item table:value="${odfEsc(s)}"/>'].join()}</table:filter-condition>',
      );
    }
    b.write(
      '<table:database-range table:name="__Anonymous_Sheet_DB__$si" table:target-range-address="${odfEsc(odsAddress(sh.name, f.c1, f.r1, f.c2, f.r2))}" table:display-filter-buttons="true">'
      '${conditions.isEmpty ? '' : '<table:filter><table:filter-and>$conditions</table:filter-and></table:filter>'}</table:database-range>',
    );
  }
  return b.isEmpty ? '' : '<table:database-ranges>$b</table:database-ranges>';
}

// ------------------------------------------------------------------ Fixierung

String settingsXml(Workbook wb) {
  String item(String name, String type, Object value) => '<config:config-item config:name="$name" config:type="$type">$value</config:config-item>';
  final tables = StringBuffer();
  for (final sh in wb.sheets) {
    if (sh.freezeCols == 0 && sh.freezeRows == 0) continue;
    tables.write(
      '<config:config-item-map-entry config:name="${odfEsc(sh.name)}">'
      '${item('HorizontalSplitMode', 'short', sh.freezeCols > 0 ? 2 : 0)}'
      '${item('VerticalSplitMode', 'short', sh.freezeRows > 0 ? 2 : 0)}'
      '${item('HorizontalSplitPosition', 'int', sh.freezeCols)}'
      '${item('VerticalSplitPosition', 'int', sh.freezeRows)}'
      '${item('PositionRight', 'int', sh.freezeCols)}'
      '${item('PositionBottom', 'int', sh.freezeRows)}'
      '</config:config-item-map-entry>',
    );
  }
  return '$odfXmlHead<office:document-settings $odfNs xmlns:config="urn:oasis:names:tc:opendocument:xmlns:config:1.0" '
      'xmlns:ooo="http://openoffice.org/2004/office" office:version="1.3"><office:settings>'
      '<config:config-item-set config:name="ooo:view-settings"><config:config-item-map-indexed config:name="Views">'
      '<config:config-item-map-entry><config:config-item-map-named config:name="Tables">$tables</config:config-item-map-named>'
      '</config:config-item-map-entry></config:config-item-map-indexed></config:config-item-set></office:settings></office:document-settings>';
}

void readFreeze(Workbook wb, XmlElement? settings) {
  if (settings == null) return;
  for (final map in settings.descendantElements.where((e) => odfAttr(e, 'name') == 'Tables')) {
    for (final entry in map.childElements) {
      final sh = wb.sheets.where((s) => s.name == odfAttr(entry, 'name')).firstOrNull;
      if (sh == null) continue;
      final values = {for (final i in entry.childElements) odfAttr(i, 'name') ?? '': int.tryParse(i.innerText.trim()) ?? 0};
      if (values['HorizontalSplitMode'] == 2) sh.freezeCols = (values['HorizontalSplitPosition'] ?? 0).clamp(0, 200);
      if (values['VerticalSplitMode'] == 2) sh.freezeRows = (values['VerticalSplitPosition'] ?? 0).clamp(0, 200);
    }
  }
}

// -------------------------------------------------------------- Verknüpfungen

/// ODF-Ziel → Feder-Ziel, `null` für unerlaubte oder relative Ziele.
String? linkFromOdf(String href) {
  if (href.startsWith('#')) {
    final r = parseOdsAddresses(href.substring(1)).firstOrNull;
    if (r == null || r.sheet == null) return null;
    final plain = RegExp(r'^[\p{L}_][\p{L}\p{N}_]*$', unicode: true).hasMatch(r.sheet!);
    return SheetLink.normalize('#${plain ? r.sheet : _quoted(r.sheet!)}!${colNameOf(r.c1)}${r.r1 + 1}');
  }
  return RegExp(r'^[a-zA-Z][a-zA-Z0-9+.-]*:').hasMatch(href) ? SheetLink.normalize(href) : null;
}

String linkToOdf(String target) {
  if (!target.startsWith('#')) return target;
  final t = target.substring(1);
  final bang = t.lastIndexOf('!');
  if (bang < 0) return target;
  return '#${t.substring(0, bang)}.${t.substring(bang + 1)}';
}

// ------------------------------------------------------------------ Diagramme

const _chartClass = {'column': 'chart:bar', 'bar': 'chart:bar', 'line': 'chart:line', 'pie': 'chart:circle', 'scatter': 'chart:scatter', 'radar': 'chart:radar', 'waterfall': 'chart:bar'};

/// `content.xml` des eingebetteten Diagrammobjekts.
String chartContentXml(Workbook wb, int si, SheetChart c) {
  final data = c.dataSheet(wb, si);
  final di = data < 0 ? si : data;
  final sh = wb.sheets[di];
  String cm(double px) => '${(px / 2 * 2.54 / 72).toStringAsFixed(3)}cm';
  final catStart = c.byRows ? c.left : c.top;
  final catEnd = c.byRows ? c.c2 : c.r2;
  final first = c.byRows ? c.top : c.left;
  final labelLine = c.lc ?? (c.byRows ? c.r1 : c.c1);
  var last = c.byRows ? c.r2 : c.c2;
  if (c.type == 'pie') last = first;
  final hasNames = c.byRows ? c.labels : c.header;
  final hasCats = c.byRows ? c.header : c.labels;

  String line(int i, int from, int to) => c.byRows ? odsAddress(sh.name, from, i, to, i) : odsAddress(sh.name, i, from, i, to);
  String cellOf(int series, int cat) => c.byRows ? wb.displayAt(di, cat, series) : wb.displayAt(di, series, cat);
  Object? valueOf(int series, int cat) => c.byRows ? wb.valueAt(di, cat, series) : wb.valueAt(di, series, cat);
  String nameOf(int series) => c.byRows ? wb.displayAt(di, c.c1, series) : wb.displayAt(di, series, c.r1);
  String catOf(int cat) => c.byRows ? wb.displayAt(di, cat, labelLine) : wb.displayAt(di, labelLine, cat);

  final series = StringBuffer();
  for (var i = first; i <= last; i++) {
    final label = hasNames ? ' chart:label-cell-address="${odfEsc(c.byRows ? odsAddress(sh.name, c.c1, i, c.c1, i) : odsAddress(sh.name, i, c.r1, i, c.r1))}"' : '';
    series.write(
      '<chart:series chart:values-cell-range-address="${odfEsc(line(i, catStart, catEnd))}"$label chart:class="${_chartClass[c.type]}">'
      '<chart:data-point chart:repeated="${catEnd - catStart + 1}"/></chart:series>',
    );
  }
  final cats = hasCats ? '<chart:categories table:cell-range-address="${odfEsc(line(labelLine, catStart, catEnd))}"/>' : '';

  String textCell(String t) => '<table:table-cell office:value-type="string"><text:p>${odfText(t)}</text:p></table:table-cell>';
  final rows = StringBuffer('<table:table-header-rows><table:table-row><table:table-cell><text:p/></table:table-cell>');
  for (var i = first; i <= last; i++) {
    rows.write(textCell(hasNames ? nameOf(i) : ''));
  }
  rows.write('</table:table-row></table:table-header-rows><table:table-rows>');
  for (var k = catStart; k <= math.min(catEnd, catStart + 999); k++) {
    rows.write('<table:table-row>${textCell(hasCats ? catOf(k) : '${k - catStart + 1}')}');
    for (var i = first; i <= last; i++) {
      final v = valueOf(i, k);
      rows.write(v is num ? '<table:table-cell office:value-type="float" office:value="$v"><text:p>${odfText(cellOf(i, k))}</text:p></table:table-cell>' : '<table:table-cell/>');
    }
    rows.write('</table:table-row>');
  }
  rows.write('</table:table-rows>');

  return '$odfXmlHead<office:document-content $odfNs xmlns:chart="urn:oasis:names:tc:opendocument:xmlns:chart:1.0" office:version="1.3">'
      '<office:automatic-styles>'
      '<style:style style:name="plot" style:family="chart"><style:chart-properties chart:vertical="${c.type == 'bar'}" chart:include-hidden-cells="false"/></style:style>'
      '</office:automatic-styles><office:body><office:chart>'
      '<chart:chart svg:width="${cm(c.w)}" svg:height="${cm(c.h)}" xlink:href=".." xlink:type="simple" chart:class="${_chartClass[c.type]}"${c.type == 'waterfall' ? ' xmlns:feder="urn:feder" feder:kind="waterfall"' : ''}>'
      '${c.title.isEmpty ? '' : '<chart:title><text:p>${odfText(c.title)}</text:p></chart:title>'}'
      '${c.legend ? '<chart:legend chart:legend-position="end"/>' : ''}'
      '<chart:plot-area chart:style-name="plot" chart:data-source-has-labels="${hasNames && hasCats ? 'both' : (hasNames ? (c.byRows ? 'column' : 'row') : (hasCats ? (c.byRows ? 'row' : 'column') : 'none'))}" '
      'table:cell-range-address="${odfEsc(odsAddress(sh.name, c.c1, c.r1, c.c2, c.r2))}">'
      '<chart:axis chart:dimension="x" chart:name="primary-x">$cats</chart:axis>'
      '<chart:axis chart:dimension="y" chart:name="primary-y"><chart:grid chart:class="major"/></chart:axis>'
      '$series</chart:plot-area>'
      '<table:table table:name="local-table"><table:table-header-columns><table:table-column/></table:table-header-columns>'
      '<table:table-columns><table:table-column table:number-columns-repeated="${math.max(1, last - first + 1)}"/></table:table-columns>$rows</table:table>'
      '</chart:chart></office:chart></office:body></office:document-content>';
}

/// Liest ein Diagrammobjekt. `null`, wenn Art oder Datenbereich nicht darstellbar sind.
SheetChart? chartFromXml(XmlNode root, String sheetName) {
  final chart = root.descendantElements.where((e) => e.name.local == 'chart' && odfAttr(e, 'class') != null).firstOrNull;
  if (chart == null) return null;
  final plot = odfChild(chart, 'plot-area');
  if (plot == null) return null;
  var vertical = false;
  final styleName = odfAttr(plot, 'style-name');
  for (final s in root.descendantElements) {
    if (s.name.local == 'style' && odfAttr(s, 'name') == styleName) {
      vertical = odfAttr(odfChild(s, 'chart-properties'), 'vertical') == 'true';
    }
  }
  final type = switch (odfAttr(chart, 'class')?.split(':').last) {
    'bar' => chart.attributes.any((a) => a.name.local == 'kind' && a.value == 'waterfall') ? 'waterfall' : (vertical ? 'bar' : 'column'),
    'scatter' => 'scatter',
    'radar' => 'radar',
    'line' => 'line',
    'circle' => 'pie',
    _ => null,
  };
  if (type == null) return null;

  OdsRange? range(String? a) {
    final r = parseOdsAddresses(a).firstOrNull;
    return r == null || (r.sheet != null && r.sheet != sheetName) ? null : r;
  }

  final values = <OdsRange>[];
  final names = <OdsRange?>[];
  for (final s in odfChildren(plot, 'series')) {
    // Gemischte Diagramme (z. B. Säulen mit Linie) gibt es in Feder nicht.
    final own = odfAttr(s, 'class');
    if (own != null && own != odfAttr(chart, 'class')) return null;
    final v = range(odfAttr(s, 'values-cell-range-address'));
    if (v == null) return null;
    values.add(v);
    names.add(range(odfAttr(s, 'label-cell-address')));
  }
  if (values.isEmpty) return null;
  OdsRange? cats;
  for (final axis in odfChildren(plot, 'axis')) {
    final c = odfChild(axis, 'categories');
    if (c != null) cats = range(odfAttr(c, 'table:cell-range-address') ?? odfAttr(c, 'cell-range-address'));
  }
  final byRows = values.first.r1 == values.first.r2 && values.first.c1 != values.first.c2;
  int lineOf(OdsRange r) => byRows ? r.r1 : r.c1;
  int from(OdsRange r) => byRows ? r.c1 : r.r1;
  int to(OdsRange r) => byRows ? r.c2 : r.r2;
  for (var i = 0; i < values.length; i++) {
    final v = values[i];
    final single = byRows ? v.r1 == v.r2 : v.c1 == v.c2;
    if (!single || lineOf(v) != lineOf(values.first) + i || from(v) != from(values.first) || to(v) != to(values.first)) return null;
  }
  final start = from(values.first), end = to(values.first), firstLine = lineOf(values.first), lastLine = lineOf(values.last);
  final hasNames = names.first != null;
  for (var i = 0; i < names.length; i++) {
    final n = names[i];
    if (hasNames != (n != null)) return null;
    if (n != null && (lineOf(n) != firstLine + i || from(n) != start - 1)) return null;
  }
  final hasCats = cats != null;
  if (cats != null && (lineOf(cats) != firstLine - 1 || from(cats) != start || to(cats) != end)) return null;
  final lineStart = firstLine - (hasCats ? 1 : 0), pointStart = start - (hasNames ? 1 : 0);
  if (lineStart < 0 || pointStart < 0) return null;
  final title = odfChild(chart, 'title');
  return SheetChart(
    type: type,
    c1: byRows ? pointStart : lineStart,
    r1: byRows ? lineStart : pointStart,
    c2: byRows ? end : lastLine,
    r2: byRows ? lastLine : end,
    title: title == null ? '' : [for (final p in odfChildren(title, 'p')) p.innerText].join(' ').trim(),
    header: byRows ? hasCats : hasNames,
    labels: byRows ? hasNames : hasCats,
    byRows: byRows,
    legend: odfChild(chart, 'legend') != null,
  );
}

/// Zeichenkette als `protection-key` (Excel-Kurzprüfsumme, zwei Byte).
String? protectionKey(String? hex) {
  final v = int.tryParse(hex ?? '', radix: 16);
  return v == null ? null : base64Encode([v >> 8, v & 0xff]);
}
