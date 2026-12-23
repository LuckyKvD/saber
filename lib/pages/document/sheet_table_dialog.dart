import 'package:flutter/material.dart';
import 'package:flutter_quill/flutter_quill.dart';
import 'package:saber/data/documents.dart';
import 'package:saber/data/sheet/sheet_formula.dart';
import 'package:saber/data/sheet/sheet_model.dart';
import 'package:saber/data/sheet/sheet_to_doc.dart';
import 'package:saber/data/pptx/pres_links.dart';
import 'package:saber/data/pptx/pres_sources_app.dart';
import 'package:saber/pages/document/table_edit.dart';
import 'package:saber/pages/pptx/pres_link_pick.dart';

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

/// Liest eine Tabelle: `ablage:<Kennung>` oder ein alter Pfad.
Future<Workbook?> loadTableSource(String source) async {
  final from = source.startsWith('ablage:') ? source : 'file:$source';
  final json = await const AppPresSources().read(PresLink(sheet: true, source: from, name: ''));
  return json == null ? null : Workbook.fromJsonString(json);
}

Future<void> insertFromSheet(BuildContext context, QuillController c, FederDoc doc) async {
  void say(String t) => ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(t)));
  final sources = await const AppPresSources().list(sheet: true);
  if (!context.mounted) return;
  if (sources.isEmpty) return say('In der Ablage gibt es noch keine Tabelle.');
  final picked = await showDialog<PresLink>(useRootNavigator: false, 
    context: context,
    builder: (ctx) => SimpleDialog(
      title: const Text('Tabelle wählen'),
      children: [
        for (final l in sources) SimpleDialogOption(onPressed: () => Navigator.of(ctx).pop(l), child: Text(l.name)),
      ],
    ),
  );
  if (picked == null || !context.mounted) return;
  final Workbook? wb;
  try {
    wb = await loadTableSource(picked.source);
  } catch (e) {
    if (context.mounted) say('Tabelle nicht lesbar: $e');
    return;
  }
  if (!context.mounted) return;
  if (wb == null) return say('Die Tabelle liegt nur in der Cloud. Bitte zuerst in der Ablage laden.');
  final book = wb;
  final area = await Navigator.of(context).push<SheetArea>(
    MaterialPageRoute(builder: (_) => SheetAreaPicker(workbook: book, title: picked.name, maxRows: maxDocTableRows, maxCols: maxDocTableCols, headerOption: true)),
  );
  if (area == null) return;
  var si = book.sheets.indexWhere((s) => s.name == area.tab);
  if (si < 0) si = 0;
  final box = parseSheetBox(area.range) ?? usedBox(book, si);
  if (box.c2 - box.c1 + 1 > maxDocTableCols || box.r2 - box.r1 + 1 > maxDocTableRows) {
    if (context.mounted) say('Zu groß: höchstens $maxDocTableRows Zeilen und $maxDocTableCols Spalten. Bitte mit dem Finger einen Teil markieren.');
    return;
  }
  final src = <String, dynamic>{
    'p': picked.source,
    'si': si,
    'n': book.sheets[si].name,
    'r': '${cellName(box.c1, box.r1)}:${cellName(box.c2, box.r2)}',
    'h': area.header ? 1 : 0,
  };
  final rows = sheetBoxToRows(book, si, box, tableId: newTableId(), header: area.header, src: src);
  if (rows.isEmpty) return;
  insertTableObject(c, doc, rows.length, rows.first.cells.length, header: area.header, data: rows);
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
    if (box == null) {
      failed++;
      continue;
    }
    final Workbook wb;
    try {
      final loaded = cache[path] ?? await loadTableSource(path);
      if (loaded == null) {
        failed++;
        continue;
      }
      wb = cache[path] = loaded;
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
