import 'dart:typed_data';

import 'package:flutter_quill/flutter_quill.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/data/doc_layout.dart';
import 'package:saber/data/documents.dart';
import 'package:saber/pages/document/doc_image_picker.dart';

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
  tableDelete('Ganze Tabelle löschen', Icons.delete_forever_outlined),
  refresh('Aus Tabellenblatt aktualisieren', Icons.sync, linkOnly: true),
  unlink('Verknüpfung lösen (Tabelle bleibt)', Icons.link_off, linkOnly: true);

  const TableAction(this.label, this.icon, {this.linkOnly = false});
  final String label;
  final IconData icon;

  /// Nur bei Tabellen sinnvoll, die mit einer Feder-Tabelle verknüpft sind.
  final bool linkOnly;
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
    case TableAction.refresh || TableAction.unlink:
      break;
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

/// Fügt eine Tabelle als frei platzierbares Objekt ein (Textumfluss, wie ein
/// Bild): im Dokument steht nur ein Anker, die Zeilen liegen im Objekt.
void insertTableObject(
  QuillController c,
  FederDoc doc,
  int rows,
  int cols, {
  bool header = true,
  List<DocTableRow>? data,
}) {
  final m = doc.margins;
  final textW = DocLayout.pageW - (m.left + m.right) * DocLayout.ptPerCm;
  final id = newDocImageId();
  final tid = newTableId();
  doc.images[id] = DocImage(
    data: Uint8List(0),
    ext: 'png',
    wPt: textW,
    hPt: 60,
    mode: 'wrap',
    hrel: 'margin',
    vrel: 'para',
    rows:
        data ??
        [
          for (var r = 0; r < rows; r++) DocTableRow.empty(tid, cols, header: header && r == 0),
        ],
  );
  final s = c.selection;
  final at = s.start.clamp(0, c.document.length - 1);
  c.replaceText(at, s.end - s.start, Embeddable(docImageEmbed, id), TextSelection.collapsed(offset: at + 1));
  // Steht der Anker allein in seinem Absatz (z. B. im leeren Dokument), folgt ein
  // neuer Absatz: dort kann man sofort unterhalb der Tabelle weiterschreiben
  final plain = c.document.toPlainText();
  final after = at + 1;
  final alone = (at == 0 || plain[at - 1] == '\n') && after < plain.length && plain[after] == '\n';
  if (alone) {
    c.replaceText(after, 0, '\n', TextSelection.collapsed(offset: after + 1));
  }
}

/// Wendet [a] auf ein Tabellen-Objekt an. Gibt true zurück, wenn die ganze
/// Tabelle entfernt werden soll (der Aufrufer löscht dann den Anker).
bool applyObjTableAction(DocImage m, int row, int col, TableAction a) {
  final rows = [...?m.rows];
  if (rows.isEmpty || row < 0 || row >= rows.length) return false;
  final cur = rows[row];
  final n = cur.cells.length;
  DocTableRow blank() => DocTableRow(
    table: cur.table,
    widths: cur.widths,
    cells: List.generate(n, (_) => <dynamic>[]),
  );
  switch (a) {
    case TableAction.rowAbove:
      rows.insert(row, blank());
    case TableAction.rowBelow:
      rows.insert(row + 1, blank());
    case TableAction.rowDelete:
      if (rows.length <= 1) return true;
      rows.removeAt(row);
    case TableAction.header:
      rows[row] = cur.copyWith(header: !cur.header);
    case TableAction.tableDelete:
      return true;
    case TableAction.refresh:
      return false;
    case TableAction.unlink:
      for (var i = 0; i < rows.length; i++) {
        rows[i] = rows[i].copyWith(clearSrc: true);
      }
    case TableAction.colLeft || TableAction.colRight:
      final at = (a == TableAction.colLeft ? col : col + 1).clamp(0, n);
      final scale = n / (n + 1);
      for (var i = 0; i < rows.length; i++) {
        final cells = [...rows[i].cells]..insert(at, <dynamic>[]);
        final w = [for (final x in rows[i].widths) x * scale]..insert(at, 1.0 / (n + 1));
        rows[i] = rows[i].copyWith(cells: cells, widths: w);
      }
    case TableAction.colDelete:
      if (n <= 1) return false;
      for (var i = 0; i < rows.length; i++) {
        final cells = [...rows[i].cells]..removeAt(col.clamp(0, n - 1));
        final w = [...rows[i].widths]..removeAt(col.clamp(0, n - 1));
        var sum = 0.0;
        for (final x in w) {
          sum += x;
        }
        rows[i] = rows[i].copyWith(cells: cells, widths: [for (final x in w) x / (sum <= 0 ? 1 : sum)]);
      }
  }
  m.rows = rows;
  return false;
}

/// Fragt Zeilen- und Spaltenzahl ab und fügt die Tabelle ein.
Future<void> askAndInsertTable(BuildContext context, QuillController c, FederDoc doc) async {
  var rows = 3, cols = 3;
  var header = true;
  var asObject = true;
  final ok = await showDialog<bool>(useRootNavigator: false, 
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
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Frei verschiebbar (Textumfluss)'),
              subtitle: Text(
                asObject
                    ? 'Wie ein Bild: beliebig platzierbar, Text läuft herum. Bricht nicht über Seiten um.'
                    : 'Im Text: bricht über mehrere Seiten um, liegt in der Textspalte.',
              ),
              value: asObject,
              onChanged: (v) => set(() => asObject = v),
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
  if (ok != true) return;
  if (asObject) {
    insertTableObject(c, doc, rows, cols, header: header);
  } else {
    insertTable(c, rows, cols, header: header);
  }
}

Widget _stepper(String label, int v, int min, int max, ValueChanged<int> on) => Row(
  children: [
    Expanded(child: Text(label)),
    IconButton(onPressed: v > min ? () => on(v - 1) : null, icon: const Icon(Icons.remove)),
    SizedBox(width: 28, child: Center(child: Text('$v'))),
    IconButton(onPressed: v < max ? () => on(v + 1) : null, icon: const Icon(Icons.add)),
  ],
);
