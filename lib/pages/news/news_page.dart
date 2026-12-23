import 'dart:async';
import 'package:saber/pages/news/news_ablage_sink.dart';
import 'package:saber/components/scroll_actions.dart';

import 'package:material_ui/material_ui.dart';
import 'package:saber/components/theming/feder_context_menu.dart';
import 'package:saber/data/news/news_badge.dart';
import 'package:saber/data/news/news_cache.dart';
import 'package:saber/data/news/news_html.dart';
import 'package:saber/pages/news/news_thumb.dart';
import 'package:saber/data/news/news_to_doc.dart';
import 'package:saber/data/news/nextcloud_news.dart';
import 'package:saber/pages/browser/feder_browser.dart';
import 'package:url_launcher/url_launcher.dart';

/// Öffnet eine Adresse im Standardbrowser (in Tests austauschbar).
Future<bool> Function(Uri url) newsOpenUrl = (u) => launchUrl(u, mode: LaunchMode.externalApplication);

/// Öffnet einen Link je nach Einstellung im Feder-Browser oder extern
/// (in Tests austauschbar).
Future<bool> Function(BuildContext context, Uri url) newsOpenLink = (context, u) async {
  await openLink(context, u);
  return true;
};

String _two(int n) => n.toString().padLeft(2, '0');

String newsDate(DateTime? d) =>
    d == null ? '' : '${_two(d.day)}.${_two(d.month)}.${d.year} ${_two(d.hour)}:${_two(d.minute)}';

/// Nachrichten aus der Nextcloud-News-App: Ordner und Feeds des Servers,
/// Artikel mit Vorschau, Feeds anlegen und löschen.
class NewsPage extends StatefulWidget {
  const NewsPage({super.key, this.api, this.store, this.docs});

  /// Nur für Tests: eigene Dokumentablage.
  final NewsDocSink? docs;

  /// Nur für Tests: eigener Zugang und Zwischenspeicher.
  final NewsApi? api;
  final NewsStore? store;

  @override
  State<NewsPage> createState() => _NewsPageState();
}

class _NewsPageState extends State<NewsPage> {
  late final NewsApi _api = widget.api ?? NewsApi();
  late final NewsCache _cache = NewsCache(widget.store ?? FileNewsStore());
  bool _loading = true;
  String? _error;
  bool _offline = false;
  final _folderCtl = <int, ExpansionTileController>{};

  @override
  void initState() {
    super.initState();
    _start();
  }

  Future<void> _start() async {
    await _cache.load();
    if (mounted) setState(() {});
    await _refresh();
  }

  Future<void> _refresh() async {
    final why = widget.api == null ? NewsApi.notReadyReason() : null;
    if (why != null) {
      setState(() {
        _loading = false;
        _error = why;
      });
      return;
    }
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final r = await Future.wait<Object>([_api.folders(), _api.feedsInfo()]);
      final info = r[1] as ({List<NewsFeed> feeds, int newestItemId});
      _cache.putStructure(r[0] as List<NewsFolder>, info.feeds, newest: info.newestItemId);
      NewsBadge.unread.value = NewsBadge.sum(info.feeds);
      await _cache.save();
      if (mounted) setState(() => _offline = false);
    } on NewsException catch (e) {
      if (mounted) {
        setState(() {
          _error = e.message;
          _offline = _cache.hasStructure;
        });
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Map<int, String> get _feedNames => {for (final f in _cache.feeds) f.id: f.title};

  Future<void> _open(String title, NewsScope scope, int id) async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => NewsListPage(
          api: _api,
          cache: _cache,
          title: title,
          scope: scope,
          id: id,
          feedNames: _feedNames,
          docs: widget.docs,
        ),
      ),
    );
    if (mounted) unawaited(_refresh());
  }

  Future<void> _addFeed() async {
    final r = await showDialog<({String url, int? folder})>(
      context: context,
      builder: (_) => _AddFeedDialog(folders: _cache.folders),
    );
    if (r == null || !mounted) return;
    try {
      final f = await _api.addFeed(r.url, folderId: r.folder);
      _snack('„${f.title}“ angelegt.');
      await _refresh();
    } on NewsException catch (e) {
      _snack(e.message);
    }
  }

  Future<void> _deleteFeed(NewsFeed f) async {
    final ok = await showDialog<bool>(useRootNavigator: false, 
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Feed löschen?'),
        content: Text('„${f.title}“ wird mit allen Artikeln aus der News-App auf deinem Server gelöscht. '
            'Das lässt sich nicht rückgängig machen.'),
        actions: [
          TextButton(onPressed: () => Navigator.of(c).pop(false), child: const Text('Abbrechen')),
          FilledButton(
            key: const Key('news-delete-confirm'),
            onPressed: () => Navigator.of(c).pop(true),
            child: const Text('Löschen'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    try {
      await _api.deleteFeed(f.id);
      _snack('„${f.title}“ gelöscht.');
      await _refresh();
    } on NewsException catch (e) {
      _snack(e.message);
    }
  }

  /// Führt eine Serveränderung aus, meldet das Ergebnis und lädt die Übersicht neu.
  Future<void> _run(Future<void> Function() job, String done) async {
    try {
      await job();
      _snack(done);
    } on NewsException catch (e) {
      _snack(e.message);
    }
    if (mounted) await _refresh();
  }

  Future<String?> _askName(String title, String label, {String initial = ''}) {
    return showDialog<String>(useRootNavigator: false, 
      context: context,
      builder: (_) => _NameDialog(title: title, label: label, initial: initial),
    );
  }

  Future<void> _markAll(String name, NewsScope scope, int id, int unread) async {
    if (!await _confirmMarkAll(context, name, unread: unread) || !mounted) return;
    if (_cache.newestItemId <= 0) {
      _snack('Es gibt noch keine Artikel.');
      return;
    }
    await _run(() => _api.markAllRead(scope, id, _cache.newestItemId), '„$name“: alles als gelesen markiert.');
  }

  Future<void> _newFolder() async {
    final name = await _askName('Ordner anlegen', 'Name des Ordners');
    if (name == null || !mounted) return;
    await _run(() async => _api.createFolder(name), 'Ordner „$name“ angelegt.');
  }

  Future<void> _renameFolder(NewsFolder f) async {
    final name = await _askName('Ordner umbenennen', 'Neuer Name', initial: f.name);
    if (name == null || name == f.name || !mounted) return;
    await _run(() => _api.renameFolder(f.id, name), 'Ordner heißt jetzt „$name“.');
  }

  Future<void> _deleteFolder(NewsFolder f, int feedCount) async {
    final ok = await showDialog<bool>(useRootNavigator: false, 
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Ordner löschen?'),
        content: Text(
          feedCount == 0
              ? '„${f.name}“ ist leer und wird gelöscht.'
              : 'Achtung: Die News-App löscht mit dem Ordner „${f.name}“ auch die $feedCount '
                    'Feed${feedCount == 1 ? '' : 's'} darin samt allen Artikeln auf deinem Server. '
                    'Das lässt sich nicht rückgängig machen. Wenn du die Feeds behalten willst, verschiebe sie '
                    'vorher in einen anderen Ordner.',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.of(c).pop(false), child: const Text('Abbrechen')),
          FilledButton(
            key: const Key('news-folder-delete-confirm'),
            onPressed: () => Navigator.of(c).pop(true),
            child: Text(feedCount == 0 ? 'Löschen' : 'Ordner und Feeds löschen'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    await _run(() => _api.deleteFolder(f.id), 'Ordner „${f.name}“ gelöscht.');
  }

  Future<void> _renameFeed(NewsFeed f) async {
    final name = await _askName('Feed umbenennen', 'Neuer Name', initial: f.title);
    if (name == null || name == f.title || !mounted) return;
    await _run(() => _api.renameFeed(f.id, name), 'Feed heißt jetzt „$name“.');
  }

  Future<void> _moveFeed(NewsFeed f) async {
    // -1 = ohne Ordner (null lässt sich im Dialog nicht von „abgebrochen“ unterscheiden).
    final pick = await showDialog<int>(useRootNavigator: false, 
      context: context,
      builder: (c) => SimpleDialog(
        title: Text('„${f.title}“ verschieben nach'),
        children: [
          SimpleDialogOption(
            key: const Key('news-move-none'),
            onPressed: () => Navigator.of(c).pop(-1),
            child: Text('Ohne Ordner${f.folderId == null ? '  (aktuell)' : ''}'),
          ),
          for (final fo in _cache.folders)
            SimpleDialogOption(
              key: Key('news-move-${fo.id}'),
              onPressed: () => Navigator.of(c).pop(fo.id),
              child: Text('${fo.name}${f.folderId == fo.id ? '  (aktuell)' : ''}'),
            ),
        ],
      ),
    );
    if (pick == null || !mounted) return;
    final target = pick < 0 ? null : pick;
    if (target == f.folderId) return;
    await _run(() => _api.moveFeed(f.id, target), 'Feed verschoben.');
  }

  void _snack(String t) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(t)));
  }

  Widget _feedTile(NewsFeed f) {
    return ListTile(
      key: Key('news-feed-${f.id}'),
      dense: true,
      leading: const Icon(Icons.rss_feed),
      title: Text(f.title, maxLines: 1, overflow: TextOverflow.ellipsis),
      subtitle: Text(
        f.error.isNotEmpty ? f.error : (f.unread > 0 ? '${f.unread} ungelesen' : 'alles gelesen'),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
      onTap: () => _open(f.title, NewsScope.feed, f.id),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (f.unread > 0) Text('${f.unread}', style: const TextStyle(fontWeight: FontWeight.bold)),
          PopupMenuButton<String>(
            key: Key('news-feed-menu-${f.id}'),
            onSelected: (v) {
              switch (v) {
                case 'read':
                  _markAll(f.title, NewsScope.feed, f.id, f.unread);
                case 'rename':
                  _renameFeed(f);
                case 'move':
                  _moveFeed(f);
                case 'delete':
                  _deleteFeed(f);
                case 'site':
                  final u = Uri.tryParse(f.link.isEmpty ? f.url : f.link);
                  if (u != null && (u.scheme == 'https' || u.scheme == 'http')) newsOpenLink(context, u);
              }
            },
            itemBuilder: (_) => [
              const PopupMenuItem(value: 'read', child: Text('Alle als gelesen markieren')),
              const PopupMenuItem(value: 'rename', child: Text('Umbenennen …')),
              const PopupMenuItem(value: 'move', child: Text('In anderen Ordner verschieben …')),
              const PopupMenuItem(value: 'site', child: Text('Webseite im Browser öffnen')),
              const PopupMenuItem(value: 'delete', child: Text('Feed löschen …')),
            ],
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final feeds = _cache.feeds;
    final folderIds = {for (final f in _cache.folders) f.id};
    final folders = [..._cache.folders]..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    int unreadOf(Iterable<NewsFeed> l) => l.fold(0, (s, f) => s + f.unread);
    final loose = feeds.where((f) => f.folderId == null || !folderIds.contains(f.folderId)).toList()
      ..sort((a, b) => a.title.toLowerCase().compareTo(b.title.toLowerCase()));

    return Scaffold(
      appBar: AppBar(
        title: const Text('Nachrichten'),
        actions: [ScrollActions(children: [
          IconButton(key: const Key('news-refresh'), tooltip: 'Aktualisieren', icon: const Icon(Icons.refresh), onPressed: _loading ? null : _refresh),
          IconButton(
            key: const Key('news-add-folder'),
            tooltip: 'Ordner anlegen',
            icon: const Icon(Icons.create_new_folder_outlined),
            onPressed: _cache.hasStructure && !_offline ? _newFolder : null,
          ),
          IconButton(
            key: const Key('news-add'),
            tooltip: 'Feed hinzufügen',
            icon: const Icon(Icons.add),
            onPressed: _cache.hasStructure && !_offline ? _addFeed : null,
          ),
        ])],
        bottom: _loading ? const PreferredSize(preferredSize: Size.fromHeight(2), child: LinearProgressIndicator()) : null,
      ),
      body: RefreshIndicator(
        onRefresh: _refresh,
        child: ListView(
          children: [
            if (_error != null)
              Container(
                key: const Key('news-error'),
                color: Theme.of(context).colorScheme.errorContainer,
                padding: const EdgeInsets.all(12),
                child: Text(
                  _offline ? '$_error\nAngezeigt wird der zuletzt geladene Stand.' : _error!,
                  style: TextStyle(color: Theme.of(context).colorScheme.onErrorContainer),
                ),
              ),
            if (_cache.hasStructure || !_loading) ...[
              ListTile(
                key: const Key('news-all'),
                leading: const Icon(Icons.inbox),
                title: const Text('Alle ungelesenen'),
                subtitle: Text(
                  !_cache.hasStructure
                      ? ''
                      : (unreadOf(feeds) > 0 ? '${unreadOf(feeds)} ungelesen in ${feeds.length} Feeds' : 'Alles gelesen'),
                  key: const Key('news-all-count'),
                ),
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (unreadOf(feeds) > 0) Text('${unreadOf(feeds)}', style: const TextStyle(fontWeight: FontWeight.bold)),
                    PopupMenuButton<String>(
                      key: const Key('news-all-menu'),
                      enabled: _cache.hasStructure && !_offline,
                      onSelected: (_) => _markAll('Alle Feeds', NewsScope.all, 0, unreadOf(feeds)),
                      itemBuilder: (_) => const [PopupMenuItem(value: 'read', child: Text('Alle als gelesen markieren'))],
                    ),
                  ],
                ),
                onTap: _cache.hasStructure ? () => _open('Alle ungelesenen', NewsScope.all, 0) : null,
              ),
              ListTile(
                key: const Key('news-starred'),
                leading: const Icon(Icons.star),
                title: const Text('Mit Stern'),
                onTap: _cache.hasStructure ? () => _open('Mit Stern', NewsScope.starred, 0) : null,
              ),
              const Divider(height: 1),
            ],
            for (final fo in folders)
              Builder(builder: (_) {
                final inside = feeds.where((f) => f.folderId == fo.id).toList()
                  ..sort((a, b) => a.title.toLowerCase().compareTo(b.title.toLowerCase()));
                final unread = unreadOf(inside);
                final ctl = _folderCtl.putIfAbsent(fo.id, ExpansionTileController.new);
                return ExpansionTile(
                  key: Key('news-folder-${fo.id}'),
                  controller: ctl,
                  // Pfeil klappt auf/zu; Tippen auf den Ordner selbst zeigt alle Nachrichten.
                  trailing: IconButton(
                    key: Key('news-folder-expand-${fo.id}'),
                    tooltip: 'Feeds ein-/ausblenden',
                    icon: const Icon(Icons.expand_more),
                    onPressed: () => ctl.isExpanded ? ctl.collapse() : ctl.expand(),
                  ),
                  leading: const Icon(Icons.folder_outlined),
                  title: Row(
                    children: [
                      Expanded(
                        child: InkWell(
                          key: Key('news-folder-title-${fo.id}'),
                          onTap: () => _open(fo.name, NewsScope.folder, fo.id),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(vertical: 8),
                            child: Text(fo.name, maxLines: 1, overflow: TextOverflow.ellipsis),
                          ),
                        ),
                      ),
                      if (unread > 0) Text('$unread', style: const TextStyle(fontWeight: FontWeight.bold)),
                      PopupMenuButton<String>(
                        key: Key('news-folder-menu-${fo.id}'),
                        onSelected: (v) {
                          switch (v) {
                            case 'read':
                              _markAll(fo.name, NewsScope.folder, fo.id, unread);
                            case 'rename':
                              _renameFolder(fo);
                            case 'delete':
                              _deleteFolder(fo, inside.length);
                          }
                        },
                        itemBuilder: (_) => const [
                          PopupMenuItem(value: 'read', child: Text('Alle als gelesen markieren')),
                          PopupMenuItem(value: 'rename', child: Text('Umbenennen …')),
                          PopupMenuItem(value: 'delete', child: Text('Ordner löschen …')),
                        ],
                      ),
                    ],
                  ),
                  subtitle: Text(
                    '${inside.length} Feed${inside.length == 1 ? '' : 's'} · ${unread > 0 ? '$unread ungelesen' : 'alles gelesen'}',
                  ),
                  children: [
                    for (final f in inside) _feedTile(f),
                  ],
                );
              }),
            if (loose.isNotEmpty) ...[
              const Padding(
                padding: EdgeInsets.fromLTRB(16, 12, 16, 4),
                child: Text('Ohne Ordner', style: TextStyle(fontWeight: FontWeight.bold)),
              ),
              for (final f in loose) _feedTile(f),
            ],
            if (_cache.hasStructure && feeds.isEmpty && folders.isEmpty)
              const Padding(
                padding: EdgeInsets.all(24),
                child: Text('Noch keine Feeds. Lege oben mit „+“ den ersten an.'),
              ),
          ],
        ),
      ),
    );
  }
}

class _AddFeedDialog extends StatefulWidget {
  const _AddFeedDialog({required this.folders});
  final List<NewsFolder> folders;

  @override
  State<_AddFeedDialog> createState() => _AddFeedDialogState();
}

class _AddFeedDialogState extends State<_AddFeedDialog> {
  final _url = TextEditingController();
  int? _folder;

  @override
  void dispose() {
    _url.dispose();
    super.dispose();
  }

  bool get _valid {
    final u = Uri.tryParse(_url.text.trim());
    return u != null && (u.scheme == 'https' || u.scheme == 'http') && u.host.isNotEmpty;
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Feed hinzufügen'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          TextField(contextMenuBuilder: federContextMenu, 
            key: const Key('news-url'),
            controller: _url,
            autofocus: true,
            keyboardType: TextInputType.url,
            onChanged: (_) => setState(() {}),
            decoration: const InputDecoration(labelText: 'Adresse des Feeds', hintText: 'https://…/feed.xml'),
          ),
          const SizedBox(height: 12),
          DropdownButtonFormField<int?>(
            key: const Key('news-folder-pick'),
            initialValue: _folder,
            decoration: const InputDecoration(labelText: 'Ordner'),
            items: [
              const DropdownMenuItem<int?>(value: null, child: Text('Ohne Ordner')),
              for (final f in widget.folders) DropdownMenuItem<int?>(value: f.id, child: Text(f.name)),
            ],
            onChanged: (v) => setState(() => _folder = v),
          ),
          const SizedBox(height: 8),
          Text(
            'Der Server (nicht dieses Gerät) lädt den Feed. Ordner legst du in der News-App an.',
            style: Theme.of(context).textTheme.bodySmall,
          ),
        ],
      ),
      actions: [
        TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Abbrechen')),
        FilledButton(
          key: const Key('news-add-confirm'),
          onPressed: _valid ? () => Navigator.of(context).pop((url: _url.text.trim(), folder: _folder)) : null,
          child: const Text('Hinzufügen'),
        ),
      ],
    );
  }
}

Future<bool> _confirmMarkAll(BuildContext context, String name, {int? unread}) async {
  final r = await showDialog<bool>(useRootNavigator: false, 
    context: context,
    builder: (c) => AlertDialog(
      title: const Text('Alle als gelesen markieren?'),
      content: Text(
        unread == null
            ? 'Alle Artikel in „$name“ werden als gelesen markiert.'
            : '$unread ungelesene Artikel in „$name“ werden als gelesen markiert.',
      ),
      actions: [
        TextButton(onPressed: () => Navigator.of(c).pop(false), child: const Text('Abbrechen')),
        FilledButton(
          key: const Key('news-markall-confirm'),
          onPressed: () => Navigator.of(c).pop(true),
          child: const Text('Markieren'),
        ),
      ],
    ),
  );
  return r == true;
}

class _NameDialog extends StatefulWidget {
  const _NameDialog({required this.title, required this.label, required this.initial});
  final String title, label, initial;

  @override
  State<_NameDialog> createState() => _NameDialogState();
}

class _NameDialogState extends State<_NameDialog> {
  late final _c = TextEditingController(text: widget.initial);

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.title),
      content: TextField(contextMenuBuilder: federContextMenu, 
        key: const Key('news-name'),
        controller: _c,
        autofocus: true,
        onChanged: (_) => setState(() {}),
        decoration: InputDecoration(labelText: widget.label),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Abbrechen')),
        FilledButton(
          key: const Key('news-name-ok'),
          onPressed: _c.text.trim().isEmpty ? null : () => Navigator.of(context).pop(_c.text.trim()),
          child: const Text('OK'),
        ),
      ],
    );
  }
}

/// Artikelliste eines Feeds, Ordners, aller ungelesenen oder der Sterne.
class NewsListPage extends StatefulWidget {
  const NewsListPage({
    super.key,
    required this.api,
    required this.cache,
    required this.title,
    required this.scope,
    required this.id,
    required this.feedNames,
    this.docs,
  });

  final NewsDocSink? docs;
  final NewsApi api;
  final NewsCache cache;
  final String title;
  final NewsScope scope;
  final int id;
  final Map<int, String> feedNames;

  @override
  State<NewsListPage> createState() => _NewsListPageState();
}

class _NewsListPageState extends State<NewsListPage> {
  static const _batch = 40;
  var _items = <NewsItem>[];
  bool _loading = true;
  bool _more = false;
  bool _showRead = false;
  String? _error;

  String get _key => '${widget.scope.code}:${widget.id}:${_showRead ? 'all' : 'unread'}';

  /// Sterne zeigen immer auch Gelesenes.
  bool get _unreadOnly => widget.scope != NewsScope.starred && !_showRead;

  @override
  void initState() {
    super.initState();
    final cached = widget.cache.lists[_key];
    if (cached != null) _items = [...cached.items];
    _load(reset: true);
  }

  Future<void> _load({required bool reset}) async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final got = await widget.api.items(
        scope: widget.scope,
        id: widget.id,
        unreadOnly: _unreadOnly,
        batch: _batch,
        offset: reset || _items.isEmpty ? 0 : _items.last.id,
      );
      if (!mounted) return;
      setState(() {
        _items = reset ? got : [..._items, ...got];
        _more = got.length >= _batch;
      });
      widget.cache.putList(_key, _items);
      await widget.cache.save();
    } on NewsException catch (e) {
      if (mounted) {
        setState(() => _error = _items.isEmpty ? e.message : '${e.message}\nAngezeigt wird der zuletzt geladene Stand.');
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  /// Anzahl der geladenen Artikel; „+“ heißt: es gibt mehr.
  String get _countText {
    if (_loading && _items.isEmpty) return 'Lade …';
    if (_items.isEmpty) return _unreadOnly ? 'Nichts Ungelesenes' : 'Leer';
    final n = '${_items.length}${_more ? '+' : ''}';
    return _unreadOnly ? '$n ungelesen' : '$n Artikel';
  }

  Future<void> _markAll() async {
    if (!await _confirmMarkAll(context, widget.title) || !mounted) return;
    final newest = widget.cache.newestItemId;
    if (newest <= 0) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Es gibt noch keine Artikel.')));
      return;
    }
    try {
      await widget.api.markAllRead(widget.scope, widget.id, newest);
      if (!mounted) return;
      setState(() => _items = _unreadOnly ? [] : [for (final i in _items) i.copyWith(unread: false)]);
      widget.cache.putList(_key, _items);
      await widget.cache.save();
    } on NewsException catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.message)));
    }
  }

  Future<void> _toggleStar(NewsItem i) async {
    final next = i.copyWith(starred: !i.starred);
    _replace(next);
    try {
      await widget.api.setStarred(i.id, next.starred);
    } on NewsException catch (e) {
      _replace(i);
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.message)));
    }
  }

  void _replace(NewsItem n) {
    setState(() => _items = [for (final i in _items) i.id == n.id ? n : i]);
    widget.cache.updateItem(n);
  }

  Future<void> _openItem(NewsItem i) async {
    final r = await Navigator.of(context).push<NewsItem>(
      MaterialPageRoute(
        builder: (_) => NewsArticlePage(api: widget.api, item: i, feedName: widget.feedNames[i.feedId] ?? '', docs: widget.docs),
      ),
    );
    if (r != null && mounted) {
      _replace(r);
      // In der Ungelesen-Ansicht verschwindet, was gelesen ist.
      if (_unreadOnly && !r.unread) setState(() => _items = _items.where((i) => i.id != r.id).toList());
      await widget.cache.save();
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(widget.title, maxLines: 1, overflow: TextOverflow.ellipsis),
            Text(_countText, key: const Key('news-list-count'), style: Theme.of(context).textTheme.bodySmall),
          ],
        ),
        actions: [
          if (widget.scope != NewsScope.starred)
            IconButton(
              key: const Key('news-list-markall'),
              tooltip: 'Alle als gelesen markieren',
              icon: const Icon(Icons.done_all),
              onPressed: _markAll,
            ),
          if (widget.scope != NewsScope.starred)
            IconButton(
              key: const Key('news-toggle-read'),
              tooltip: _showRead ? 'Nur Ungelesene zeigen' : 'Auch Gelesene zeigen',
              icon: Icon(_showRead ? Icons.mark_email_unread_outlined : Icons.drafts_outlined),
              onPressed: () {
                setState(() {
                  _showRead = !_showRead;
                  _items = [...?widget.cache.lists[_key]?.items];
                  _more = false;
                });
                _load(reset: true);
              },
            ),
        ],
        bottom: _loading ? const PreferredSize(preferredSize: Size.fromHeight(2), child: LinearProgressIndicator()) : null,
      ),
      body: RefreshIndicator(
        onRefresh: () => _load(reset: true),
        child: ListView(
          children: [
            if (_error != null)
              Container(
                key: const Key('news-list-error'),
                color: Theme.of(context).colorScheme.errorContainer,
                padding: const EdgeInsets.all(12),
                child: Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.onErrorContainer)),
              ),
            if (!_loading && _items.isEmpty && _error == null)
              const Padding(
                padding: EdgeInsets.all(32),
                child: Center(child: Text('Nichts Ungelesenes. Oben rechts kannst du Gelesenes einblenden.')),
              ),
            for (final i in _items)
              ListTile(
                key: Key('news-item-${i.id}'),
                leading: i.previewImage.isEmpty ? null : NewsThumb(key: Key('news-thumb-${i.id}'), url: i.previewImage, size: 72),
                title: Text(
                  i.title.isEmpty ? '(ohne Titel)' : i.title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontWeight: i.unread ? FontWeight.bold : FontWeight.normal),
                ),
                subtitle: Text(
                  [
                    [widget.feedNames[i.feedId] ?? '', newsDate(i.published)].where((e) => e.isNotEmpty).join(' · '),
                    NewsHtml.snippet(i.body),
                  ].where((e) => e.isNotEmpty).join('\n'),
                  maxLines: 3,
                  overflow: TextOverflow.ellipsis,
                ),
                isThreeLine: true,
                trailing: IconButton(
                  key: Key('news-star-${i.id}'),
                  tooltip: i.starred ? 'Stern entfernen' : 'Mit Stern markieren',
                  icon: Icon(i.starred ? Icons.star : Icons.star_border),
                  onPressed: () => _toggleStar(i),
                ),
                onTap: () => _openItem(i),
              ),
            if (_more)
              Padding(
                padding: const EdgeInsets.all(8),
                child: Center(
                  child: TextButton(
                    key: const Key('news-more'),
                    onPressed: _loading ? null : () => _load(reset: false),
                    child: const Text('Mehr laden'),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// Vorschau eines Artikels. Der Sprung in den Browser passiert nur auf Knopfdruck.
class NewsArticlePage extends StatefulWidget {
  const NewsArticlePage({super.key, required this.api, required this.item, required this.feedName, this.docs});
  final NewsApi api;

  /// Ziel für „In Dokument“ (Tests: eigene Ablage).
  final NewsDocSink? docs;
  final NewsItem item;
  final String feedName;

  @override
  State<NewsArticlePage> createState() => _NewsArticlePageState();
}

class _NewsArticlePageState extends State<NewsArticlePage> {
  late NewsItem _item = widget.item;
  late final List<NewsBlock> _blocks = NewsHtml.blocks(widget.item.body);
  late final NewsDocSink _docs = widget.docs ?? AblageDocSink();

  /// Zuletzt markierter Text im Artikel (leer = nichts markiert).
  String _selected = '';

  @override
  void initState() {
    super.initState();
    if (_item.unread) _setRead(true);
  }

  void _msg(String t) {
    if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(t)));
  }

  Future<void> _setRead(bool read) async {
    final before = _item;
    setState(() => _item = _item.copyWith(unread: !read));
    try {
      await widget.api.setRead(_item.id, read);
    } on NewsException catch (e) {
      // Lokal bleibt der neue Stand; der Server weiß es noch nicht.
      _msg('Gelesen-Status nicht gesendet: ${e.message}');
      if (!read) setState(() => _item = before);
    }
  }

  Future<void> _toggleStar() async {
    final before = _item;
    setState(() => _item = _item.copyWith(starred: !_item.starred));
    try {
      await widget.api.setStarred(_item.id, _item.starred);
    } on NewsException catch (e) {
      setState(() => _item = before);
      _msg(e.message);
    }
  }

  Future<void> _browser() async {
    final u = Uri.tryParse(_item.url);
    if (u == null || !(u.scheme == 'https' || u.scheme == 'http')) {
      _msg('Dieser Artikel hat keine Webadresse.');
      return;
    }
    if (!await newsOpenLink(context, u)) _msg('Der Browser konnte nicht geöffnet werden.');
  }

  String get _source {
    final f = widget.feedName.isEmpty ? '' : '${widget.feedName}, ';
    return 'Quelle: $f${_item.title.isEmpty ? '' : '„${_item.title}“, '}${_item.url}'.replaceAll(RegExp(r', $'), '');
  }

  /// Markierten Text (sonst den ganzen Artikel) in ein vorhandenes oder neues Dokument übernehmen.
  Future<void> _toDocument([String? selected]) async {
    final sel = (selected ?? _selected).trim();
    final whole = sel.isEmpty;
    final text = whole ? _blocks.where((b) => !b.image).map((b) => b.value).join('\n\n') : sel;
    if (text.trim().isEmpty) {
      _msg('Dieser Artikel enthält keinen Text zum Übernehmen.');
      return;
    }
    final delta = newsDelta(text, heading: whole ? _item.title : null, source: _source);
    final List<({String id, String label})> docs;
    try {
      docs = await _docs.listDocs();
    } on Object catch (e) {
      _msg('Ablage nicht erreichbar: $e');
      return;
    }
    if (!mounted) return;
    final pick = await showDialog<String>(useRootNavigator: false, 
      context: context,
      builder: (c) => SimpleDialog(
        title: Text(whole ? 'Ganzen Artikel übernehmen in' : 'Markierten Text übernehmen in'),
        children: [
          SimpleDialogOption(
            key: const Key('news-doc-new'),
            onPressed: () => Navigator.of(c).pop(''),
            child: const Text('Neues Dokument …', style: TextStyle(fontWeight: FontWeight.bold)),
          ),
          for (var i = 0; i < docs.length; i++)
            SimpleDialogOption(
              key: Key('news-doc-$i'),
              onPressed: () => Navigator.of(c).pop(docs[i].id),
              child: Text(docs[i].label),
            ),
        ],
      ),
    );
    if (pick == null || !mounted) return;
    try {
      final String id;
      var shown = docs.where((d) => d.id == pick).firstOrNull?.label ?? '';
      if (pick.isEmpty) {
        final base = _item.title.trim().replaceAll(RegExp(r'[\\/:*?"<>|]'), ' ').replaceAll(RegExp(r'\s+'), ' ').trim();
        final name = await showDialog<String>(useRootNavigator: false, 
          context: context,
          builder: (_) => _NameDialog(
            title: 'Name des Dokuments',
            label: 'Name',
            initial: base.length > 60 ? base.substring(0, 60).trim() : base,
          ),
        );
        if (name == null || !mounted) return;
        id = await _docs.create(name, delta);
        shown = 'News/$name';
      } else {
        id = pick;
        await _docs.append(id, delta);
      }
      if (!mounted) return;
      final navigator = Navigator.of(context);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(persist: false, 
          content: Text('${whole ? 'Artikel' : 'Text'} übernommen: $shown'),
          action: SnackBarAction(label: 'Öffnen', onPressed: () => _docs.open(navigator.context, id)),
        ),
      );
    } on NewsException catch (e) {
      _msg(e.message);
    } catch (e) {
      _msg('Konnte nicht übernommen werden: $e');
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final meta = [widget.feedName, _item.author, newsDate(_item.published)].where((e) => e.isNotEmpty).join(' · ');
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) Navigator.of(context).pop(_item);
      },
      child: Scaffold(
        appBar: AppBar(
          title: Text(widget.feedName.isEmpty ? 'Artikel' : widget.feedName, maxLines: 1, overflow: TextOverflow.ellipsis),
          actions: [ScrollActions(children: [
            IconButton(
              key: const Key('news-article-to-doc'),
              tooltip: 'In Dokument übernehmen (Markiertes, sonst den ganzen Artikel)',
              icon: const Icon(Icons.note_add_outlined),
              onPressed: () => _toDocument(),
            ),
            IconButton(
              key: const Key('news-article-star'),
              tooltip: _item.starred ? 'Stern entfernen' : 'Mit Stern markieren',
              icon: Icon(_item.starred ? Icons.star : Icons.star_border),
              onPressed: _toggleStar,
            ),
            IconButton(
              key: const Key('news-article-unread'),
              tooltip: _item.unread ? 'Als gelesen markieren' : 'Als ungelesen markieren',
              icon: Icon(_item.unread ? Icons.drafts_outlined : Icons.mark_email_unread_outlined),
              onPressed: () => _setRead(_item.unread),
            ),
          ])],
        ),
        body: SelectionArea(
          onSelectionChanged: (c) => _selected = c?.plainText ?? '',
          contextMenuBuilder: (ctx, state) {
            final items = [...state.contextMenuButtonItems];
            if (_selected.trim().isNotEmpty) {
              final text = _selected;
              items.insert(
                0,
                ContextMenuButtonItem(
                  label: 'In Dokument',
                  onPressed: () {
                    state.hideToolbar();
                    _toDocument(text);
                  },
                ),
              );
            }
            return federToolbar(ctx, items, state.contextMenuAnchors);
          },
          child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Text(_item.title.isEmpty ? '(ohne Titel)' : _item.title, style: t.titleLarge),
            if (meta.isNotEmpty) ...[
              const SizedBox(height: 4),
              Text(meta, style: t.bodySmall),
            ],
            const SizedBox(height: 12),
            if (_blocks.isEmpty)
              const Text('Dieser Artikel enthält im Feed keinen Text. Öffne ihn im Browser.')
            else
              for (final b in _blocks)
                Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: b.image
                      ? Image.network(
                          b.value,
                          errorBuilder: (_, _, _) => const SizedBox.shrink(),
                          loadingBuilder: (c, w, p) => p == null ? w : const SizedBox(height: 40, child: Center(child: CircularProgressIndicator())),
                        )
                      : Text(b.value, style: t.bodyLarge),
                ),
            const SizedBox(height: 8),
            FilledButton.icon(
              key: const Key('news-open-browser'),
              onPressed: _browser,
              icon: const Icon(Icons.open_in_browser),
              label: const Text('Im Browser öffnen'),
            ),
            const SizedBox(height: 24),
          ],
          ),
        ),
      ),
    );
  }
}
