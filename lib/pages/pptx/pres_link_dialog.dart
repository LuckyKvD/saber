import 'package:material_ui/material_ui.dart';
import 'package:saber/data/pptx/pres_links.dart';

/// Quelle wählen; bei Tabellen auch Blatt und Bereich.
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
                    subtitle: Text(l.source.startsWith('ablage:') ? 'Ablage' : l.source.substring(6, l.source.lastIndexOf('/'))),
                    onTap: () => Navigator.pop(c, l),
                  ),
              ],
            );
          },
        ),
      ],
    ),
  );
  if (picked == null || !sheet || !context.mounted) return picked;
  final tab = TextEditingController();
  final range = TextEditingController();
  final ok = await showDialog<bool>(
    useRootNavigator: false,
    context: context,
    builder: (c) => AlertDialog(
      title: Text(picked.name),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          TextField(key: const Key('pres-link-tab'), controller: tab, decoration: const InputDecoration(labelText: 'Blatt (leer = vorderes)')),
          TextField(key: const Key('pres-link-range'), controller: range, decoration: const InputDecoration(labelText: 'Bereich, z. B. A1:D8 (leer = alles Belegte)')),
        ],
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Abbrechen')),
        FilledButton(key: const Key('pres-link-ok'), onPressed: () => Navigator.pop(c, true), child: const Text('Einfügen')),
      ],
    ),
  );
  if (ok != true) return null;
  return PresLink(sheet: true, source: picked.source, name: picked.name, tab: tab.text.trim(), range: range.text.trim());
}
