import 'package:saber/components/theming/feder_context_menu.dart';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:saber/data/sheet/sheet_chart.dart';
import 'package:saber/data/sheet/sheet_formula.dart';

({int c1, int r1, int c2, int r2})? _parseRange(String t) {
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

/// Dialog zum Anlegen oder Ändern eines Diagramms. `null` bei Abbruch.
Future<SheetChart?> showChartEditor(BuildContext context, SheetChart initial, {required bool isNew}) {
  var type = initial.type;
  var header = initial.header;
  var labels = initial.labels;
  var byRows = initial.byRows;
  var legend = initial.legend;
  String? error;
  final title = TextEditingController(text: initial.title);
  final range = TextEditingController(
    text: initial.c1 == initial.c2 && initial.r1 == initial.r2
        ? cellName(initial.c1, initial.r1)
        : '${cellName(initial.c1, initial.r1)}:${cellName(initial.c2, initial.r2)}',
  );
  return showDialog<SheetChart>(useRootNavigator: false, 
    context: context,
    builder: (c) => StatefulBuilder(
      builder: (c, setState) => AlertDialog(
        title: Text(isNew ? 'Diagramm einfügen' : 'Diagramm ändern'),
        content: SizedBox(
          width: 440,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                DropdownButtonFormField<String>(
                  initialValue: type,
                  decoration: const InputDecoration(labelText: 'Typ'),
                  items: [for (final e in SheetChart.typeNames.entries) DropdownMenuItem(value: e.key, child: Text(e.value))],
                  onChanged: (v) => setState(() => type = v ?? type),
                ),
                TextField(contextMenuBuilder: federContextMenu, controller: title, decoration: const InputDecoration(labelText: 'Titel (optional)')),
                TextField(contextMenuBuilder: federContextMenu, 
                  controller: range,
                  decoration: InputDecoration(
                    labelText: 'Datenbereich',
                    hintText: 'A1:C6',
                    helperText: initial.src == null ? null : 'Zahlen vom Blatt „${initial.src}“',
                  ),
                ),
                CheckboxListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  value: header,
                  onChanged: (v) => setState(() => header = v ?? header),
                  title: const Text('Erste Zeile enthält Überschriften'),
                ),
                CheckboxListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  value: labels,
                  onChanged: (v) => setState(() => labels = v ?? labels),
                  title: const Text('Erste Spalte enthält Beschriftungen'),
                ),
                CheckboxListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  value: byRows,
                  onChanged: (v) => setState(() => byRows = v ?? byRows),
                  title: const Text('Reihen stehen in Zeilen'),
                ),
                CheckboxListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  value: legend,
                  onChanged: (v) => setState(() => legend = v ?? legend),
                  title: const Text('Legende anzeigen'),
                ),
                if (error != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: Text(error!, style: TextStyle(color: Theme.of(c).colorScheme.error)),
                  ),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.of(c).pop(), child: const Text('Abbrechen')),
          FilledButton(
            onPressed: () {
              final rg = _parseRange(range.text);
              if (rg == null) {
                setState(() => error = 'Der Bereich ist ungültig (Beispiel: A1:C6).');
                return;
              }
              final ch = initial.copy()
                ..type = type
                ..title = title.text.trim()
                ..c1 = rg.c1
                ..r1 = rg.r1
                ..c2 = rg.c2
                ..r2 = rg.r2
                ..header = header
                ..labels = labels
                ..byRows = byRows
                ..legend = legend;
              // Eigene Rubrikenspalte gilt nur für den bisherigen Bereich.
              if (ch.c1 != initial.c1 ||
                  ch.r1 != initial.r1 ||
                  ch.c2 != initial.c2 ||
                  ch.r2 != initial.r2 ||
                  ch.byRows != initial.byRows) {
                ch.lc = null;
              }
              Navigator.of(c).pop(ch);
            },
            child: const Text('OK'),
          ),
        ],
      ),
    ),
  );
}
