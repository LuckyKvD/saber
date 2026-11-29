import 'package:flutter_quill/flutter_quill.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/data/documents.dart';
import 'package:saber/pages/document/doc_toolbar.dart';

/// Neue Tabellen-ID.
String newTableId() => DateTime.now().microsecondsSinceEpoch.toRadixString(36);

/// Eine Tabellenzeile im Dokument: Position des Zeichens und Inhalt.
typedef TableRowAt = ({int offset, DocTableRow row});

/// Alle Zeilen der Tabelle [tableId] in Dokumentreihenfolge.
List<TableRowAt> tableRowsOf(List<dynamic> delta, String tableId) {
  final out = <TableRowAt>[];
  var off = 0;
  for (final op in delta) {
    if (op is! Map) continue;
    final ins = op['insert'];
    if (ins is String) {
      off += ins.length;
    } else if (ins is Map) {
      final r = ins[docRowEmbed];
      if (r is String) {
        final row = DocTableRow.parse(r);
        if (row.table == tableId) out.add((offset: off, row: row));
      }
      off += 1;
    }
  }
  return out;
}

/// Die Zeile an Dokumentposition [offset], falls dort eine steht.
DocTableRow? rowAtOffset(List<dynamic> delta, int offset) {
  var off = 0;
  for (final op in delta) {
    if (op is! Map) continue;
    final ins = op['insert'];
    if (ins is String) {
      off += ins.length;
    } else if (ins is Map) {
      if (off == offset) {
        final r = ins[docRowEmbed];
        return r is String ? DocTableRow.parse(r) : null;
      }
      off += 1;
    }
    if (off > offset) break;
  }
  return null;
}

/// Fügt eine Tabelle mit [rows] × [cols] Feldern an der Cursorposition ein.
/// Die erste Zeile ist auf Wunsch eine Kopfzeile. Hinter der Tabelle bleibt ein
/// leerer Absatz zum Weiterschreiben.
void insertTable(QuillController c, int rows, int cols, {bool header = true}) {
  final plain = c.document.toPlainText();
  var at = c.selection.start.clamp(0, c.document.length - 1);
  // Nicht mitten in einen Absatz: ans Ende des aktuellen Absatzes und einen neuen beginnen
  final lineStart = at == 0 ? 0 : plain.lastIndexOf('\n', at - 1) + 1;
  final nl = plain.indexOf('\n', at);
  final lineEnd = nl < 0 ? plain.length : nl;
  if (lineEnd > lineStart) {
    c.replaceText(lineEnd, 0, '\n', null);
    at = lineEnd + 1;
  } else {
    at = lineStart;
  }
  final id = newTableId();
  for (var r = 0; r < rows; r++) {
    final row = DocTableRow.empty(id, cols, header: header && r == 0);
    c.replaceText(at, 0, Embeddable(docRowEmbed, row.encode()), null);
    c.replaceText(at + 1, 0, '\n', null);
    at += 2;
  }
  c.updateSelection(TextSelection.collapsed(offset: at), ChangeSource.local);
}

void _setRow(QuillController c, int offset, DocTableRow row) {
  c.replaceText(offset, 1, Embeddable(docRowEmbed, row.encode()), null);
}

/// Aktionen im Tabellenmenü.
enum TableAction {
  rowAbove('Zeile oberhalb einfügen', Icons.vertical_align_top),
  rowBelow('Zeile unterhalb einfügen', Icons.vertical_align_bottom),
  rowDelete('Zeile löschen', Icons.delete_outline),
  colLeft('Spalte links einfügen', Icons.west),
  colRight('Spalte rechts einfügen', Icons.east),
  colDelete('Spalte löschen', Icons.view_column_outlined),
  header('Kopfzeile umschalten', Icons.table_rows_outlined),
  tableDelete('Ganze Tabelle löschen', Icons.delete_forever_outlined);

  const TableAction(this.label, this.icon);
  final String label;
  final IconData icon;
}

/// Wendet [action] auf die Tabelle an, zu der die Zeile an [offset] gehört;
/// [col] ist die angetippte Spalte.
void applyTableAction(QuillController c, int offset, int col, TableAction action) {
  final delta = c.document.toDelta().toJson();
  final row = rowAtOffset(delta, offset);
  if (row == null) return;
  final rows = tableRowsOf(delta, row.table);
  final n = row.cells.length;
  switch (action) {
    case TableAction.rowAbove:
      final e = DocTableRow(
        table: row.table,
        widths: row.widths,
        cells: List.generate(n, (_) => <dynamic>[]),
      );
      c.replaceText(offset, 0, Embeddable(docRowEmbed, e.encode()), null);
      c.replaceText(offset + 1, 0, '\n', null);
    case TableAction.rowBelow:
      final e = DocTableRow(
        table: row.table,
        widths: row.widths,
        cells: List.generate(n, (_) => <dynamic>[]),
      );
      c.replaceText(offset + 2, 0, Embeddable(docRowEmbed, e.encode()), null);
      c.replaceText(offset + 3, 0, '\n', null);
    case TableAction.rowDelete:
      c.replaceText(offset, 2, '', null);
    case TableAction.header:
      _setRow(c, offset, row.copyWith(header: !row.header));
    case TableAction.tableDelete:
      for (final r in rows.reversed) {
        c.replaceText(r.offset, 2, '', null);
      }
    case TableAction.colLeft || TableAction.colRight:
      final at = action == TableAction.colLeft ? col : col + 1;
      for (final r in rows) {
        final cells = [...r.row.cells]..insert(at.clamp(0, n), <dynamic>[]);
        final scale = n / (n + 1);
        final w = [for (final x in r.row.widths) x * scale]..insert(at.clamp(0, n), 1.0 / (n + 1));
        _setRow(c, r.offset, r.row.copyWith(cells: cells, widths: w));
      }
    case TableAction.colDelete:
      if (n <= 1) return;
      for (final r in rows) {
        final cells = [...r.row.cells]..removeAt(col.clamp(0, n - 1));
        final w = [...r.row.widths]..removeAt(col.clamp(0, n - 1));
        var sum = 0.0;
        for (final x in w) {
          sum += x;
        }
        _setRow(
          c,
          r.offset,
          r.row.copyWith(cells: cells, widths: [for (final x in w) x / (sum <= 0 ? 1 : sum)]),
        );
      }
  }
}

/// Öffnet das Blatt zum Bearbeiten der Zelle [col] der Zeile an [offset]:
/// formatierter Text mit Werkzeugleiste, oben das Tabellenmenü.
Future<void> editTableCell(BuildContext context, QuillController doc, int offset, int col) async {
  final row = rowAtOffset(doc.document.toDelta().toJson(), offset);
  if (row == null || col < 0 || col >= row.cells.length) return;
  final cellDelta = row.cells[col];
  final cc = QuillController(
    document: Document.fromJson(cellDelta.isEmpty ? [
      {'insert': '\n'},
    ] : cellDelta),
    selection: const TextSelection.collapsed(offset: 0),
  );
  final focus = FocusNode();
  final scroll = ScrollController();
  TableAction? action;
  final saved = await showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (ctx) {
      final h = MediaQuery.of(ctx).size.height;
      return Padding(
        padding: EdgeInsets.only(bottom: MediaQuery.of(ctx).viewInsets.bottom),
        child: SizedBox(
          height: h * 0.6,
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 8, 0),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        'Zelle ${col + 1}${row.header ? ' (Kopfzeile)' : ''}',
                        style: Theme.of(ctx).textTheme.titleMedium,
                      ),
                    ),
                    PopupMenuButton<TableAction>(
                      tooltip: 'Tabelle',
                      icon: const Icon(Icons.table_chart_outlined),
                      onSelected: (a) {
                        action = a;
                        Navigator.of(ctx).pop(true);
                      },
                      itemBuilder: (_) => [
                        for (final a in TableAction.values)
                          PopupMenuItem(
                            value: a,
                            child: ListTile(
                              dense: true,
                              contentPadding: EdgeInsets.zero,
                              leading: Icon(a.icon),
                              title: Text(a.label),
                            ),
                          ),
                      ],
                    ),
                    TextButton(onPressed: () => Navigator.of(ctx).pop(false), child: const Text('Abbrechen')),
                    FilledButton(onPressed: () => Navigator.of(ctx).pop(true), child: const Text('Fertig')),
                  ],
                ),
              ),
              buildDocToolbar(cc),
              const Divider(height: 1),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: QuillEditor(
                    controller: cc,
                    focusNode: focus,
                    scrollController: scroll,
                    config: const QuillEditorConfig(autoFocus: true, expands: true),
                  ),
                ),
              ),
            ],
          ),
        ),
      );
    },
  );
  final ops = cc.document.toDelta().toJson();
  final empty = cc.document.toPlainText().trim().isEmpty && ops.length <= 1;
  cc.dispose();
  focus.dispose();
  scroll.dispose();
  if (saved != true) return;
  // Inhalt der Zelle übernehmen (an der Stelle der Zeile, die jetzt noch dieselbe ist)
  final cells = [...row.cells];
  cells[col] = empty ? <dynamic>[] : ops;
  _setRow(doc, offset, row.copyWith(cells: cells));
  if (action != null) applyTableAction(doc, offset, col, action!);
}

/// Fragt Zeilen- und Spaltenzahl ab und fügt die Tabelle ein.
Future<void> askAndInsertTable(BuildContext context, QuillController c) async {
  var rows = 3, cols = 3;
  var header = true;
  final ok = await showDialog<bool>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, set) => AlertDialog(
        title: const Text('Tabelle einfügen'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            _stepper('Zeilen', rows, 1, 30, (v) => set(() => rows = v)),
            _stepper('Spalten', cols, 1, 8, (v) => set(() => cols = v)),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Erste Zeile als Kopfzeile'),
              value: header,
              onChanged: (v) => set(() => header = v),
            ),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Abbrechen')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Einfügen')),
        ],
      ),
    ),
  );
  if (ok == true) insertTable(c, rows, cols, header: header);
}

Widget _stepper(String label, int v, int min, int max, ValueChanged<int> on) => Row(
  children: [
    Expanded(child: Text(label)),
    IconButton(onPressed: v > min ? () => on(v - 1) : null, icon: const Icon(Icons.remove)),
    SizedBox(width: 28, child: Center(child: Text('$v'))),
    IconButton(onPressed: v < max ? () => on(v + 1) : null, icon: const Icon(Icons.add)),
  ],
);
