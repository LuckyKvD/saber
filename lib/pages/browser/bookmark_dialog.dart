import 'package:saber/components/theming/feder_context_menu.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/data/bookmarks/bookmarks_api.dart';

/// Fragt Titel, Tags und Ordner ab und legt das Lesezeichen in Nextcloud an.
/// Gibt true zurück, wenn gespeichert wurde.
Future<bool> saveBookmarkDialog(
  BuildContext context, {
  required String url,
  String title = '',
  String description = '',
}) async {
  if (!BookmarksApi.configured) {
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Nextcloud ist nicht eingerichtet (Einstellungen → Nextcloud).')),
    );
    return false;
  }
  final ok = await showDialog<bool>(useRootNavigator: false, 
    context: context,
    builder: (_) => _BookmarkDialog(url: url, title: title, description: description),
  );
  return ok == true;
}

class _BookmarkDialog extends StatefulWidget {
  const _BookmarkDialog({required this.url, required this.title, required this.description});
  final String url, title, description;
  @override
  State<_BookmarkDialog> createState() => _BookmarkDialogState();
}

class _BookmarkDialogState extends State<_BookmarkDialog> {
  late final _title = TextEditingController(text: widget.title);
  late final _url = TextEditingController(text: widget.url);
  final _tags = TextEditingController();
  final _api = BookmarksApi();
  List<BookmarkFolder> _folders = const [];
  int? _folder;
  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _api.folders().then((f) {
      if (mounted) setState(() => _folders = flattenFolders(f));
    }).catchError((_) {});
  }

  @override
  void dispose() {
    _title.dispose();
    _url.dispose();
    _tags.dispose();
    _api.close();
    super.dispose();
  }

  Future<void> _save() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await _api.create(
        url: _url.text.trim(),
        title: _title.text.trim(),
        description: widget.description,
        tags: parseTags(_tags.text),
        folders: _folder == null ? const [] : [_folder!],
      );
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Lesezeichen gespeichert.')));
        Navigator.pop(context, true);
      }
    } on BookmarkException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } on Object catch (e) {
      // Sonst bliebe ein unerwarteter Fehler unsichtbar und das Speichern wirkte wie ein Erfolg.
      if (mounted) setState(() => _error = 'Speichern fehlgeschlagen: $e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Lesezeichen speichern'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(contextMenuBuilder: federContextMenu, controller: _title, decoration: const InputDecoration(labelText: 'Titel')),
            TextField(contextMenuBuilder: federContextMenu, controller: _url, keyboardType: TextInputType.url, decoration: const InputDecoration(labelText: 'Adresse')),
            TextField(contextMenuBuilder: federContextMenu, 
              controller: _tags,
              decoration: const InputDecoration(labelText: 'Tags', helperText: 'Mit Komma trennen'),
            ),
            if (_folders.isNotEmpty)
              DropdownButtonFormField<int?>(
                initialValue: _folder,
                decoration: const InputDecoration(labelText: 'Ordner'),
                items: [
                  const DropdownMenuItem<int?>(value: null, child: Text('(Hauptordner)')),
                  for (final f in _folders) DropdownMenuItem<int?>(value: f.id, child: Text(f.title)),
                ],
                onChanged: (v) => setState(() => _folder = v),
              ),
            if (_error != null) Padding(padding: const EdgeInsets.only(top: 8), child: Text(_error!)),
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: _busy ? null : () => Navigator.pop(context, false), child: const Text('Abbrechen')),
        FilledButton(onPressed: _busy ? null : _save, child: Text(_busy ? 'Speichere …' : 'Speichern')),
      ],
    );
  }
}

/// Tags aus einer Komma-Eingabe: getrimmt, ohne Leere und Doppelte.
List<String> parseTags(String s) {
  final seen = <String>{};
  return [
    for (final t in s.split(','))
      if (t.trim().isNotEmpty && seen.add(t.trim().toLowerCase())) t.trim(),
  ];
}

/// Ordnerbaum flach, Unterordner mit eingerücktem Titel.
List<BookmarkFolder> flattenFolders(List<BookmarkFolder> tree, [int depth = 0]) {
  final out = <BookmarkFolder>[];
  for (final f in tree) {
    out.add(BookmarkFolder(f.id, '${'  ' * depth}${f.title}', f.parent));
    out.addAll(flattenFolders(f.children, depth + 1));
  }
  return out;
}
