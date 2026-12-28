import 'package:saber/components/theming/feder_context_menu.dart';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:saber/data/sheet/sheet_cond.dart';
import 'package:saber/data/sheet/sheet_format.dart';
import 'package:saber/data/sheet/sheet_formula.dart';
import 'package:saber/data/sheet/sheet_model.dart';
import 'package:saber/pages/sheet/sheet_grid.dart';

/// Fertige Farbskalen: Name, Farben, Punktarten, Werte.
const _scalePresets = <(String, List<int>, List<String>, List<String>)>[
  ('Grün – Gelb – Rot', [0xFF63BE7B, 0xFFFFEB84, 0xFFF8696B], ['min', 'percentile', 'max'], ['0', '50', '0']),
  ('Rot – Gelb – Grün', [0xFFF8696B, 0xFFFFEB84, 0xFF63BE7B], ['min', 'percentile', 'max'], ['0', '50', '0']),
  ('Blau – Weiß – Rot', [0xFF5A8AC6, 0xFFFCFCFF, 0xFFF8696B], ['min', 'percentile', 'max'], ['0', '50', '0']),
  ('Weiß – Grün', [0xFFFFFFFF, 0xFF63BE7B], ['min', 'max'], ['0', '0']),
  ('Weiß – Rot', [0xFFFFFFFF, 0xFFF8696B], ['min', 'max'], ['0', '0']),
  ('Weiß – Blau', [0xFFFFFFFF, 0xFF5A8AC6], ['min', 'max'], ['0', '0']),
];

const _fillChoices = <(String, int)>[
  ('Rot', 0xFFFFC7CE),
  ('Gelb', 0xFFFFEB9C),
  ('Grün', 0xFFC6EFCE),
  ('Blau', 0xFFBDD7EE),
  ('Orange', 0xFFF8CBAD),
  ('Grau', 0xFFD9D9D9),
];

const _barChoices = <(String, int)>[
  ('Blau', 0xFF5A8AC6),
  ('Grün', 0xFF63BE7B),
  ('Orange', 0xFFD9822B),
  ('Rot', 0xFFF8696B),
];

const _textChoices = <(String, int)>[
  ('Dunkelrot', 0xFF9C0006),
  ('Dunkelgelb', 0xFF9C5700),
  ('Dunkelgrün', 0xFF006100),
  ('Dunkelblau', 0xFF1F3864),
  ('Weiß', 0xFFFFFFFF),
  ('Schwarz', 0xFF000000),
];

const _typeNames = {
  'cell': 'Zellwert',
  'text': 'Text',
  'expr': 'Formel',
  'scale': 'Farbskala',
  'bar': 'Datenbalken',
  'top': 'Höchste / niedrigste Werte',
  'avg': 'Durchschnitt',
  'dup': 'Doppelte / eindeutige Werte',
  'blank': 'Leere Zellen',
};

CellRange? _parseRange(String t) {
  final parts = t.trim().replaceAll(r'$', '').split(':');
  if (parts.isEmpty || parts.length > 2) return null;
  final a = parseCellRef(parts.first.trim());
  final b = parseCellRef((parts.length > 1 ? parts[1] : parts.first).trim());
  if (a == null || b == null) return null;
  return (
    c1: math.min(a.col, b.col),
    r1: math.min(a.row, b.row),
    c2: math.max(a.col, b.col),
    r2: math.max(a.row, b.row),
  );
}

String _rangeText(int c1, int r1, int c2, int r2) =>
    c1 == c2 && r1 == r2 ? cellName(c1, r1) : '${cellName(c1, r1)}:${cellName(c2, r2)}';

/// Aus der Eingabe einen Formeltext machen: „=…“ bleibt Formel, Zahlen und
/// Datumsangaben werden Zahlen, alles andere ist Text.
String? _argText(String input) {
  final t = input.trim();
  if (t.isEmpty) return null;
  String? f;
  if (t.startsWith('=')) {
    f = t.substring(1);
  } else if (t.startsWith('"')) {
    f = t;
  } else {
    final lit = parseLiteral(t).value;
    f = lit is double ? formatGeneral(lit) : '"${t.replaceAll('"', '""')}"';
  }
  try {
    FormulaParser.parse(f);
  } catch (_) {
    return null;
  }
  return f;
}

/// Liste der Regeln mit Anlegen, Bearbeiten und Löschen. [before] läuft vor jeder
/// Änderung (Rückgängig sichern), [after] danach (Speichern, Neuzeichnen).
Future<void> showCondManager(
  BuildContext context, {
  required Workbook wb,
  required int si,
  required CellRange sel,
  required Future<int?> Function(String title) pickColor,
  required VoidCallback before,
  required VoidCallback after,
}) {
  return showDialog<void>(useRootNavigator: false, 
    context: context,
    builder: (c) => StatefulBuilder(
      builder: (c, setState) {
        final rules = wb.sheets[si].condRules;
        return AlertDialog(
          title: const Text('Bedingte Formatierung'),
          content: SizedBox(
            width: 460,
            child: rules.isEmpty
                ? const Text('Noch keine Regeln auf diesem Blatt.')
                : ListView(
                    shrinkWrap: true,
                    children: [
                      for (var i = 0; i < rules.length; i++)
                        ListTile(
                          dense: true,
                          leading: CircleAvatar(
                            radius: 10,
                            backgroundColor: rules[i].type == 'scale' || rules[i].type == 'bar'
                                ? Color(rules[i].colors.isEmpty ? 0xFFCCCCCC : rules[i].colors.last)
                                : Color(rules[i].fmt.fill ?? 0xFFFFFFFF),
                            child: rules[i].fmt.color == null
                                ? null
                                : Icon(Icons.text_fields, size: 12, color: Color(rules[i].fmt.color!)),
                          ),
                          title: Text(rules[i].label),
                          onTap: () async {
                            final r = await showCondRuleEditor(c, wb: wb, si: si, initial: rules[i], range: sel, pickColor: pickColor);
                            if (r == null) return;
                            before();
                            wb.replaceCond(si, i, r);
                            after();
                            setState(() {});
                          },
                          trailing: IconButton(
                            tooltip: 'Regel löschen',
                            icon: const Icon(Icons.delete_outline),
                            onPressed: () {
                              before();
                              wb.removeCond(si, i);
                              after();
                              setState(() {});
                            },
                          ),
                        ),
                    ],
                  ),
          ),
          actions: [
            TextButton(
              onPressed: () async {
                final r = await showCondRuleEditor(c, wb: wb, si: si, range: sel, pickColor: pickColor);
                if (r == null) return;
                before();
                wb.addCond(si, r);
                after();
                setState(() {});
              },
              child: const Text('Neue Regel'),
            ),
            TextButton(onPressed: () => Navigator.of(c).pop(), child: const Text('Schließen')),
          ],
        );
      },
    ),
  );
}

/// Dialog zum Anlegen oder Ändern einer Regel. `null` bei Abbruch.
Future<CondRule?> showCondRuleEditor(
  BuildContext context, {
  required Workbook wb,
  required int si,
  required CellRange range,
  required Future<int?> Function(String title) pickColor,
  CondRule? initial,
}) {
  var type = initial?.type ?? 'cell';
  var op = initial?.op ?? '';
  var preset = 0;
  var rank = initial?.rank ?? 10;
  var percent = initial?.percent ?? false;
  var barColor = initial?.type == 'bar' && initial!.colors.isNotEmpty ? initial.colors.first : _barChoices.first.$2;
  var fmt = initial?.fmt ?? const CondFmt(fill: 0xFFFFC7CE, color: 0xFF9C0006);
  String? error;
  final a1 = TextEditingController(
    text: initial == null || initial.args.isEmpty ? '' : (initial.type == 'expr' ? '=${initial.args[0]}' : initial.args[0]),
  );
  final a2 = TextEditingController(text: initial != null && initial.args.length > 1 ? initial.args[1] : '');
  final rankCtl = TextEditingController(text: '$rank');
  final rangeCtl = TextEditingController(
    text: initial != null
        ? _rangeText(initial.c1, initial.r1, initial.c2, initial.r2)
        : _rangeText(range.c1, range.r1, range.c2, range.r2),
  );

  String defaultOp(String t) => switch (t) {
    'cell' => 'gt',
    'text' => 'contains',
    'top' => 'top',
    'avg' => 'above',
    'dup' => 'dup',
    'blank' => 'blank',
    _ => '',
  };
  if (op.isEmpty) op = defaultOp(type);

  return showDialog<CondRule>(useRootNavigator: false, 
    context: context,
    builder: (c) => StatefulBuilder(
      builder: (c, setState) {
        Widget chips(List<(String, int)> choices, int? current, void Function(int?) set) => Wrap(
          spacing: 6,
          runSpacing: 4,
          children: [
            for (final (name, col) in choices)
              Tooltip(
                message: name,
                child: GestureDetector(
                  onTap: () => setState(() => set(current == col ? null : col)),
                  child: Container(
                    width: 28,
                    height: 28,
                    decoration: BoxDecoration(
                      color: Color(col),
                      border: Border.all(width: current == col ? 3 : 1, color: current == col ? Theme.of(c).colorScheme.primary : Colors.black38),
                      borderRadius: BorderRadius.circular(4),
                    ),
                  ),
                ),
              ),
            IconButton(
              tooltip: 'Eigene Farbe …',
              visualDensity: VisualDensity.compact,
              icon: const Icon(Icons.palette_outlined),
              onPressed: () async {
                final v = await pickColor('Farbe');
                if (v == null) return;
                setState(() => set(v == -1 ? null : v));
              },
            ),
          ],
        );

        Widget opMenu(Map<String, String> items) => DropdownButtonFormField<String>(
          initialValue: items.containsKey(op) ? op : items.keys.first,
          items: [for (final e in items.entries) DropdownMenuItem(value: e.key, child: Text(e.value))],
          onChanged: (v) => setState(() => op = v ?? op),
        );

        final cs = <Widget>[
          DropdownButtonFormField<String>(
            initialValue: type,
            decoration: const InputDecoration(labelText: 'Regeltyp'),
            items: [for (final e in _typeNames.entries) DropdownMenuItem(value: e.key, child: Text(e.value))],
            onChanged: (v) => setState(() {
              type = v ?? type;
              op = defaultOp(type);
              error = null;
            }),
          ),
          const SizedBox(height: 8),
        ];
        switch (type) {
          case 'cell':
            cs.add(opMenu(CondRule.cellOps));
            cs.add(
              TextField(contextMenuBuilder: federContextMenu, 
                controller: a1,
                decoration: const InputDecoration(labelText: 'Wert', hintText: '100, Text oder =A1'),
              ),
            );
            if (op == 'between' || op == 'nbetween') {
              cs.add(TextField(contextMenuBuilder: federContextMenu, controller: a2, decoration: const InputDecoration(labelText: 'und')));
            }
          case 'text':
            cs.add(opMenu(CondRule.textOps));
            cs.add(TextField(contextMenuBuilder: federContextMenu, controller: a1, decoration: const InputDecoration(labelText: 'Text')));
          case 'expr':
            cs.add(
              TextField(contextMenuBuilder: federContextMenu, 
                controller: a1,
                decoration: const InputDecoration(
                  labelText: 'Formel',
                  helperText: 'Bezüge gelten für die erste Zelle des Bereichs, z. B. =\$B1="offen"',
                  helperMaxLines: 2,
                ),
              ),
            );
          case 'scale':
            cs.add(
              DropdownButtonFormField<int>(
                initialValue: preset,
                decoration: const InputDecoration(labelText: 'Farbskala'),
                items: [
                  for (var i = 0; i < _scalePresets.length; i++) DropdownMenuItem(value: i, child: Text(_scalePresets[i].$1)),
                ],
                onChanged: (v) => setState(() => preset = v ?? 0),
              ),
            );
          case 'bar':
            cs.add(const SizedBox(height: 8));
            cs.add(const Text('Balkenfarbe'));
            cs.add(chips(_barChoices, barColor, (v) => barColor = v ?? barColor));
          case 'top':
            cs.add(opMenu(const {'top': 'Höchste', 'bottom': 'Niedrigste'}));
            cs.add(
              Row(
                children: [
                  Expanded(
                    child: TextField(contextMenuBuilder: federContextMenu, 
                      controller: rankCtl,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(labelText: 'Anzahl'),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Checkbox(value: percent, onChanged: (v) => setState(() => percent = v ?? false)),
                  const Text('Prozent'),
                ],
              ),
            );
          case 'avg':
            cs.add(
              opMenu(const {
                'above': 'Über dem Durchschnitt',
                'below': 'Unter dem Durchschnitt',
                'aboveEq': 'Mindestens Durchschnitt',
                'belowEq': 'Höchstens Durchschnitt',
              }),
            );
          case 'dup':
            cs.add(opMenu(const {'dup': 'Doppelte Werte', 'unique': 'Eindeutige Werte'}));
          case 'blank':
            cs.add(opMenu(const {'blank': 'Leer', 'notblank': 'Nicht leer'}));
        }
        cs.add(const SizedBox(height: 8));
        cs.add(TextField(contextMenuBuilder: federContextMenu, controller: rangeCtl, decoration: const InputDecoration(labelText: 'Bereich', hintText: 'A1:C20')));
        if (type != 'scale' && type != 'bar') {
          cs.addAll([
            const SizedBox(height: 12),
            const Text('Hintergrund'),
            chips(_fillChoices, fmt.fill, (v) => fmt = CondFmt(fill: v, color: fmt.color, bold: fmt.bold, italic: fmt.italic, strike: fmt.strike, underline: fmt.underline)),
            const SizedBox(height: 8),
            const Text('Schriftfarbe'),
            chips(_textChoices, fmt.color, (v) => fmt = CondFmt(fill: fmt.fill, color: v, bold: fmt.bold, italic: fmt.italic, strike: fmt.strike, underline: fmt.underline)),
            Wrap(
              spacing: 8,
              children: [
                FilterChip(
                  label: const Text('Fett'),
                  selected: fmt.bold,
                  onSelected: (v) => setState(() => fmt = CondFmt(fill: fmt.fill, color: fmt.color, bold: v, italic: fmt.italic, strike: fmt.strike, underline: fmt.underline)),
                ),
                FilterChip(
                  label: const Text('Kursiv'),
                  selected: fmt.italic,
                  onSelected: (v) => setState(() => fmt = CondFmt(fill: fmt.fill, color: fmt.color, bold: fmt.bold, italic: v, strike: fmt.strike, underline: fmt.underline)),
                ),
                FilterChip(
                  label: const Text('Durchgestrichen'),
                  selected: fmt.strike,
                  onSelected: (v) => setState(() => fmt = CondFmt(fill: fmt.fill, color: fmt.color, bold: fmt.bold, italic: fmt.italic, strike: v, underline: fmt.underline)),
                ),
              ],
            ),
          ]);
        }
        if (error != null) {
          cs.add(Padding(padding: const EdgeInsets.only(top: 8), child: Text(error!, style: TextStyle(color: Theme.of(c).colorScheme.error))));
        }

        void save() {
          final rg = _parseRange(rangeCtl.text);
          if (rg == null) {
            setState(() => error = 'Der Bereich ist ungültig (Beispiel: A1:C20).');
            return;
          }
          final List<String> args = [];
          if (type == 'cell' || type == 'expr') {
            final t1 = _argText(a1.text);
            if (t1 == null) {
              setState(() => error = 'Der Wert oder die Formel ist leer oder ungültig.');
              return;
            }
            args.add(t1);
            if (type == 'cell' && (op == 'between' || op == 'nbetween')) {
              final t2 = _argText(a2.text);
              if (t2 == null) {
                setState(() => error = 'Der zweite Wert fehlt oder ist ungültig.');
                return;
              }
              args.add(t2);
            }
          } else if (type == 'text') {
            if (a1.text.isEmpty) {
              setState(() => error = 'Gib einen Text ein.');
              return;
            }
            args.add(a1.text);
          }
          final r = (int.tryParse(rankCtl.text) ?? 10).clamp(1, 1000);
          CondRule rule;
          if (type == 'bar') {
            rule = CondRule(c1: rg.c1, r1: rg.r1, c2: rg.c2, r2: rg.r2, type: 'bar', colors: [barColor], kinds: ['min', 'max'], vals: ['0', '0']);
          } else if (type == 'scale') {
            final p = _scalePresets[preset];
            rule = CondRule(c1: rg.c1, r1: rg.r1, c2: rg.c2, r2: rg.r2, type: 'scale', colors: [...p.$2], kinds: [...p.$3], vals: [...p.$4]);
          } else {
            rule = CondRule(
              c1: rg.c1,
              r1: rg.r1,
              c2: rg.c2,
              r2: rg.r2,
              type: type,
              op: op,
              args: args,
              fmt: fmt,
              rank: r,
              percent: type == 'top' && percent,
            );
            if (fmt.isEmpty) {
              setState(() => error = 'Wähle mindestens eine Farbe oder einen Schriftstil.');
              return;
            }
          }
          Navigator.of(c).pop(rule);
        }

        return AlertDialog(
          title: Text(initial == null ? 'Neue Regel' : 'Regel ändern'),
          content: SizedBox(width: 460, child: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: cs))),
          actions: [
            TextButton(onPressed: () => Navigator.of(c).pop(), child: const Text('Abbrechen')),
            FilledButton(onPressed: save, child: const Text('OK')),
          ],
        );
      },
    ),
  );
}
