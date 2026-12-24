import 'package:material_ui/material_ui.dart';
import 'package:saber/data/archive/archive_session.dart';

/// Ordner im Archiv: wählen, anlegen, umbenennen.
String? cleanFolderName(String? input) {
  final n = input?.replaceAll(RegExp(r'[\\/\x00-\x1f]'), ' ').trim();
  return n == null || n.isEmpty || n == '.' || n == '..' ? null : n;
}

Future<String?> askArchiveName(BuildContext context, String title, [String initial = '']) async {
  final c = TextEditingController(text: initial);
  final value = await showDialog<String>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text(title),
      content: TextField(
        key: const Key('archive-name-input'),
        controller: c,
        autofocus: true,
        enableIMEPersonalizedLearning: false,
        onSubmitted: (v) => Navigator.pop(context, v),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Abbrechen')),
        FilledButton(key: const Key('archive-name-ok'), onPressed: () => Navigator.pop(context, c.text), child: const Text('OK')),
      ],
    ),
  );
  return cleanFolderName(value);
}

/// Durch die Ordner blättern und einen Zielort wählen (`''` = oberste Ebene).
/// [blocked] und alles darunter ist nicht wählbar.
Future<String?> pickArchiveFolder(BuildContext context, ArchiveSession s, {String start = '', Set<String> blocked = const {}}) async {
  var folder = start;
  return showDialog<String>(
    context: context,
    builder: (context) => StatefulBuilder(
      builder: (context, setState) {
        if (!s.unlocked) return const SizedBox.shrink();
        final sub = [
          for (final f in s.catalog.list(folder).folders)
            if (!blocked.contains(folder.isEmpty ? f.name : '$folder/${f.name}')) f.name,
        ];
        return AlertDialog(
          title: Text(folder.isEmpty ? 'Oberste Ebene' : folder, maxLines: 3),
          content: SizedBox(
            width: 480,
            height: 360,
            child: ListView(
              children: [
                if (folder.isNotEmpty)
                  ListTile(
                    leading: const Icon(Icons.arrow_upward),
                    title: const Text('Eine Ebene höher'),
                    onTap: () => setState(() => folder = folder.contains('/') ? folder.substring(0, folder.lastIndexOf('/')) : ''),
                  ),
                for (final n in sub)
                  ListTile(
                    leading: const Icon(Icons.folder_outlined),
                    title: Text(n),
                    onTap: () => setState(() => folder = folder.isEmpty ? n : '$folder/$n'),
                  ),
              ],
            ),
          ),
          actions: [
            TextButton(
              key: const Key('archive-pick-new'),
              onPressed: () async {
                final name = await askArchiveName(context, 'Neuer Ordner');
                if (name == null || !s.unlocked) return;
                final path = folder.isEmpty ? name : '$folder/$name';
                await s.runJob((c, _, _) async => c.createFolder(path));
                setState(() => folder = path);
              },
              child: const Text('Neuer Ordner'),
            ),
            TextButton(onPressed: () => Navigator.pop(context), child: const Text('Abbrechen')),
            FilledButton(key: const Key('archive-pick-ok'), onPressed: () => Navigator.pop(context, folder), child: const Text('Hierhin')),
          ],
        );
      },
    ),
  );
}
