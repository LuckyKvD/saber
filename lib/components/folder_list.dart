import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:saber/components/theming/feder_context_menu.dart';
import 'package:saber/data/ablage/ablage_browse.dart';

/// Unterordner und Dateien einer Ebene. [folder] ist der Ordnerpfad eines Eintrags (`''` = oben).
({List<String> folders, List<T> files}) folderLevel<T>(Iterable<T> items, String Function(T) folder, String cur) {
  final folders = <String>{};
  final files = <T>[];
  for (final i in items) {
    final f = folder(i);
    if (f == cur) {
      files.add(i);
    } else if (cur.isEmpty || f.startsWith('$cur/')) {
      final rest = cur.isEmpty ? f : f.substring(cur.length + 1);
      folders.add(AblageBrowse.join(cur, rest.split('/').first));
    }
  }
  return (folders: folders.toList()..sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase())), files: files);
}

/// Auswahlliste wie im Dateimanager: erst die Ordner, darin die Dateien. Die Suche
/// geht durch alle Ordner.
class FolderList<T> extends StatefulWidget {
  const FolderList({super.key, required this.items, required this.folder, required this.label, required this.onPick, this.icon, this.top = const [], this.query});

  final List<T> items;
  final String Function(T) folder;
  final String Function(T) label;
  final IconData Function(T)? icon;
  final ValueChanged<T> onPick;

  /// Zusätzliche Zeilen über der obersten Ebene (z. B. „Neues Dokument“).
  final List<Widget> top;

  /// Suchtext von außen; dann zeigt die Liste kein eigenes Suchfeld.
  final String? query;

  @override
  State<FolderList<T>> createState() => _FolderListState<T>();
}

class _FolderListState<T> extends State<FolderList<T>> {
  var _cur = '';
  var _typed = '';

  Widget _file(T item, {bool withFolder = false}) {
    final f = widget.folder(item);
    return ListTile(
      dense: true,
      leading: Icon(widget.icon?.call(item) ?? Icons.insert_drive_file_outlined),
      title: Text(widget.label(item), maxLines: 2, overflow: TextOverflow.ellipsis),
      subtitle: withFolder && f.isNotEmpty ? Text(f, maxLines: 1, overflow: TextOverflow.ellipsis) : null,
      onTap: () => widget.onPick(item),
    );
  }

  @override
  Widget build(BuildContext context) {
    final q = (widget.query ?? _typed).trim().toLowerCase();
    final List<Widget> rows;
    if (q.isNotEmpty) {
      rows = [
        for (final i in widget.items)
          if ('${widget.label(i)} ${widget.folder(i)}'.toLowerCase().contains(q)) _file(i, withFolder: true),
      ];
    } else {
      // Ein leer gewordener Ordner (Liste neu geladen) führt nach oben zurück.
      if (_cur.isNotEmpty && !widget.items.any((i) => widget.folder(i) == _cur || widget.folder(i).startsWith('$_cur/'))) _cur = '';
      final level = folderLevel(widget.items, widget.folder, _cur);
      rows = [
        if (_cur.isEmpty) ...widget.top,
        if (_cur.isNotEmpty)
          ListTile(
            key: const Key('folder-up'),
            dense: true,
            leading: const Icon(Icons.arrow_upward),
            title: Text(_cur, maxLines: 1, overflow: TextOverflow.ellipsis),
            onTap: () => setState(() => _cur = AblageBrowse.parentOf(_cur)),
          ),
        for (final f in level.folders)
          ListTile(
            key: Key('folder-$f'),
            dense: true,
            leading: const Icon(Icons.folder_outlined),
            title: Text(f.substring(f.lastIndexOf('/') + 1)),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => setState(() => _cur = f),
          ),
        for (final i in level.files) _file(i),
      ];
    }
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (widget.query == null)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4),
            child: TextField(
              key: const Key('folder-search'),
              contextMenuBuilder: federContextMenu,
              decoration: const InputDecoration(prefixIcon: Icon(Icons.search), hintText: 'Suchen', isDense: true),
              onChanged: (v) => setState(() => _typed = v),
            ),
          ),
        Expanded(
          child: rows.isEmpty
              ? const Center(child: Text('Nichts gefunden.'))
              : ListView.builder(itemCount: rows.length, itemBuilder: (_, i) => rows[i]),
        ),
      ],
    );
  }
}

/// Fragt nach einer Datei und geht dabei durch die Ordner. `null` bei „Abbrechen“.
Future<T?> pickInFolders<T>(
  BuildContext context, {
  required String title,
  required List<T> items,
  required String Function(T) folder,
  required String Function(T) label,
  IconData Function(T)? icon,
  ({Key key, String label, IconData icon, T value})? first,
}) => showDialog<T>(
  useRootNavigator: false,
  context: context,
  builder: (x) => AlertDialog(
    title: Text(title),
    contentPadding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
    content: SizedBox(
      width: 440,
      height: math.min(560, MediaQuery.sizeOf(x).height * 0.65),
      child: FolderList<T>(
        items: items,
        folder: folder,
        label: label,
        icon: icon,
        top: [
          if (first != null)
            ListTile(key: first.key, dense: true, leading: Icon(first.icon), title: Text(first.label), onTap: () => Navigator.pop(x, first.value)),
        ],
        onPick: (v) => Navigator.pop(x, v),
      ),
    ),
    actions: [TextButton(onPressed: () => Navigator.pop(x), child: const Text('Abbrechen'))],
  ),
);
