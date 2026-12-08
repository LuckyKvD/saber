import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/data/bookmarks/bookmarks_api.dart';
import 'package:saber/pages/browser/bookmark_dialog.dart';
import 'package:saber/pages/browser/feder_browser.dart';

/// Nextcloud-Lesezeichen: suchen, öffnen, anlegen, bearbeiten, löschen,
/// nach Ordner und Tag filtern.
class BookmarksPage extends StatefulWidget {
  const BookmarksPage({super.key, this.api});
  final BookmarksApi? api;

  @override
  State<BookmarksPage> createState() => _BookmarksPageState();
}

class _BookmarksPageState extends State<BookmarksPage> {
  late final BookmarksApi _api = widget.api ?? BookmarksApi();
  final _search = TextEditingController();
  Timer? _debounce;
  List<Bookmark> _items = const [];
  List<BookmarkFolder> _folders = const [];
  List<String> _tags = const [];
  int? _folder; // null = alle
  String? _tag;
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    unawaited(_load(meta: true));
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _search.dispose();
    if (widget.api == null) _api.close();
    super.dispose();
  }

  Future<void> _load({bool meta = false}) async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final items = await _api.list(
        search: _search.text,
        tags: _tag == null ? const [] : [_tag!],
        folder: _folder,
      );
      if (meta) {
        _folders = await _api.folders();
        _tags = await _api.tags();
      }
      if (mounted) setState(() => _items = items);
    } on BookmarkException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  void _msg(String m) {
    if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(m)));
  }

  Future<void> _run(Future<void> Function() f, {bool meta = true}) async {
    try {
      await f();
      await _load(meta: meta);
    } on BookmarkException catch (e) {
      _msg(e.message);
    }
  }

  Future<void> _edit(Bookmark? b) async {
    final title = TextEditingController(text: b?.title ?? '');
    final url = TextEditingController(text: b?.url ?? 'https://');
    final desc = TextEditingController(text: b?.description ?? '');
    final tags = TextEditingController(text: b?.tags.join(', ') ?? '');
    var folder = b != null && b.folders.isNotEmpty ? b.folders.first : null;
    final flat = flattenFolders(_folders);
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setS) => AlertDialog(
          title: Text(b == null ? 'Neues Lesezeichen' : 'Lesezeichen bearbeiten'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(controller: title, decoration: const InputDecoration(labelText: 'Titel')),
                TextField(controller: url, keyboardType: TextInputType.url, decoration: const InputDecoration(labelText: 'Adresse')),
                TextField(controller: desc, maxLines: 3, decoration: const InputDecoration(labelText: 'Beschreibung')),
                TextField(controller: tags, decoration: const InputDecoration(labelText: 'Tags', helperText: 'Mit Komma trennen')),
                if (flat.isNotEmpty)
                  DropdownButtonFormField<int?>(
                    initialValue: flat.any((f) => f.id == folder) ? folder : null,
                    decoration: const InputDecoration(labelText: 'Ordner'),
                    items: [
                      const DropdownMenuItem<int?>(value: null, child: Text('(Hauptordner)')),
                      for (final f in flat) DropdownMenuItem<int?>(value: f.id, child: Text(f.title)),
                    ],
                    onChanged: (v) => setS(() => folder = v),
                  ),
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Abbrechen')),
            FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Speichern')),
          ],
        ),
      ),
    );
    if (ok != true) return;
    await _run(() async {
      final tl = parseTags(tags.text);
      final fl = folder == null ? <int>[] : [folder!];
      if (b == null) {
        await _api.create(url: url.text.trim(), title: title.text.trim(), description: desc.text.trim(), tags: tl, folders: fl);
      } else {
        await _api.update(Bookmark(id: b.id, url: url.text.trim(), title: title.text.trim(), description: desc.text.trim(), tags: tl, folders: fl));
      }
    });
  }

  Future<bool> _confirm(String title, String text) async =>
      await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text(title),
          content: Text(text),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Abbrechen')),
            FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Löschen')),
          ],
        ),
      ) ==
      true;

  Future<String?> _ask(String title, {String initial = ''}) async {
    final c = TextEditingController(text: initial);
    final r = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(title),
        content: TextField(controller: c, autofocus: true),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Abbrechen')),
          FilledButton(onPressed: () => Navigator.pop(ctx, c.text.trim()), child: const Text('OK')),
        ],
      ),
    );
    return (r == null || r.isEmpty) ? null : r;
  }

  Future<void> _folderMenu(String v) async {
    final cur = _folder == null ? null : flattenFolders(_folders).where((f) => f.id == _folder).firstOrNull;
    switch (v) {
      case 'new':
        final n = await _ask('Neuer Ordner');
        if (n != null) await _run(() => _api.createFolder(n, parent: _folder ?? -1));
      case 'rename':
        if (cur == null) return;
        final n = await _ask('Ordner umbenennen', initial: cur.title.trim());
        if (n != null) await _run(() => _api.renameFolder(cur.id, n));
      case 'delete':
        if (cur == null) return;
        if (await _confirm('Ordner löschen?', '„${cur.title.trim()}“ mit allen Unterordnern löschen.')) {
          _folder = null;
          await _run(() => _api.deleteFolder(cur.id));
        }
    }
  }

  Future<void> _tagMenu(String tag) async {
    final a = await showModalBottomSheet<String>(
      context: context,
      builder: (ctx) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          ListTile(title: Text('Tag „$tag“')),
          ListTile(leading: const Icon(Icons.edit), title: const Text('Umbenennen'), onTap: () => Navigator.pop(ctx, 'rename')),
          ListTile(leading: const Icon(Icons.delete_outline), title: const Text('Löschen'), onTap: () => Navigator.pop(ctx, 'delete')),
        ]),
      ),
    );
    if (a == 'rename') {
      final n = await _ask('Tag umbenennen', initial: tag);
      if (n != null) {
        if (_tag == tag) _tag = n;
        await _run(() => _api.renameTag(tag, n));
      }
    } else if (a == 'delete' && await _confirm('Tag löschen?', '„$tag“ von allen Lesezeichen entfernen.')) {
      if (_tag == tag) _tag = null;
      await _run(() => _api.deleteTag(tag));
    }
  }

  @override
  Widget build(BuildContext context) {
    final flat = flattenFolders(_folders);
    return Scaffold(
      appBar: AppBar(
        title: const Text('Lesezeichen'),
        actions: [
          IconButton(
            key: const Key('bm-browser'),
            tooltip: 'Browser öffnen',
            icon: const Icon(Icons.public),
            onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const FederBrowserPage())),
          ),
          PopupMenuButton<String>(
            onSelected: _folderMenu,
            itemBuilder: (_) => [
              const PopupMenuItem(value: 'new', child: Text('Neuer Ordner …')),
              if (_folder != null) const PopupMenuItem(value: 'rename', child: Text('Ordner umbenennen …')),
              if (_folder != null) const PopupMenuItem(value: 'delete', child: Text('Ordner löschen …')),
            ],
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton(
        key: const Key('bm-add'),
        tooltip: 'Neues Lesezeichen',
        onPressed: () => _edit(null),
        child: const Icon(Icons.add),
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
            child: TextField(
              key: const Key('bm-search'),
              controller: _search,
              decoration: const InputDecoration(prefixIcon: Icon(Icons.search), hintText: 'Suchen'),
              onChanged: (_) {
                _debounce?.cancel();
                _debounce = Timer(const Duration(milliseconds: 400), _load);
              },
            ),
          ),
          if (flat.isNotEmpty)
            SizedBox(
              height: 48,
              child: ListView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 8),
                children: [
                  Padding(
                    padding: const EdgeInsets.all(4),
                    child: ChoiceChip(
                      label: const Text('Alle'),
                      selected: _folder == null,
                      onSelected: (_) {
                        _folder = null;
                        _load();
                      },
                    ),
                  ),
                  for (final f in flat)
                    Padding(
                      padding: const EdgeInsets.all(4),
                      child: ChoiceChip(
                        avatar: const Icon(Icons.folder_outlined, size: 16),
                        label: Text(f.title.trim()),
                        selected: _folder == f.id,
                        onSelected: (_) {
                          _folder = f.id;
                          _load();
                        },
                      ),
                    ),
                ],
              ),
            ),
          if (_tags.isNotEmpty)
            SizedBox(
              height: 44,
              child: ListView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 8),
                children: [
                  for (final t in _tags)
                    Padding(
                      padding: const EdgeInsets.all(4),
                      child: GestureDetector(
                        onLongPress: () => _tagMenu(t),
                        child: FilterChip(
                          label: Text('#$t'),
                          selected: _tag == t,
                          onSelected: (s) {
                            _tag = s ? t : null;
                            _load();
                          },
                        ),
                      ),
                    ),
                ],
              ),
            ),
          if (_loading) const LinearProgressIndicator(),
          Expanded(
            child: _error != null
                ? Center(child: Padding(padding: const EdgeInsets.all(24), child: Text(_error!, textAlign: TextAlign.center)))
                : _items.isEmpty && !_loading
                    ? const Center(child: Text('Keine Lesezeichen gefunden.'))
                    : RefreshIndicator(
                        onRefresh: () => _load(meta: true),
                        child: ListView.builder(
                          itemCount: _items.length,
                          itemBuilder: (_, i) {
                            final b = _items[i];
                            return ListTile(
                              key: Key('bm-${b.id}'),
                              leading: const Icon(Icons.bookmark_outline),
                              title: Text(b.title, maxLines: 2, overflow: TextOverflow.ellipsis),
                              subtitle: Text(
                                [Uri.tryParse(b.url)?.host ?? b.url, if (b.tags.isNotEmpty) b.tags.map((t) => '#$t').join(' ')].join(' · '),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                              onTap: () {
                                final u = Uri.tryParse(b.url);
                                if (u != null) openLink(context, u);
                              },
                              trailing: PopupMenuButton<String>(
                                onSelected: (v) async {
                                  switch (v) {
                                    case 'edit':
                                      await _edit(b);
                                    case 'copy':
                                      await Clipboard.setData(ClipboardData(text: b.url));
                                      _msg('Adresse kopiert.');
                                    case 'delete':
                                      if (await _confirm('Lesezeichen löschen?', b.title)) {
                                        await _run(() => _api.delete(b.id), meta: false);
                                      }
                                  }
                                },
                                itemBuilder: (_) => const [
                                  PopupMenuItem(value: 'edit', child: Text('Bearbeiten …')),
                                  PopupMenuItem(value: 'copy', child: Text('Adresse kopieren')),
                                  PopupMenuItem(value: 'delete', child: Text('Löschen …')),
                                ],
                              ),
                            );
                          },
                        ),
                      ),
          ),
        ],
      ),
    );
  }
}
