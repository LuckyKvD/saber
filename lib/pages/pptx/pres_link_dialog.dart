import 'package:material_ui/material_ui.dart';
import 'package:saber/data/documents.dart';
import 'package:saber/data/pptx/pres_links.dart';
import 'package:saber/data/sheet/sheet_model.dart';
import 'package:saber/pages/pptx/pres_link_pick.dart';

/// Quelle wählen, dann den Teil, der auf die Folie soll.
Future<PresLink?> askPresLink(BuildContext context, PresSources sources, {required bool sheet}) async {
  final picked = await showDialog<PresLink>(
    useRootNavigator: false,
    context: context,
    builder: (c) => SimpleDialog(
      title: Text(sheet ? 'Tabelle einfügen (verknüpft)' : 'Dokument einfügen (verknüpft)'),
      children: [
        FutureBuilder<List<PresLink>>(
          future: sources.list(sheet: sheet),
          builder: (context, s) {
            final list = s.data;
            if (list == null) return const Padding(padding: EdgeInsets.all(24), child: Center(child: CircularProgressIndicator()));
            if (list.isEmpty) return Padding(padding: const EdgeInsets.all(24), child: Text(sheet ? 'Noch keine Tabellen vorhanden.' : 'Noch keine Dokumente vorhanden.'));
            return Column(
              children: [
                for (final l in list)
                  ListTile(
                    title: Text(l.name),
                    subtitle: const Text('Ablage'),
                    onTap: () => Navigator.pop(c, l),
                  ),
              ],
            );
          },
        ),
      ],
    ),
  );
  if (picked == null || !context.mounted) return null;
  // Teil auswählen: Zellen mit dem Finger bzw. Absätze antippen.
  String? content;
  try {
    content = await sources.read(picked);
  } on Object {
    content = null;
  }
  if (!context.mounted) return null;
  // Nicht lesbar: ganze Quelle verknüpfen, der Aufrufer meldet den Fehler.
  if (content == null) return picked;
  if (sheet) {
    final workbook = Workbook.fromJsonString(content);
    final area = await Navigator.of(context).push<SheetArea>(
      MaterialPageRoute(builder: (_) => SheetAreaPicker(workbook: workbook, title: picked.name)),
    );
    return area == null ? null : PresLink(sheet: true, source: picked.source, name: picked.name, tab: area.tab, range: area.range);
  }
  final paras = PresLinks.docParas(FederDoc.fromJsonString(content));
  final parts = await Navigator.of(context).push<List<(int, String)>>(
    MaterialPageRoute(builder: (_) => DocPartsPicker(paragraphs: [for (final p in paras) p.text], title: picked.name)),
  );
  return parts == null ? null : PresLink(sheet: false, source: picked.source, name: picked.name, parts: parts);
}
