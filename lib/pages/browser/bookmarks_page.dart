import 'package:saber/components/theming/feder_context_menu.dart';
import 'package:saber/components/scroll_actions.dart';
import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/data/bookmarks/bookmarks_api.dart';
import 'package:saber/data/bookmarks/bookmarks_cache.dart';
import 'package:saber/pages/browser/bookmark_dialog.dart';
import 'package:saber/pages/browser/feder_browser.dart';

/// Lesezeichen-Verwaltung (Nextcloud): durch Ordner navigieren, suchen,
/// anlegen, bearbeiten, löschen, mehrere auswählen und verschieben.
class BookmarksPage extends StatefulWidget {
  const BookmarksPage({super.key, this.api});
  final BookmarksApi? api;

  @override
  State<BookmarksPage> createState() => _BookmarksPageState();
}

class _BookmarksPageState extends State<BookmarksPage> {
  late final BookmarksApi _api = widget.api ?? BookmarksApi();
  final _cache = BookmarksCache.instance;
  final _search = TextEditingController();
  int _cur = -1; // aktueller Ordner, -1 = Hauptordner
  String? _tag;
  final _sel = <String>{}; // 'b<id>' und 'f<id>'

  @override
  void initState() {
    super.initState();
    _cache.addListener(_changed);
    unawaited(_cache.ensure(force: true, api: widget.api));
  }

  @override
  void dispose() {
    _cache.removeListener(_changed);
    _search.dispose();
    if (widget.api == null) _api.close();
    super.dispose();
  }

  void _changed() {
    if (!mounted) return;
    // Ordner kann inzwischen gelöscht sein.
    if (_cur != -1 && !_cache.folderMap.containsKey(_cur)) _cur = -1;
    setState(() {});
  }

  void _msg(String m) {
    if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(m)));
  }

  Future<void> _run(Future<void> Function() f) async {
    try {
      await f();
    } on BookmarkException catch (e) {
      _msg(e.message);
    }
    await _cache.refresh(api: widget.api);
  }

  bool get _searching => _search.text.trim().isNotEmpty || _tag != null;

  List<Bookmark> _visible() {
    if (!_searching) return _cache.inFolder(_cur);
    final words = _search.text.toLowerCase().split(RegExp(r'\s+')).where((w) => w.isNotEmpty).toList();
    return [
      for (final b in _cache.bookmarks)
        if ((_tag == null || b.tags.contains(_tag)) &&
            words.every((w) => '${b.title} ${b.url} ${b.description} ${b.tags.join(' ')}'.toLowerCase().contains(w)))
          b,
    ];
  }

  // ------------------------------------------------------------ Dialoge

  Future<String?> _ask(String title, {String initial = ''}) async {
    final c = TextEditingController(text: initial);
    final r = await showDialog<String>(useRootNavigator: false, 
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(title),
        content: TextField(contextMenuBuilder: federContextMenu, controller: c, autofocus: true),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Abbrechen')),
          FilledButton(onPressed: () => Navigator.pop(ctx, c.text.trim()), child: const Text('OK')),
        ],
      ),
    );
    return (r == null || r.isEmpty) ? null : r;
  }

  Future<bool> _confirm(String title, String text, {String ok = 'Löschen'}) async =>
      await showDialog<bool>(useRootNavigator: false, 
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text(title),
          content: Text(text),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Abbrechen')),
            FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text(ok)),
          ],
        ),
      ) ==
      true;

  /// Zielordner wählen. [exclude] sind gesperrte Ordner (Ordner selbst und Unterordner).
  /// Rückgabe: Ordner-ID (-1 = Hauptordner) oder null bei Abbruch.
  Future<int?> _pickFolder(String title, {Set<int> exclude = const {}}) async {
    final flat = <(int, String)>[(-1, 'Hauptordner')];
    void walk(List<BookmarkFolder> l, int d) {
      for (final f in l) {
        flat.add((f.id, '${'    ' * d}${f.title}'));
        walk(f.children, d + 1);
      }
    }

    walk(_cache.tree, 1);
    return showDialog<int>(useRootNavigator: false, 
      context: context,
      builder: (ctx) => SimpleDialog(
        title: Text(title),
        children: [
          SizedBox(
            width: 320,
            height: 360,
            child: ListView(
              children: [
                for (final e in flat)
                  ListTile(
                    dense: true,
                    enabled: !exclude.contains(e.$1),
                    leading: Icon(e.$1 == -1 ? Icons.home_outlined : Icons.folder_outlined),
                    title: Text(e.$2.trimLeft(), maxLines: 1, overflow: TextOverflow.ellipsis),
                    contentPadding: EdgeInsets.only(left: 12.0 + (e.$2.length - e.$2.trimLeft().length) * 3, right: 12),
                    onTap: () => Navigator.pop(ctx, e.$1),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _edit(Bookmark? b) async {
    final title = TextEditingController(text: b?.title ?? '');
    final url = TextEditingController(text: b?.url ?? 'https://');
    final desc = TextEditingController(text: b?.description ?? '');
    final tags = TextEditingController(text: b?.tags.join(', ') ?? '');
    var folder = b != null ? (b.folders.isEmpty ? -1 : b.folders.first) : _cur;
    final ok = await showDialog<bool>(useRootNavigator: false, 
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setS) => AlertDialog(
          title: Text(b == null ? 'Neues Lesezeichen' : 'Lesezeichen bearbeiten'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(contextMenuBuilder: federContextMenu, controller: title, decoration: const InputDecoration(labelText: 'Titel')),
                TextField(contextMenuBuilder: federContextMenu, controller: url, keyboardType: TextInputType.url, decoration: const InputDecoration(labelText: 'Adresse')),
                TextField(contextMenuBuilder: federContextMenu, controller: desc, maxLines: 3, decoration: const InputDecoration(labelText: 'Beschreibung')),
                TextField(contextMenuBuilder: federContextMenu, controller: tags, decoration: const InputDecoration(labelText: 'Tags', helperText: 'Mit Komma trennen')),
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.folder_outlined),
                  title: Text(folder == -1 ? 'Hauptordner' : (_cache.folderMap[folder]?.title ?? 'Ordner')),
                  trailing: const Icon(Icons.arrow_drop_down),
                  onTap: () async {
                    final r = await _pickFolder('Ordner wählen');
                    if (r != null) setS(() => folder = r);
                  },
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
      final fl = [folder];
      if (b == null) {
        await _api.create(url: url.text.trim(), title: title.text.trim(), description: desc.text.trim(), tags: tl, folders: folder == -1 ? const [] : fl);
      } else {
        final oldFolder = b.folders.isEmpty ? -1 : b.folders.first;
        await _api.patch(
          b.id,
          url: url.text.trim() != b.url ? url.text.trim() : null,
          title: title.text.trim() != b.title ? title.text.trim() : null,
          description: desc.text.trim() != b.description ? desc.text.trim() : null,
          tags: tl.join('\u0000') != b.tags.join('\u0000') ? tl : null,
          folders: folder != oldFolder ? fl : null,
        );
      }
    });
  }

  Future<void> _newFolder() async {
    final n = await _ask('Neuer Ordner');
    if (n != null) await _run(() => _api.createFolder(n, parent: _cur));
  }

  Future<void> _renameFolder(BookmarkFolder f) async {
    final n = await _ask('Ordner umbenennen', initial: f.title);
    if (n != null) await _run(() => _api.renameFolder(f.id, n));
  }

  int _countIn(int folderId) {
    final ids = _cache.descendants(folderId);
    return _cache.bookmarks.where((b) => b.folders.any(ids.contains)).length;
  }

  Future<void> _deleteFolder(BookmarkFolder f) async {
    final n = _countIn(f.id);
    if (await _confirm('Ordner löschen?', '„${f.title}“ mit allen Unterordnern und $n Lesezeichen löschen. Das lässt sich nicht rückgängig machen.')) {
      await _run(() => _api.deleteFolder(f.id));
    }
  }

  Future<void> _moveFolder(BookmarkFolder f) async {
    final t = await _pickFolder('„${f.title}“ verschieben nach', exclude: _cache.descendants(f.id));
    if (t != null && t != f.parent) await _run(() => _api.moveFolder(f.id, t));
  }

  Future<void> _moveBookmark(Bookmark b) async {
    final t = await _pickFolder('„${b.title}“ verschieben nach');
    if (t != null) await _run(() => _api.patch(b.id, folders: [t]));
  }

  Future<void> _deleteBookmark(Bookmark b) async {
    if (await _confirm('Lesezeichen löschen?', b.title)) await _run(() => _api.delete(b.id));
  }

  /// Verschiebt einen Eintrag innerhalb des aktuellen Ordners: 'top', 'up', 'down', 'bottom'.
  Future<void> _reorder(OrderItem item, String mode) async {
    await _run(() async {
      // Der Server verlangt ALLE Kinder des Ordners. Darum die echte Reihenfolge frisch holen
      // (der lokale Zwischenspeicher kann veraltet sein oder Einträge nicht kennen).
      final server = (await _api.childOrder(folder: _cur, layers: 1))[_cur] ?? const <OrderItem>[];
      final all = [...server];
      if (!all.contains(item)) all.add(item);
      final same = [for (final e in all) if (e.isFolder == item.isFolder) e];
      final i = same.indexOf(item);
      same.removeAt(i);
      final to = switch (mode) {
        'top' => 0,
        'bottom' => same.length,
        'up' => (i - 1).clamp(0, same.length),
        _ => (i + 1).clamp(0, same.length),
      };
      same.insert(to, item);
      // Ordner und Lesezeichen behalten ihre Plätze; nur die Gruppe des Eintrags wird neu geordnet.
      var k = 0;
      final result = [for (final e in all) e.isFolder == item.isFolder ? same[k++] : e];
      await _api.setChildOrder(_cur, result);
    });
  }

  // ------------------------------------------------------------ Auswahl

  void _toggle(String k) => setState(() => _sel.contains(k) ? _sel.remove(k) : _sel.add(k));

  Future<void> _moveSelected() async {
    final folderIds = [for (final k in _sel) if (k.startsWith('f')) int.parse(k.substring(1))];
    final exclude = <int>{for (final f in folderIds) ..._cache.descendants(f)};
    final t = await _pickFolder('${_sel.length} Einträge verschieben nach', exclude: exclude);
    if (t == null) return;
    final marks = [for (final k in _sel) if (k.startsWith('b')) int.parse(k.substring(1))];
    final byId = {for (final b in _cache.bookmarks) b.id: b};
    setState(_sel.clear);
    await _run(() async {
      for (final id in marks) {
        final b = byId[id];
        if (b != null) await _api.patch(b.id, folders: [t]);
      }
      for (final f in folderIds) {
        if (f != t) await _api.moveFolder(f, t);
      }
    });
  }

  Future<void> _deleteSelected() async {
    final folderIds = [for (final k in _sel) if (k.startsWith('f')) int.parse(k.substring(1))];
    final marks = [for (final k in _sel) if (k.startsWith('b')) int.parse(k.substring(1))];
    if (!await _confirm('Auswahl löschen?', '${marks.length} Lesezeichen und ${folderIds.length} Ordner (samt Inhalt) löschen.')) return;
    setState(_sel.clear);
    await _run(() async {
      for (final f in folderIds) {
        await _api.deleteFolder(f);
      }
      for (final id in marks) {
        // Lesezeichen in gelöschten Ordnern sind schon weg: Fehler dort ignorieren.
        try {
          await _api.delete(id);
        } on BookmarkException {
          // schon gelöscht
        }
      }
    });
  }

  // ------------------------------------------------------------ Bauen

  Widget _crumbs() {
    final path = _cache.pathTo(_cur);
    return SizedBox(
      height: 40,
      child: ListView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 8),
        children: [
          TextButton(onPressed: () => setState(() => _cur = -1), child: const Text('Lesezeichen')),
          for (final f in path) ...[
            const Icon(Icons.chevron_right, size: 18),
            TextButton(onPressed: () => setState(() => _cur = f.id), child: Text(f.title)),
          ],
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final selecting = _sel.isNotEmpty;
    final folders = _searching ? const <BookmarkFolder>[] : _cache.subfolders(_cur);
    final items = _visible();
    final curFolder = _cache.folderMap[_cur];
    return PopScope(
      canPop: !selecting && (_cur == -1 || _searching),
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        setState(() {
          if (selecting) {
            _sel.clear();
          } else if (curFolder != null) {
            _cur = curFolder.parent;
          }
        });
      },
      child: Scaffold(
        appBar: selecting
            ? AppBar(
                leading: IconButton(icon: const Icon(Icons.close), onPressed: () => setState(_sel.clear)),
                title: Text('${_sel.length} ausgewählt'),
                actions: [
                  IconButton(key: const Key('bm-sel-move'), tooltip: 'Verschieben', icon: const Icon(Icons.drive_file_move_outline), onPressed: _moveSelected),
                  IconButton(key: const Key('bm-sel-delete'), tooltip: 'Löschen', icon: const Icon(Icons.delete_outline), onPressed: _deleteSelected),
                ],
              )
            : AppBar(
                title: Text(curFolder == null || _searching ? 'Lesezeichen' : curFolder.title),
                actions: [ScrollActions(children: [
                  IconButton(
                    key: const Key('bm-browser'),
                    tooltip: 'Browser öffnen',
                    icon: const Icon(Icons.public),
                    onPressed: () => Navigator.of(context).push(federBrowserRoute()),
                  ),
                  IconButton(key: const Key('bm-new-folder'), tooltip: 'Neuer Ordner', icon: const Icon(Icons.create_new_folder_outlined), onPressed: _newFolder),
                  IconButton(tooltip: 'Neu laden', icon: const Icon(Icons.refresh), onPressed: () => _cache.refresh(api: widget.api)),
                ])],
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
              child: TextField(contextMenuBuilder: federContextMenu, 
                key: const Key('bm-search'),
                controller: _search,
                decoration: InputDecoration(
                  prefixIcon: const Icon(Icons.search),
                  hintText: 'In allen Lesezeichen suchen',
                  suffixIcon: _search.text.isEmpty ? null : IconButton(icon: const Icon(Icons.clear), onPressed: () => setState(_search.clear)),
                ),
                onChanged: (_) => setState(() {}),
              ),
            ),
            if (_cache.tags.isNotEmpty)
              SizedBox(
                height: 44,
                child: ListView(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  children: [
                    for (final t in _cache.tags)
                      Padding(
                        padding: const EdgeInsets.all(4),
                        child: FilterChip(
                          label: Text('#$t'),
                          selected: _tag == t,
                          onSelected: (s) => setState(() => _tag = s ? t : null),
                        ),
                      ),
                  ],
                ),
              ),
            if (!_searching) _crumbs(),
            if (_cache.loading) const LinearProgressIndicator(),
            Expanded(
              child: _cache.error != null && _cache.bookmarks.isEmpty
                  ? Center(child: Padding(padding: const EdgeInsets.all(24), child: Text(_cache.error!, textAlign: TextAlign.center)))
                  : (folders.isEmpty && items.isEmpty && !_cache.loading)
                      ? Center(child: Text(_searching ? 'Nichts gefunden.' : 'Dieser Ordner ist leer.'))
                      : RefreshIndicator(
                          onRefresh: () => _cache.refresh(api: widget.api),
                          child: ListView(
                            children: [
                              for (final f in folders) _folderTile(f),
                              for (final b in items) _bookmarkTile(b),
                              const SizedBox(height: 80),
                            ],
                          ),
                        ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _folderTile(BookmarkFolder f) {
    final k = 'f${f.id}';
    final sel = _sel.contains(k);
    return ListTile(
      key: Key('bm-folder-${f.id}'),
      selected: sel,
      leading: Icon(sel ? Icons.check_circle : Icons.folder_outlined),
      title: Text(f.title, maxLines: 1, overflow: TextOverflow.ellipsis),
      subtitle: Text('${_cache.subfolders(f.id).length} Ordner · ${_cache.inFolder(f.id).length} Lesezeichen'),
      onTap: () => _sel.isNotEmpty ? _toggle(k) : setState(() => _cur = f.id),
      onLongPress: () => _toggle(k),
      trailing: _sel.isNotEmpty
          ? null
          : PopupMenuButton<String>(
              onSelected: (v) {
                switch (v) {
                  case 'top' || 'up' || 'down' || 'bottom':
                    _reorder(OrderItem('folder', f.id), v);
                  case 'rename':
                    _renameFolder(f);
                  case 'move':
                    _moveFolder(f);
                  case 'delete':
                    _deleteFolder(f);
                }
              },
              itemBuilder: (_) => const [
                PopupMenuItem(value: 'top', child: Text('Ganz nach oben')),
                PopupMenuItem(value: 'up', child: Text('Nach oben')),
                PopupMenuItem(value: 'down', child: Text('Nach unten')),
                PopupMenuItem(value: 'bottom', child: Text('Ganz nach unten')),
                PopupMenuItem(value: 'rename', child: Text('Umbenennen …')),
                PopupMenuItem(value: 'move', child: Text('Verschieben …')),
                PopupMenuItem(value: 'delete', child: Text('Löschen …')),
              ],
            ),
    );
  }

  Widget _bookmarkTile(Bookmark b) {
    final k = 'b${b.id}';
    final sel = _sel.contains(k);
    return ListTile(
      key: Key('bm-${b.id}'),
      selected: sel,
      leading: Icon(sel ? Icons.check_circle : Icons.bookmark_outline),
      title: Text(b.title, maxLines: 2, overflow: TextOverflow.ellipsis),
      subtitle: Text(
        [Uri.tryParse(b.url)?.host ?? b.url, if (b.tags.isNotEmpty) b.tags.map((t) => '#$t').join(' ')].join(' · '),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
      onTap: () {
        if (_sel.isNotEmpty) return _toggle(k);
        final u = Uri.tryParse(b.url);
        if (u != null) openLink(context, u);
      },
      onLongPress: () => _toggle(k),
      trailing: _sel.isNotEmpty
          ? null
          : PopupMenuButton<String>(
              onSelected: (v) async {
                switch (v) {
                  case 'top' || 'up' || 'down' || 'bottom':
                    await _reorder(OrderItem('bookmark', b.id), v);
                  case 'edit':
                    await _edit(b);
                  case 'move':
                    await _moveBookmark(b);
                  case 'copy':
                    await Clipboard.setData(ClipboardData(text: b.url));
                    _msg('Adresse kopiert.');
                  case 'delete':
                    await _deleteBookmark(b);
                }
              },
              itemBuilder: (_) => [
                if (!_searching) ...const [
                  PopupMenuItem(value: 'top', child: Text('Ganz nach oben')),
                  PopupMenuItem(value: 'up', child: Text('Nach oben')),
                  PopupMenuItem(value: 'down', child: Text('Nach unten')),
                  PopupMenuItem(value: 'bottom', child: Text('Ganz nach unten')),
                ],
                const PopupMenuItem(value: 'edit', child: Text('Bearbeiten …')),
                const PopupMenuItem(value: 'move', child: Text('Verschieben …')),
                const PopupMenuItem(value: 'copy', child: Text('Adresse kopieren')),
                const PopupMenuItem(value: 'delete', child: Text('Löschen …')),
              ],
            ),
    );
  }
}
