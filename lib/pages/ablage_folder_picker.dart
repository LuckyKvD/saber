import 'package:material_ui/material_ui.dart';
import 'package:saber/data/ablage/ablage_browse.dart';
import 'package:saber/data/ablage/ablage_store.dart';
import 'package:saber/components/theming/feder_context_menu.dart';

/// Zielordner in der Ablage wählen: durch die Ordner gehen oder einen neuen anlegen.
/// Gibt den Pfad zurück (`''` = oberste Ebene) oder `null` bei „Abbrechen“. [allowed] sperrt unzulässige Ziele (z. B. den eigenen Unterordner).
Future<String?> pickAblageFolder(
  BuildContext context,
  List<AblageDoc> docs, {
  required String start,
  bool Function(String path)? allowed,
  String confirm = 'Hierher',
}) {
  final extra = <String>{};
  var cur = start;
  return showDialog<String>(
    useRootNavigator: false,
    context: context,
    builder: (c) => StatefulBuilder(
      builder: (c, set) {
        final all = {...AblageBrowse.allFolders(docs), ...extra};
        final inner = AblageBrowse.list(
          [for (final f in all) AblageDoc(id: '', rev: 0, name: '', folder: f, size: 0, modified: 0, sha256: '', created: 0)],
          cur,
        ).folders;
        final ok = allowed?.call(cur) ?? true;
        return AlertDialog(
          title: Text(cur.isEmpty ? 'Ablage' : cur, maxLines: 2, overflow: TextOverflow.ellipsis),
          content: SizedBox(
            width: 360,
            child: ListView(
              shrinkWrap: true,
              children: [
                if (cur.isNotEmpty) ListTile(leading: const Icon(Icons.arrow_upward), title: const Text('Eine Ebene höher'), onTap: () => set(() => cur = AblageBrowse.parentOf(cur))),
                for (final f in inner) ListTile(leading: const Icon(Icons.folder_outlined), title: Text(f.name), onTap: () => set(() => cur = f.path)),
                ListTile(
                  key: const Key('ablage-new-folder'),
                  leading: const Icon(Icons.create_new_folder_outlined),
                  title: const Text('Neuer Ordner hier …'),
                  onTap: () async {
                    final n = AblageBrowse.cleanFolderName(await _ask(c, 'Neuer Ordner') ?? '');
                    if (n == null) return;
                    final path = AblageBrowse.join(cur, n);
                    extra.add(path);
                    set(() => cur = path);
                  },
                ),
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.of(c).pop(), child: const Text('Abbrechen')),
            TextButton(onPressed: ok ? () => Navigator.of(c).pop(cur) : null, child: Text(cur.isEmpty ? 'In die Ablage' : confirm)),
          ],
        );
      },
    ),
  );
}

Future<String?> _ask(BuildContext context, String title) {
  final c = TextEditingController();
  return showDialog<String>(
    useRootNavigator: false,
    context: context,
    builder: (x) => AlertDialog(
      title: Text(title),
      content: TextField(contextMenuBuilder: federContextMenu, controller: c, autofocus: true, onSubmitted: (v) => Navigator.pop(x, v.trim())),
      actions: [
        TextButton(onPressed: () => Navigator.pop(x), child: const Text('Abbrechen')),
        FilledButton(onPressed: () => Navigator.pop(x, c.text.trim()), child: const Text('OK')),
      ],
    ),
  );
}
