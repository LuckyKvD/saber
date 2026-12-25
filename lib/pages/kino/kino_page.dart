
import 'package:saber/components/app_shelf.dart';
import 'package:saber/components/theming/feder_context_menu.dart';
import 'package:saber/components/scroll_actions.dart';
import 'package:saber/pages/kino/mediathek_page.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/components/launcher/media_popup.dart';
import 'package:saber/data/kino/kino_library.dart';
import 'package:saber/data/prefs.dart';
import 'package:saber/pages/kino/kino_menu.dart';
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
  String? _genre;
  String? _country;
  var _query = '';
  var _searching = false;

  @override
  void initState() {
    super.initState();
    MediaPopup.hide();
    lib.addListener(_changed);
    () async {
      await lib.load();
      if (lib.rootUri != null) {
        await lib.rescan();
        await lib.fetchMeta();
        await lib.makeFrames();
        await lib.flushTrakt();
      }
    }();
  }

  @override
  void dispose() {
    lib.removeListener(_changed);
    MediaPopup.unhide();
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
      await lib.makeFrames();
    } on PlatformException catch (e) {
      _snack('Ordner nicht wählbar: ${e.message}');
    }
  }

  Future<void> _askKey() async {
    final c = TextEditingController(text: lib.tmdbKey);
    final v = await showDialog<String>(useRootNavigator: false, 
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('TMDB-Schlüssel'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text('Kostenlos auf themoviedb.org (Einstellungen → API). Der Schlüssel bleibt nur auf diesem Gerät.'),
            const SizedBox(height: 8),
            TextField(contextMenuBuilder: federContextMenu, key: const Key('kino-key'), controller: c, autofocus: true, decoration: const InputDecoration(hintText: 'API-Schlüssel oder Zugriffstoken')),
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
    await lib.makeFrames();
  }

  Future<void> _traktDialog() => showDialog<void>(useRootNavigator: false, context: context, builder: (_) => const TraktDialog());

  void _about() => showDialog<void>(useRootNavigator: false, 
    context: context,
    builder: (ctx) => AlertDialog(
      title: const Text('Feder-Kino'),
      content: const Text('Plakate und Beschreibungen stammen von TMDB.\nThis product uses the TMDB API but is not endorsed or certified by TMDB.\n\nDie Videos bleiben in deinem Ordner; nichts wird kopiert oder synchronisiert.'),
      actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('OK'))],
    ),
  );

  List<KinoEntry> _visible(String cat) {
    var l = lib.inCategory(cat);
    if (_onlyUnseen) l = [for (final e in l) if (!lib.isSeen(e)) e];
    if (_onlyFav) l = [for (final e in l) if (lib.favorites.contains(e.key)) e];
    if (_country != null) l = [for (final e in l) if (_country == KinoLibrary.noCountry ? lib.countriesOf(e).isEmpty : lib.countriesOf(e).contains(_country)) e];
    if (_genre != null) l = [for (final e in l) if (_genre == KinoLibrary.noGenre ? lib.genresOf(e).isEmpty : lib.genresOf(e).contains(_genre)) e];
    final q = _query.trim().toLowerCase();
    if (q.isNotEmpty) l = [for (final e in l) if (lib.titleOf(e).toLowerCase().contains(q) || e.title.toLowerCase().contains(q)) e];
    return lib.sorted(l, _sort);
  }

  static String _sortLabel(KinoSort s) => switch (s) {
    KinoSort.title => 'Titel A–Z',
    KinoSort.year => 'Jahr (neu zuerst)',
    KinoSort.added => 'Zuletzt hinzugefügt',
    KinoSort.rating => 'TMDB-Bewertung',
    KinoSort.myRating => 'Meine Bewertung',
    KinoSort.genre => 'Nach Genre (gruppiert)',
    KinoSort.country => 'Nach Land (gruppiert)',
    KinoSort.unseen => 'Ungesehen zuerst',
  };

  @override
  Widget build(BuildContext context) {
    final hasRoot = lib.rootUri != null;
    return DefaultTabController(
      length: 3,
      child: Scaffold(
        appBar: AppBar(
          title: _searching
              ? TextField(contextMenuBuilder: federContextMenu, autofocus: true, decoration: const InputDecoration(hintText: 'Titel suchen', border: InputBorder.none), onChanged: (v) => setState(() => _query = v))
              : const Text('Kino'),
          actions: [ScrollActions(children: [
            if (stows.kinoMediathekOn.value || stows.kinoLiveOn.value)
              IconButton(
                key: const Key('kino-mediathek-btn'),
                tooltip: stows.kinoMediathekOn.value && stows.kinoLiveOn.value ? 'Mediathek und Live-TV' : (stows.kinoLiveOn.value ? 'Live-TV' : 'Mediathek (ARD, ZDF, Arte …)'),
                icon: const Icon(Icons.live_tv_outlined),
                onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => MediathekPage(showMediathek: stows.kinoMediathekOn.value, showLive: stows.kinoLiveOn.value))),
              ),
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
                  case 'genre':
                    _pickGenre();
                  case 'country':
                    _pickCountry();
                  case 'folder':
                    _pick();
                  case 'rescan':
                    lib.rescan().then((_) => lib.fetchMeta()).then((_) => lib.makeFrames());
                  case 'meta':
                    lib.fetchMeta(retryMissing: true);
                  case 'key':
                    _askKey();
                  case 'trakt':
                    _traktDialog();
                  case 'about':
                    _about();
                }
              },
              itemBuilder: (_) => [
                CheckedPopupMenuItem(value: 'unseen', checked: _onlyUnseen, child: const Text('Nur ungesehene')),
                CheckedPopupMenuItem(value: 'fav', checked: _onlyFav, child: const Text('Nur Favoriten')),
                PopupMenuItem(value: 'genre', child: Text(_genre == null ? 'Genre wählen …' : 'Genre: $_genre …')),
                PopupMenuItem(value: 'country', child: Text(_country == null ? 'Land wählen …' : 'Land: $_country …')),
                const PopupMenuDivider(),
                const PopupMenuItem(value: 'folder', child: Text('Ordner wählen …')),
                const PopupMenuItem(value: 'rescan', child: Text('Neu einlesen')),
                const PopupMenuItem(value: 'meta', child: Text('Metadaten laden (auch Fehlschläge)')),
                const PopupMenuItem(value: 'key', child: Text('TMDB-Schlüssel …')),
                const PopupMenuItem(value: 'trakt', child: Text('Trakt.tv verbinden …')),
                const PopupMenuItem(value: 'about', child: Text('Über / TMDB')),
              ],
            ),
          ])],
          bottom: const TabBar(tabs: [Tab(text: 'Filme'), Tab(text: 'Serien'), Tab(text: 'Eigene Filme')]),
        ),
        body: AppShelfLayout(kind: AppShelfKind.kino, child: !lib.loaded
            ? const Center(child: CircularProgressIndicator())
            : !hasRoot
            ? _empty()
            : Column(
                children: [
                  if (lib.scanning || lib.fetching || lib.error != null || lib.tmdbKey.isEmpty) _banner(),
                  _resume(),
                  Expanded(child: TabBarView(children: [_grid(KinoCat.film), _grid(KinoCat.serie), _grid(KinoCat.eigene)])),
                ],
              )),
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
    final title = entry == null ? f.name.title : lib.titleOf(entry);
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

  /// Genre-Filter: alle Genres der Einträge in allen Reitern, mit Anzahl.
  Future<void> _pickGenre() async {
    final counts = lib.genreCounts(lib.entries);
    final none = lib.entries.where((e) => lib.genresOf(e).isEmpty).length;
    final res = await showModalBottomSheet<String>(useRootNavigator: false, 
      context: context,
      isScrollControlled: true,
      builder: (ctx) => SafeArea(
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(ctx).height * 0.7),
          child: ListView(
            shrinkWrap: true,
            children: [
              ListTile(key: const Key('kino-genre-all'), title: const Text('Alle Genres'), selected: _genre == null, onTap: () => Navigator.pop(ctx, '')),
              for (final g in counts.entries) ListTile(key: Key('kino-genre-${g.key}'), title: Text(g.key), trailing: Text('${g.value}'), selected: _genre == g.key, onTap: () => Navigator.pop(ctx, g.key)),
              if (none > 0) ListTile(title: const Text(KinoLibrary.noGenre), trailing: Text('$none'), selected: _genre == KinoLibrary.noGenre, onTap: () => Navigator.pop(ctx, KinoLibrary.noGenre)),
            ],
          ),
        ),
      ),
    );
    if (res == null) return;
    setState(() => _genre = res.isEmpty ? null : res);
  }

  Future<void> _pickCountry() async {
    final counts = lib.countryCounts(lib.entries);
    final none = lib.entries.where((e) => lib.countriesOf(e).isEmpty).length;
    final res = await showModalBottomSheet<String>(useRootNavigator: false, 
      context: context,
      isScrollControlled: true,
      builder: (ctx) => SafeArea(
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(ctx).height * 0.7),
          child: ListView(
            shrinkWrap: true,
            children: [
              ListTile(key: const Key('kino-country-all'), title: const Text('Alle Länder'), selected: _country == null, onTap: () => Navigator.pop(ctx, '')),
              for (final g in counts.entries) ListTile(key: Key('kino-country-${g.key}'), title: Text(g.key), trailing: Text('${g.value}'), selected: _country == g.key, onTap: () => Navigator.pop(ctx, g.key)),
              if (none > 0) ListTile(title: const Text(KinoLibrary.noCountry), trailing: Text('$none'), selected: _country == KinoLibrary.noCountry, onTap: () => Navigator.pop(ctx, KinoLibrary.noCountry)),
            ],
          ),
        ),
      ),
    );
    if (res == null) return;
    setState(() => _country = res.isEmpty ? null : res);
  }

  Widget _grid(String cat) {
    final l = _visible(cat);
    if (l.isEmpty) {
      return Center(child: Padding(padding: const EdgeInsets.all(24), child: Text(lib.files.isEmpty ? 'Keine Videos im Ordner gefunden.' : cat == KinoCat.eigene ? 'Hierher kommen Videos, die nicht „Name (Jahr)“ heißen. Per langem Druck lässt sich jeder Eintrag in einen anderen Reiter verschieben.' : 'Nichts gefunden.', textAlign: TextAlign.center)));
    }
    const delegate = SliverGridDelegateWithMaxCrossAxisExtent(maxCrossAxisExtent: 150, childAspectRatio: 0.52, crossAxisSpacing: 8, mainAxisSpacing: 8);
    if (_sort == KinoSort.genre || _sort == KinoSort.country) {
      // Gruppen nach dem ersten Genre bzw. Land; die Liste ist schon danach sortiert.
      final groups = <String, List<KinoEntry>>{};
      for (final e in l) {
        groups.putIfAbsent(_sort == KinoSort.country ? lib.mainCountry(e) : lib.mainGenre(e), () => []).add(e);
      }
      return CustomScrollView(
        key: Key('kino-grid-$cat'),
        slivers: [
          for (final g in groups.entries) ...[
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(12, 12, 12, 2),
                child: Text('${g.key} (${g.value.length})', key: Key('kino-group-${g.key}'), style: Theme.of(context).textTheme.titleSmall),
              ),
            ),
            SliverPadding(
              padding: const EdgeInsets.all(8),
              sliver: SliverGrid(
                gridDelegate: delegate,
                delegate: SliverChildBuilderDelegate((_, i) => _tile(g.value[i]), childCount: g.value.length),
              ),
            ),
          ],
        ],
      );
    }
    return GridView.builder(
      key: Key('kino-grid-$cat'),
      padding: const EdgeInsets.all(8),
      gridDelegate: delegate,
      itemCount: l.length,
      itemBuilder: (_, i) => _tile(l[i]),
    );
  }

  Widget _ratingBadge(String text, Color color, Key key) => DecoratedBox(
    decoration: BoxDecoration(color: Colors.black.withValues(alpha: 0.7), borderRadius: BorderRadius.circular(4)),
    child: Padding(padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1), child: Text(text, key: key, style: TextStyle(color: color, fontSize: 11))),
  );

  Widget _tile(KinoEntry e) {
    final m = lib.meta[e.key];
    final cs = Theme.of(context).colorScheme;
    final poster = lib.posterOf(e);
    final seen = lib.isSeen(e);
    final title = lib.titleOf(e);
    return InkWell(
      key: Key('kino-tile-${e.key}'),
      borderRadius: BorderRadius.circular(8),
      onLongPress: () => showKinoEntryMenu(context, e),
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
                  if (lib.progressFraction(e) != null)
                    Positioned(
                      left: 0,
                      right: 0,
                      bottom: 0,
                      child: ColoredBox(color: Colors.black54, child: LinearProgressIndicator(key: Key('kino-progress-${e.key}'), value: lib.progressFraction(e), minHeight: 6)),
                    ),
                  if ((lib.myRating[e.key] ?? 0) > 0 || (lib.meta[e.key]?.rating ?? 0) > 0)
                    Positioned(
                      left: 4,
                      right: 4,
                      bottom: lib.progressFraction(e) != null ? 10 : 4,
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          if ((lib.meta[e.key]?.rating ?? 0) > 0) _ratingBadge('TMDB ${lib.meta[e.key]!.rating.toStringAsFixed(1).replaceAll('.', ',')}', Colors.white, Key('kino-tmdb-${e.key}')) else const SizedBox.shrink(),
                          if ((lib.myRating[e.key] ?? 0) > 0) _ratingBadge('★ ${KinoStars.label(lib.myRating[e.key]!)}', Colors.amber, Key('kino-rating-${e.key}')),
                        ],
                      ),
                    ),
                  if (lib.favorites.contains(e.key)) const Positioned(left: 4, top: 4, child: Icon(Icons.favorite, color: Colors.redAccent, size: 20, shadows: [Shadow(blurRadius: 4)])),
                  if (lib.notFound.contains(e.key) && lib.category(e) != KinoCat.eigene) const Positioned(left: 4, bottom: 4, child: Icon(Icons.help_outline, color: Colors.amber, size: 20)),
                ],
              ),
            ),
          ),
          const SizedBox(height: 4),
          Text(title, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
          Text('${m?.year ?? e.year ?? ''}', style: TextStyle(fontSize: 11, color: cs.onSurfaceVariant)),
          if (lib.progressLabel(e) != null) FittedBox(fit: BoxFit.scaleDown, alignment: Alignment.centerLeft, child: Text(lib.progressLabel(e)!, key: Key('kino-progress-label-${e.key}'), style: TextStyle(fontSize: 11, color: cs.primary))),
        ],
      ),
    );
  }
}
