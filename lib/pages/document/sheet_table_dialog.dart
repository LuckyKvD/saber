import 'package:saber/components/theming/feder_context_menu.dart';
import 'package:flutter/material.dart';
import 'package:flutter_quill/flutter_quill.dart';
import 'package:saber/data/documents.dart';
import 'package:saber/data/sheet/sheet_formula.dart';
import 'package:saber/data/sheet/sheet_model.dart';
import 'package:saber/data/sheet/sheet_to_doc.dart';
import 'package:saber/data/sheets.dart';
import 'package:saber/pages/document/table_edit.dart';

/// Alle Feder-Tabellen (Pfad ohne Endung), rekursiv.
List<String> allSheetPaths([String dir = Sheets.root]) {
  final l = Sheets.list(dir);
  return [
    for (final f in l.files) '$dir/$f',
    for (final d in l.folders) ...allSheetPaths('$dir/$d'),
  ];
}

/// „Tabelle einfügen“: leere Tabelle oder Bereich aus einer Feder-Tabelle.
Future<void> chooseAndInsertTable(BuildContext context, QuillController c, FederDoc doc) async {
  final choice = await showModalBottomSheet<String>(useRootNavigator: false, 
    context: context,
    builder: (ctx) => SafeArea(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const ListTile(title: Text('Tabelle einfügen')),
          ListTile(
            key: const Key('tbl-new'),
            leading: const Icon(Icons.table_chart_outlined),
            title: const Text('Neue leere Tabelle …'),
            onTap: () => Navigator.of(ctx).pop('new'),
          ),
          ListTile(
            key: const Key('tbl-sheet'),
            leading: const Icon(Icons.grid_on),
            title: const Text('Aus Feder-Tabelle …'),
            subtitle: const Text('Verknüpft: wird beim Öffnen des Dokuments aktualisiert'),
            onTap: () => Navigator.of(ctx).pop('sheet'),
          ),
        ],
      ),
    ),
  );
  if (choice == null || !context.mounted) return;
  if (choice == 'new') return askAndInsertTable(context, c, doc);
  await insertFromSheet(context, c, doc);
}

Future<void> insertFromSheet(BuildContext context, QuillController c, FederDoc doc) async {
  final paths = allSheetPaths();
  if (paths.isEmpty) {
    ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Es gibt noch keine Feder-Tabelle.')));
    return;
  }
  final path = await showDialog<String>(useRootNavigator: false, 
    context: context,
    builder: (ctx) => SimpleDialog(
      title: const Text('Tabelle wählen'),
      children: [
        for (final p in paths)
          SimpleDialogOption(
            onPressed: () => Navigator.of(ctx).pop(p),
            child: Text(p.substring(Sheets.root.length + 1)),
          ),
      ],
    ),
  );
  if (path == null || !context.mounted) return;
  final Workbook wb;
  try {
    wb = await Sheets.load(path);
  } catch (e) {
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Tabelle nicht lesbar: $e')));
    }
    return;
  }
  if (!context.mounted) return;
  final res = await showDialog<({int si, SheetBox box, bool header})>(
    context: context,
    builder: (ctx) => _RangeDialog(wb: wb),
  );
  if (res == null) return;
  final src = <String, dynamic>{
    'p': path,
    'si': res.si,
    'n': wb.sheets[res.si].name,
    'r': '${cellName(res.box.c1, res.box.r1)}:${cellName(res.box.c2, res.box.r2)}',
    'h': res.header ? 1 : 0,
  };
  final rows = sheetBoxToRows(wb, res.si, res.box, tableId: newTableId(), header: res.header, src: src);
  if (rows.isEmpty) return;
  insertTableObject(c, doc, rows.length, rows.first.cells.length, header: res.header, data: rows);
}

/// Liest alle mit einer Feder-Tabelle verknüpften Tabellen des Dokuments neu ein.
/// Zählt geänderte und nicht aktualisierbare (Quelle fehlt oder Bereich ungültig).
Future<({int changed, int failed})> refreshLinkedTables(FederDoc doc) async {
  var changed = 0, failed = 0;
  final cache = <String, Workbook>{};
  for (final m in doc.images.values) {
    final rows = m.rows;
    if (rows == null || rows.isEmpty) continue;
    final src = rows.first.src;
    if (src == null) continue;
    final path = '${src['p']}';
    final box = parseSheetBox('${src['r']}');
    if (!Sheets.exists(path) || box == null) {
      failed++;
      continue;
    }
    Workbook wb;
    try {
      wb = cache[path] ??= await Sheets.load(path);
    } catch (_) {
      failed++;
      continue;
    }
    var si = wb.sheets.indexWhere((s) => s.name == '${src['n']}');
    if (si < 0) si = (src['si'] as num?)?.toInt() ?? 0;
    if (si < 0 || si >= wb.sheets.length) {
      failed++;
      continue;
    }
    var fresh = sheetBoxToRows(wb, si, box, tableId: rows.first.table, header: src['h'] != 0, src: src);
    if (fresh.isEmpty) continue;
    final w = rows.first.widths;
    if (w.length == fresh.first.widths.length) {
      fresh = [for (final r in fresh) r.copyWith(widths: w)];
    }
    String enc(List<DocTableRow> l) => [for (final r in l) r.encode()].join('\n');
    if (enc(fresh) == enc(rows)) continue;
    m.rows = fresh;
    changed++;
  }
  return (changed: changed, failed: failed);
}

class _RangeDialog extends StatefulWidget {
  const _RangeDialog({required this.wb});
  final Workbook wb;

  @override
  State<_RangeDialog> createState() => _RangeDialogState();
}

class _RangeDialogState extends State<_RangeDialog> {
  var _si = 0;
  var _header = true;
  late final TextEditingController _ctl;
  String? _error;

  String _used() {
    final b = usedBox(widget.wb, _si);
    return '${cellName(b.c1, b.r1)}:${cellName(b.c2, b.r2)}';
  }

  @override
  void initState() {
    super.initState();
    _ctl = TextEditingController(text: _used());
  }

  void _ok() {
    final b = parseSheetBox(_ctl.text);
    if (b == null) return setState(() => _error = 'Bereich nicht lesbar (Beispiel: A1:D10).');
    final cols = b.c2 - b.c1 + 1;
    if (cols > maxDocTableCols) {
      return setState(() => _error = 'Höchstens $maxDocTableCols Spalten (Seitenbreite), gewählt: $cols.');
    }
    final rows = b.r2 - b.r1 + 1;
    if (rows > maxDocTableRows) {
      return setState(() => _error = 'Höchstens $maxDocTableRows Zeilen, gewählt: $rows.');
    }
    Navigator.of(context).pop((si: _si, box: b, header: _header));
  }

  @override
  Widget build(BuildContext context) {
    final sheets = widget.wb.sheets;
    return AlertDialog(
      title: const Text('Bereich einfügen'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (sheets.length > 1)
              DropdownButton<int>(
                isExpanded: true,
                value: _si,
                items: [for (var i = 0; i < sheets.length; i++) DropdownMenuItem(value: i, child: Text(sheets[i].name))],
                onChanged: (v) => setState(() {
                  _si = v ?? 0;
                  _ctl.text = _used();
                  _error = null;
                }),
              ),
            TextField(contextMenuBuilder: federContextMenu, 
              key: const Key('tbl-range'),
              controller: _ctl,
              decoration: InputDecoration(labelText: 'Bereich', helperText: 'Vorgabe: genutzter Bereich', errorText: _error),
              onChanged: (_) => setState(() => _error = null),
            ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Erste Zeile als Kopfzeile'),
              value: _header,
              onChanged: (v) => setState(() => _header = v),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Abbrechen')),
        FilledButton(key: const Key('tbl-ok'), onPressed: _ok, child: const Text('Einfügen')),
      ],
    );
  }
}
