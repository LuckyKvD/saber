import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:saber/data/news/news_cache.dart';
import 'package:saber/data/news/news_html.dart';
import 'package:saber/data/news/nextcloud_news.dart';
import 'package:url_launcher/url_launcher.dart';

/// Öffnet eine Adresse im Standardbrowser (in Tests austauschbar).
Future<bool> Function(Uri url) newsOpenUrl = (u) => launchUrl(u, mode: LaunchMode.externalApplication);

String _two(int n) => n.toString().padLeft(2, '0');

String newsDate(DateTime? d) =>
    d == null ? '' : '${_two(d.day)}.${_two(d.month)}.${d.year} ${_two(d.hour)}:${_two(d.minute)}';

/// Nachrichten aus der Nextcloud-News-App: Ordner und Feeds des Servers,
/// Artikel mit Vorschau, Feeds anlegen und löschen.
class NewsPage extends StatefulWidget {
  const NewsPage({super.key, this.api, this.store});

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
      final r = await Future.wait([_api.folders(), _api.feeds()]);
      _cache.putStructure(r[0] as List<NewsFolder>, r[1] as List<NewsFeed>);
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
    final ok = await showDialog<bool>(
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
      subtitle: f.error.isEmpty ? null : Text(f.error, maxLines: 1, overflow: TextOverflow.ellipsis),
      onTap: () => _open(f.title, NewsScope.feed, f.id),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (f.unread > 0) Text('${f.unread}', style: const TextStyle(fontWeight: FontWeight.bold)),
          PopupMenuButton<String>(
            key: Key('news-feed-menu-${f.id}'),
            onSelected: (v) {
              if (v == 'delete') {
                _deleteFeed(f);
              } else if (v == 'site') {
                final u = Uri.tryParse(f.link.isEmpty ? f.url : f.link);
                if (u != null && (u.scheme == 'https' || u.scheme == 'http')) newsOpenUrl(u);
              }
            },
            itemBuilder: (_) => const [
              PopupMenuItem(value: 'site', child: Text('Webseite im Browser öffnen')),
              PopupMenuItem(value: 'delete', child: Text('Feed löschen …')),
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
        actions: [
          IconButton(key: const Key('news-refresh'), tooltip: 'Aktualisieren', icon: const Icon(Icons.refresh), onPressed: _loading ? null : _refresh),
          IconButton(
            key: const Key('news-add'),
            tooltip: 'Feed hinzufügen',
            icon: const Icon(Icons.add),
            onPressed: _cache.hasStructure && !_offline ? _addFeed : null,
          ),
        ],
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
                trailing: unreadOf(feeds) > 0 ? Text('${unreadOf(feeds)}', style: const TextStyle(fontWeight: FontWeight.bold)) : null,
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
                return ExpansionTile(
                  key: Key('news-folder-${fo.id}'),
                  leading: const Icon(Icons.folder_outlined),
                  title: Text(fo.name),
                  subtitle: Text('${inside.length} Feed${inside.length == 1 ? '' : 's'}'),
                  trailing: unread > 0 ? Text('$unread', style: const TextStyle(fontWeight: FontWeight.bold)) : null,
                  children: [
                    ListTile(
                      key: Key('news-folder-open-${fo.id}'),
                      dense: true,
                      leading: const Icon(Icons.article_outlined),
                      title: const Text('Ganzer Ordner'),
                      onTap: () => _open(fo.name, NewsScope.folder, fo.id),
                    ),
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
          TextField(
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
  });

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
        builder: (_) => NewsArticlePage(api: widget.api, item: i, feedName: widget.feedNames[i.feedId] ?? ''),
      ),
    );
    if (r != null && mounted) {
      _replace(r);
      await widget.cache.save();
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.title),
        actions: [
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
  const NewsArticlePage({super.key, required this.api, required this.item, required this.feedName});
  final NewsApi api;
  final NewsItem item;
  final String feedName;

  @override
  State<NewsArticlePage> createState() => _NewsArticlePageState();
}

class _NewsArticlePageState extends State<NewsArticlePage> {
  late NewsItem _item = widget.item;
  late final List<NewsBlock> _blocks = NewsHtml.blocks(widget.item.body);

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
    if (!await newsOpenUrl(u)) _msg('Der Browser konnte nicht geöffnet werden.');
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
          actions: [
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
          ],
        ),
        body: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            SelectableText(_item.title.isEmpty ? '(ohne Titel)' : _item.title, style: t.titleLarge),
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
                      : SelectableText(b.value, style: t.bodyLarge),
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
    );
  }
}
