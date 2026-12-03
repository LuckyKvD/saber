
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/data/kino/kino_library.dart';
import 'package:saber/pages/kino/kino_detail_page.dart';
import 'package:saber/pages/kino/kino_player_page.dart';

/// Feder-Kino: Plakatwand der Filme und Serien aus dem gewählten Ordner dieses Geräts.
class KinoPage extends StatefulWidget {
  const KinoPage({super.key});

  @override
  State<KinoPage> createState() => _KinoPageState();
}

class _KinoPageState extends State<KinoPage> {
  final lib = KinoLibrary.instance;
  var _sort = KinoSort.title;
  var _onlyUnseen = false;
  var _onlyFav = false;
  var _query = '';
  var _searching = false;

  @override
  void initState() {
    super.initState();
    lib.addListener(_changed);
    () async {
      await lib.load();
      if (lib.rootUri != null) {
        await lib.rescan();
        await lib.fetchMeta();
      }
    }();
  }

  @override
  void dispose() {
    lib.removeListener(_changed);
    super.dispose();
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  void _snack(String t) => ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(t)));

  Future<void> _pick() async {
    try {
      await lib.pickRoot();
      await lib.fetchMeta();
    } on PlatformException catch (e) {
      _snack('Ordner nicht wählbar: ${e.message}');
    }
  }

  Future<void> _askKey() async {
    final c = TextEditingController(text: lib.tmdbKey);
    final v = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('TMDB-Schlüssel'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text('Kostenlos auf themoviedb.org (Einstellungen → API). Der Schlüssel bleibt nur auf diesem Gerät.'),
            const SizedBox(height: 8),
            TextField(key: const Key('kino-key'), controller: c, autofocus: true, decoration: const InputDecoration(hintText: 'API-Schlüssel oder Zugriffstoken')),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Abbrechen')),
          TextButton(onPressed: () => Navigator.pop(ctx, c.text), child: const Text('Speichern')),
        ],
      ),
    );
    if (v == null) return;
    await lib.setKey(v);
    await lib.fetchMeta(retryMissing: true);
  }

  void _about() => showDialog<void>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: const Text('Feder-Kino'),
      content: const Text('Plakate und Beschreibungen stammen von TMDB.\nThis product uses the TMDB API but is not endorsed or certified by TMDB.\n\nDie Videos bleiben in deinem Ordner; nichts wird kopiert oder synchronisiert.'),
      actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('OK'))],
    ),
  );

  List<KinoEntry> _visible(bool series) {
    var l = [for (final e in lib.entries) if (e.isSeries == series) e];
    if (_onlyUnseen) l = [for (final e in l) if (!lib.isSeen(e)) e];
    if (_onlyFav) l = [for (final e in l) if (lib.favorites.contains(e.key)) e];
    final q = _query.trim().toLowerCase();
    if (q.isNotEmpty) l = [for (final e in l) if ((lib.meta[e.key]?.title ?? e.title).toLowerCase().contains(q) || e.title.toLowerCase().contains(q)) e];
    return lib.sorted(l, _sort);
  }

  static String _sortLabel(KinoSort s) => switch (s) {
    KinoSort.title => 'Titel A–Z',
    KinoSort.year => 'Jahr (neu zuerst)',
    KinoSort.added => 'Zuletzt hinzugefügt',
    KinoSort.rating => 'Bewertung',
    KinoSort.unseen => 'Ungesehen zuerst',
  };

  @override
  Widget build(BuildContext context) {
    final hasRoot = lib.rootUri != null;
    return DefaultTabController(
      length: 2,
      child: Scaffold(
        appBar: AppBar(
          title: _searching
              ? TextField(autofocus: true, decoration: const InputDecoration(hintText: 'Titel suchen', border: InputBorder.none), onChanged: (v) => setState(() => _query = v))
              : const Text('Kino'),
          actions: [
            IconButton(tooltip: 'Suchen', icon: Icon(_searching ? Icons.close : Icons.search), onPressed: () => setState(() {
              _searching = !_searching;
              if (!_searching) _query = '';
            })),
            PopupMenuButton<KinoSort>(
              tooltip: 'Sortieren',
              icon: const Icon(Icons.sort),
              initialValue: _sort,
              onSelected: (s) => setState(() => _sort = s),
              itemBuilder: (_) => [for (final s in KinoSort.values) PopupMenuItem(value: s, child: Text(_sortLabel(s)))],
            ),
            PopupMenuButton<String>(
              onSelected: (v) {
                switch (v) {
                  case 'unseen':
                    setState(() => _onlyUnseen = !_onlyUnseen);
                  case 'fav':
                    setState(() => _onlyFav = !_onlyFav);
                  case 'folder':
                    _pick();
                  case 'rescan':
                    lib.rescan().then((_) => lib.fetchMeta());
                  case 'meta':
                    lib.fetchMeta(retryMissing: true);
                  case 'key':
                    _askKey();
                  case 'about':
                    _about();
                }
              },
              itemBuilder: (_) => [
                CheckedPopupMenuItem(value: 'unseen', checked: _onlyUnseen, child: const Text('Nur ungesehene')),
                CheckedPopupMenuItem(value: 'fav', checked: _onlyFav, child: const Text('Nur Favoriten')),
                const PopupMenuDivider(),
                const PopupMenuItem(value: 'folder', child: Text('Ordner wählen …')),
                const PopupMenuItem(value: 'rescan', child: Text('Neu einlesen')),
                const PopupMenuItem(value: 'meta', child: Text('Metadaten laden (auch Fehlschläge)')),
                const PopupMenuItem(value: 'key', child: Text('TMDB-Schlüssel …')),
                const PopupMenuItem(value: 'about', child: Text('Über / TMDB')),
              ],
            ),
          ],
          bottom: const TabBar(tabs: [Tab(text: 'Filme'), Tab(text: 'Serien')]),
        ),
        body: !lib.loaded
            ? const Center(child: CircularProgressIndicator())
            : !hasRoot
            ? _empty()
            : Column(
                children: [
                  if (lib.scanning || lib.fetching || lib.error != null || lib.tmdbKey.isEmpty) _banner(),
                  _resume(),
                  Expanded(child: TabBarView(children: [_grid(false), _grid(true)])),
                ],
              ),
      ),
    );
  }

  Widget _empty() => Center(
    child: Padding(
      padding: const EdgeInsets.all(24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(Icons.movie_outlined, size: 56),
          const SizedBox(height: 12),
          const Text('Wähle den Ordner mit deinen Filmen und Serien (z. B. Medien/Kino auf der SD-Karte). Die Videos bleiben dort; es wird nichts kopiert.', textAlign: TextAlign.center),
          const SizedBox(height: 16),
          FilledButton.icon(key: const Key('kino-pick'), onPressed: _pick, icon: const Icon(Icons.folder_open), label: const Text('Ordner wählen')),
        ],
      ),
    ),
  );

  Widget _banner() {
    final String text;
    if (lib.scanning) {
      text = lib.status ?? 'Lese Ordner …';
    } else if (lib.fetching) {
      text = 'Lade Plakate und Beschreibungen … ${lib.fetchDone}/${lib.fetchTotal}';
    } else if (lib.error != null) {
      text = lib.error!;
    } else {
      text = 'Für Plakate und Beschreibungen fehlt der TMDB-Schlüssel (Menü ⋮).';
    }
    return Material(
      color: Theme.of(context).colorScheme.secondaryContainer,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        child: Row(
          children: [
            Expanded(child: Text(text, style: const TextStyle(fontSize: 12))),
            if (!lib.scanning && !lib.fetching && lib.tmdbKey.isEmpty) TextButton(onPressed: _askKey, child: const Text('Schlüssel')),
          ],
        ),
      ),
    );
  }

  Widget _resume() {
    final f = lib.resumeFile;
    if (f == null) return const SizedBox.shrink();
    final pr = lib.progressOf(f);
    final entry = [for (final e in lib.entries) if (e.files.any((x) => x.rel == f.rel)) e].firstOrNull;
    final title = lib.meta[entry?.key]?.title ?? f.name.title;
    return ListTile(
      key: const Key('kino-resume'),
      dense: true,
      leading: const Icon(Icons.play_circle_outline),
      title: Text('Weiterschauen: $title', maxLines: 1, overflow: TextOverflow.ellipsis),
      subtitle: Text(f.name.kind.name == 'episode' ? 'S${(f.name.season ?? 0).toString().padLeft(2, '0')}E${(f.name.episode ?? 0).toString().padLeft(2, '0')} ab ${KinoPlayerPage.clock(Duration(milliseconds: pr.posMs))}' : 'ab ${KinoPlayerPage.clock(Duration(milliseconds: pr.posMs))}'),
      onTap: () => Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => KinoPlayerPage(file: f, title: title, queue: entry != null && entry.isSeries ? [for (final l in entry.seasons.values) ...l] : const [], overview: lib.meta[entry?.key]?.overview ?? ''),
        ),
      ),
    );
  }

  Widget _grid(bool series) {
    final l = _visible(series);
    if (l.isEmpty) {
      return Center(child: Text(lib.files.isEmpty ? 'Keine Videos im Ordner gefunden.' : 'Nichts gefunden.'));
    }
    return GridView.builder(
      key: Key(series ? 'kino-grid-serien' : 'kino-grid-filme'),
      padding: const EdgeInsets.all(8),
      gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(maxCrossAxisExtent: 150, childAspectRatio: 0.52, crossAxisSpacing: 8, mainAxisSpacing: 8),
      itemCount: l.length,
      itemBuilder: (_, i) => _tile(l[i]),
    );
  }

  Widget _tile(KinoEntry e) {
    final m = lib.meta[e.key];
    final cs = Theme.of(context).colorScheme;
    final poster = m == null ? null : lib.posterFile(m);
    final seen = lib.isSeen(e);
    final title = m?.title ?? e.title;
    return InkWell(
      key: Key('kino-tile-${e.key}'),
      borderRadius: BorderRadius.circular(8),
      onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => KinoDetailPage(entryKey: e.key))),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(
            child: ClipRRect(
              borderRadius: BorderRadius.circular(8),
              child: Stack(
                fit: StackFit.expand,
                children: [
                  if (poster != null)
                    Image.file(poster, fit: BoxFit.cover, cacheWidth: 300)
                  else
                    ColoredBox(color: cs.surfaceContainerHighest, child: Center(child: Padding(padding: const EdgeInsets.all(8), child: Text(title, textAlign: TextAlign.center, maxLines: 5, overflow: TextOverflow.ellipsis)))),
                  if (seen) const Positioned(right: 4, top: 4, child: Icon(Icons.check_circle, color: Colors.greenAccent, shadows: [Shadow(blurRadius: 4)])),
                  if (lib.favorites.contains(e.key)) const Positioned(left: 4, top: 4, child: Icon(Icons.favorite, color: Colors.redAccent, size: 20, shadows: [Shadow(blurRadius: 4)])),
                  if (lib.notFound.contains(e.key)) const Positioned(left: 4, bottom: 4, child: Icon(Icons.help_outline, color: Colors.amber, size: 20)),
                ],
              ),
            ),
          ),
          const SizedBox(height: 4),
          Text(title, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
          Text('${m?.year ?? e.year ?? ''}', style: TextStyle(fontSize: 11, color: cs.onSurfaceVariant)),
        ],
      ),
    );
  }
}
