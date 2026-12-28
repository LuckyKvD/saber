import 'package:flutter/material.dart';
import 'package:saber/components/theming/feder_context_menu.dart';
import 'package:saber/data/sheet/sheet_formula.dart';
import 'package:saber/data/sheet/sheet_model.dart';
import 'package:saber/data/sheet/sheet_pivot.dart';

/// Fragt Quellbereich und Felder ab. Liefert `null` bei Abbruch.
Future<SheetPivot?> showPivotDialog(BuildContext context, Workbook wb, SheetPivot start) => showDialog<SheetPivot>(
  useRootNavigator: false,
  context: context,
  builder: (_) => _PivotDialog(wb: wb, start: start),
);

class _PivotDialog extends StatefulWidget {
  const _PivotDialog({required this.wb, required this.start});

  final Workbook wb;
  final SheetPivot start;

  @override
  State<_PivotDialog> createState() => _PivotDialogState();
}

class _PivotDialogState extends State<_PivotDialog> {
  late final SheetPivot p = SheetPivot(
    source: widget.start.source,
    c1: widget.start.c1,
    r1: widget.start.r1,
    c2: widget.start.c2,
    r2: widget.start.r2,
    col: widget.start.col,
    row: widget.start.row,
    rows: [...widget.start.rows],
    column: widget.start.column,
    values: [for (final v in widget.start.values) PivotValue(v.field, v.agg)],
  );
  late final _range = TextEditingController(text: '${cellName(p.c1, p.r1)}:${cellName(p.c2, p.r2)}');
  String? _rangeError;

  @override
  void dispose() {
    _range.dispose();
    super.dispose();
  }

  void _applyRange(String text) {
    final parts = text.trim().toUpperCase().split(':');
    final a = parseCellRef(parts.first);
    final b = parts.length == 2 ? parseCellRef(parts[1]) : null;
    setState(() {
      if (a == null || b == null || b.row <= a.row || b.col < a.col) {
        _rangeError = 'Bereich mit Überschriftenzeile angeben, z. B. A1:D20';
        return;
      }
      _rangeError = null;
      p
        ..c1 = a.col
        ..r1 = a.row
        ..c2 = b.col
        ..r2 = b.row;
      p.rows.removeWhere((f) => f >= p.fields);
      p.values.removeWhere((v) => v.field >= p.fields);
      if ((p.column ?? 0) >= p.fields) p.column = null;
    });
  }

  @override
  Widget build(BuildContext context) {
    final names = pivotFieldNames(widget.wb, p.source, p.c1, p.r1, p.c2);
    final title = Theme.of(context).textTheme.titleSmall;
    return AlertDialog(
      title: const Text('Pivot-Tabelle'),
      content: SizedBox(
        width: 480,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              TextField(
                key: const Key('pivot-range'),
                controller: _range,
                contextMenuBuilder: federContextMenu,
                decoration: InputDecoration(labelText: 'Daten auf Blatt „${p.source}“', errorText: _rangeError),
                onChanged: _applyRange,
              ),
              const SizedBox(height: 16),
              Text('Zeilen (Gruppen)', style: title),
              Wrap(
                spacing: 8,
                children: [
                  for (var f = 0; f < names.length; f++)
                    FilterChip(
                      label: Text(names[f]),
                      selected: p.rows.contains(f),
                      onSelected: (on) => setState(() => on ? p.rows.add(f) : p.rows.remove(f)),
                    ),
                ],
              ),
              const SizedBox(height: 16),
              Text('Spalten (nebeneinander)', style: title),
              DropdownButton<int>(
                isExpanded: true,
                value: p.column ?? -1,
                items: [
                  const DropdownMenuItem(value: -1, child: Text('keine')),
                  for (var f = 0; f < names.length; f++) DropdownMenuItem(value: f, child: Text(names[f])),
                ],
                onChanged: (v) => setState(() => p.column = v == null || v < 0 ? null : v),
              ),
              const SizedBox(height: 16),
              Text('Werte', style: title),
              for (var i = 0; i < p.values.length; i++)
                Row(
                  children: [
                    Expanded(
                      child: DropdownButton<String>(
                        isExpanded: true,
                        value: p.values[i].agg,
                        items: [for (final e in pivotAggs.entries) DropdownMenuItem(value: e.key, child: Text(e.value))],
                        onChanged: (v) => setState(() => p.values[i].agg = v ?? p.values[i].agg),
                      ),
                    ),
                    const Padding(padding: EdgeInsets.symmetric(horizontal: 8), child: Text('von')),
                    Expanded(
                      child: DropdownButton<int>(
                        isExpanded: true,
                        value: p.values[i].field,
                        items: [for (var f = 0; f < names.length; f++) DropdownMenuItem(value: f, child: Text(names[f]))],
                        onChanged: (v) => setState(() => p.values[i].field = v ?? p.values[i].field),
                      ),
                    ),
                    IconButton(
                      tooltip: 'Wert entfernen',
                      icon: const Icon(Icons.close),
                      onPressed: () => setState(() => p.values.removeAt(i)),
                    ),
                  ],
                ),
              TextButton.icon(
                icon: const Icon(Icons.add),
                label: const Text('Weiterer Wert'),
                onPressed: names.isEmpty ? null : () => setState(() => p.values.add(PivotValue(names.length - 1))),
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Abbrechen')),
        FilledButton(
          key: const Key('pivot-ok'),
          onPressed: _rangeError == null && p.valid ? () => Navigator.of(context).pop(p) : null,
          child: const Text('Berechnen'),
        ),
      ],
    );
  }
}
