import 'package:material_ui/material_ui.dart';
import 'package:saber/data/pptx/pptx_model.dart';
import 'package:saber/data/pptx/pres_ops.dart';

/// Text eines Feldes bearbeiten. Zwei Leerzeichen am Zeilenanfang sind eine Ebene.
class PresTextDialog extends StatefulWidget {
  const PresTextDialog({super.key, required this.text});
  final String text;

  @override
  State<PresTextDialog> createState() => _PresTextDialogState();
}

class _PresTextDialogState extends State<PresTextDialog> {
  late final _ctrl = TextEditingController(text: widget.text);

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  /// Die Zeile mit dem Cursor eine Ebene ein- oder ausrücken.
  void _indent(bool deeper) {
    final text = _ctrl.text;
    final at = _ctrl.selection.baseOffset < 0 ? text.length : _ctrl.selection.baseOffset;
    final start = at == 0 ? 0 : text.lastIndexOf('\n', at - 1) + 1;
    if (deeper) {
      _ctrl.value = TextEditingValue(text: text.replaceRange(start, start, '  '), selection: TextSelection.collapsed(offset: at + 2));
    } else if (text.startsWith('  ', start)) {
      _ctrl.value = TextEditingValue(text: text.replaceRange(start, start + 2, ''), selection: TextSelection.collapsed(offset: at - 2 < start ? start : at - 2));
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Row(
        children: [
          const Expanded(child: Text('Text')),
          IconButton(key: const Key('pres-outdent'), tooltip: 'Zeile ausrücken', icon: const Icon(Icons.format_indent_decrease), onPressed: () => _indent(false)),
          IconButton(key: const Key('pres-indent'), tooltip: 'Zeile einrücken', icon: const Icon(Icons.format_indent_increase), onPressed: () => _indent(true)),
        ],
      ),
      content: SizedBox(
        width: 480,
        child: TextField(key: const Key('pres-text-field'), controller: _ctrl, autofocus: true, minLines: 3, maxLines: 10, keyboardType: TextInputType.multiline),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Abbrechen')),
        FilledButton(key: const Key('pres-text-ok'), onPressed: () => Navigator.pop(context, _ctrl.text), child: const Text('Übernehmen')),
      ],
    );
  }
}

/// Zeilen und Spalten einer neuen Tabelle.
class PresTableSizeDialog extends StatefulWidget {
  const PresTableSizeDialog({super.key});

  @override
  State<PresTableSizeDialog> createState() => _PresTableSizeDialogState();
}

class _PresTableSizeDialogState extends State<PresTableSizeDialog> {
  var _rows = 3, _cols = 3;

  Widget _stepper(String label, String key, int value, int max, void Function(int) set) => Row(
    children: [
      Expanded(child: Text(label)),
      IconButton(key: Key('$key-less'), icon: const Icon(Icons.remove), onPressed: value > 1 ? () => setState(() => set(value - 1)) : null),
      Text('$value', key: Key(key)),
      IconButton(key: Key('$key-more'), icon: const Icon(Icons.add), onPressed: value < max ? () => setState(() => set(value + 1)) : null),
    ],
  );

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Neue Tabelle'),
      content: SizedBox(
        width: 280,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            _stepper('Zeilen', 'pres-rows', _rows, 15, (v) => _rows = v),
            _stepper('Spalten', 'pres-cols', _cols, 8, (v) => _cols = v),
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Abbrechen')),
        FilledButton(key: const Key('pres-table-create'), onPressed: () => Navigator.pop(context, (_rows, _cols)), child: const Text('Einfügen')),
      ],
    );
  }
}

class _Cell {
  _Cell(this.cell) : text = TextEditingController(text: cell.paras.map((p) => p.text).join('\n')), focus = FocusNode();
  final PptxCell cell;
  final TextEditingController text;
  final FocusNode focus;

  void dispose() {
    text.dispose();
    focus.dispose();
  }

  PptxCell result() {
    final before = cell.paras.map((p) => p.text).join('\n');
    if (text.text == before) return cell;
    // Zellen kennen keine Ebenen: führende Leerzeichen bleiben Text.
    final lines = text.text.split('\n');
    final paras = <PptxPara>[];
    for (var i = 0; i < lines.length; i++) {
      final from = cell.paras.isEmpty ? null : cell.paras[i < cell.paras.length ? i : cell.paras.length - 1];
      final r = from == null || from.runs.isEmpty ? const PptxRun('', size: 18) : from.runs.first;
      paras.add(
        PptxPara(
          [PptxRun(lines[i], bold: r.bold, italic: r.italic, underline: r.underline, size: r.size, color: r.color)],
          align: from?.align ?? 0,
          bullet: from?.bullet,
          level: from?.level ?? 0,
        ),
      );
    }
    return PptxCell(PresOps.renumber(paras), fill: cell.fill, span: cell.span, skip: cell.skip);
  }
}

/// Zellen bearbeiten, Zeilen und Spalten einfügen oder löschen.
class PresTableDialog extends StatefulWidget {
  const PresTableDialog({super.key, required this.table});
  final PptxTable table;

  @override
  State<PresTableDialog> createState() => _PresTableDialogState();
}

class _PresTableDialogState extends State<PresTableDialog> {
  late final _widths = List.of(widget.table.colWidths);
  late final _heights = [for (final r in widget.table.rows) r.height];
  late final _rows = [for (final r in widget.table.rows) [for (final c in r.cells) _track(_Cell(c))]];
  late final _merged = PresOps.hasMergedCells(widget.table);
  final _removed = <_Cell>[];
  var _row = 0, _col = 0;

  _Cell _track(_Cell c) {
    c.focus.addListener(() {
      if (!c.focus.hasFocus) return;
      for (var r = 0; r < _rows.length; r++) {
        final i = _rows[r].indexOf(c);
        if (i >= 0) {
          _row = r;
          _col = i;
        }
      }
    });
    return c;
  }

  @override
  void dispose() {
    for (final c in [..._rows.expand((r) => r), ..._removed]) {
      c.dispose();
    }
    super.dispose();
  }

  void _addRow() => setState(() {
    final at = _row.clamp(0, _rows.length - 1);
    // Die neue Zeile sieht wie die darüber aus, aber nie wie die Kopfzeile.
    final like = _rows[at == 0 && _rows.length > 1 ? 1 : at];
    _rows.insert(at + 1, [
      for (final c in like)
        _track(_Cell(PptxCell([PptxPara([PptxRun('', size: c.cell.paras.firstOrNull?.runs.firstOrNull?.size ?? 18)])], fill: _rows.length > 1 ? c.cell.fill : null))),
    ]);
    _heights.insert(at + 1, _heights[at]);
    _row = at + 1;
  });

  void _deleteRow() => setState(() {
    final at = _row.clamp(0, _rows.length - 1);
    _removed.addAll(_rows.removeAt(at));
    _heights.removeAt(at);
    _row = at.clamp(0, _rows.length - 1);
  });

  void _addColumn() => setState(() {
    final total = _widths.fold<double>(0, (a, b) => a + b);
    final at = _col.clamp(0, _widths.length - 1);
    for (final r in _rows) {
      final c = r[at.clamp(0, r.length - 1)].cell;
      final run = c.paras.firstOrNull?.runs.firstOrNull ?? const PptxRun('', size: 18);
      r.insert((at + 1).clamp(0, r.length), _track(_Cell(PptxCell([PptxPara([PptxRun('', bold: run.bold, size: run.size, color: run.color)])], fill: c.fill))));
    }
    _widths.insert(at + 1, _widths[at]);
    _fit(total);
    _col = at + 1;
  });

  void _deleteColumn() => setState(() {
    final total = _widths.fold<double>(0, (a, b) => a + b);
    final at = _col.clamp(0, _widths.length - 1);
    for (final r in _rows) {
      if (at < r.length) _removed.add(r.removeAt(at));
    }
    _widths.removeAt(at);
    _fit(total);
    _col = at.clamp(0, _widths.length - 1);
  });

  /// Spalten so verteilen, dass die Tabelle gleich breit bleibt.
  void _fit(double total) {
    final now = _widths.fold<double>(0, (a, b) => a + b);
    if (now <= 0) return;
    for (var i = 0; i < _widths.length; i++) {
      _widths[i] *= total / now;
    }
  }

  PptxTable _result() => PptxTable(List.of(_widths), [
    for (var r = 0; r < _rows.length; r++) PptxRow(_heights[r], [for (final c in _rows[r]) c.result()]),
  ]);

  Widget _action(String key, String label, IconData icon, VoidCallback? onPressed) =>
      TextButton.icon(key: Key(key), onPressed: onPressed, icon: Icon(icon), label: Text(label));

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Tabelle'),
      content: SizedBox(
        width: 640,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (_merged)
                const Text('Diese Tabelle hat verbundene Zellen: Text lässt sich ändern, Zeilen und Spalten nicht.')
              else
                Wrap(
                  children: [
                    _action('pres-row-add', 'Zeile darunter', Icons.add, _rows.length < 30 ? _addRow : null),
                    _action('pres-row-delete', 'Zeile löschen', Icons.remove, _rows.length > 1 ? _deleteRow : null),
                    _action('pres-col-add', 'Spalte rechts', Icons.add, _widths.length < 12 ? _addColumn : null),
                    _action('pres-col-delete', 'Spalte löschen', Icons.remove, _widths.length > 1 ? _deleteColumn : null),
                  ],
                ),
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Column(
                  children: [
                    for (var r = 0; r < _rows.length; r++)
                      Row(
                        children: [
                          for (var i = 0; i < _rows[r].length; i++)
                            if (!_rows[r][i].cell.skip)
                              Padding(
                                padding: const EdgeInsets.all(2),
                                child: SizedBox(
                                  width: 140.0 * _rows[r][i].cell.span,
                                  child: TextField(
                                    key: Key('pres-cell-$r-$i'),
                                    controller: _rows[r][i].text,
                                    focusNode: _rows[r][i].focus,
                                    minLines: 1,
                                    maxLines: 4,
                                    decoration: const InputDecoration(border: OutlineInputBorder(), isDense: true),
                                  ),
                                ),
                              ),
                        ],
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Abbrechen')),
        FilledButton(key: const Key('pres-table-ok'), onPressed: () => Navigator.pop(context, _result()), child: const Text('Übernehmen')),
      ],
    );
  }
}
