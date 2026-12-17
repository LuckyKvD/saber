import 'package:saber/components/theming/feder_context_menu.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/components/launcher/media_popup.dart';
import 'package:saber/data/kino/kino_library.dart';
import 'package:saber/data/kino/tmdb.dart';
import 'package:saber/pages/kino/kino_menu.dart';
import 'package:saber/pages/kino/kino_player_page.dart';

/// Feder-Kino: Detailseite eines Films oder einer Serie.
class KinoDetailPage extends StatefulWidget {
  const KinoDetailPage({super.key, required this.entryKey});

  final String entryKey;

  @override
  State<KinoDetailPage> createState() => _KinoDetailPageState();
}

class _KinoDetailPageState extends State<KinoDetailPage> {
  final lib = KinoLibrary.instance;
  int? _season;

  @override
  void initState() {
    super.initState();
    MediaPopup.hide();
    lib.addListener(_changed);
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

  KinoEntry? get _entry => [for (final e in lib.entries) if (e.key == widget.entryKey) e].firstOrNull;

  Future<void> _play(KinoEntry e, KinoFile f, String title, String overview) {
    final queue = e.isSeries ? [for (final l in e.seasons.values) ...l] : const <KinoFile>[];
    return Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => KinoPlayerPage(file: f, title: title, queue: queue, overview: overview)));
  }

  Future<void> _otherHit(KinoEntry e) async {
    if (lib.tmdbKey.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Erst den TMDB-Schlüssel eintragen (Kino-Menü).')));
      return;
    }
    final c = TextEditingController(text: e.title);
    List<TmdbHit> hits = const [];
    String? err;
    final picked = await showDialog<TmdbHit>(useRootNavigator: false, 
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, set) => AlertDialog(
          title: const Text('Anderer Treffer'),
          content: SizedBox(
            width: 420,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(contextMenuBuilder: federContextMenu, 
                  controller: c,
                  autofocus: true,
                  decoration: InputDecoration(
                    hintText: 'Titel',
                    suffixIcon: IconButton(
                      icon: const Icon(Icons.search),
                      onPressed: () async {
                        try {
                          final r = await lib.search(c.text, tv: e.isSeries);
                          set(() {
                            hits = r;
                            err = null;
                          });
                        } on Object catch (x) {
                          set(() => err = '$x');
                        }
                      },
                    ),
                  ),
                ),
                if (err != null) Text(err!),
                Flexible(
                  child: ListView(
                    shrinkWrap: true,
                    children: [
                      for (final h in hits)
                        ListTile(
                          dense: true,
                          title: Text('${h.title}${h.year == null ? '' : ' (${h.year})'}'),
                          subtitle: Text(h.overview, maxLines: 2, overflow: TextOverflow.ellipsis),
                          onTap: () => Navigator.pop(ctx, h),
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Abbrechen'))],
        ),
      ),
    );
    if (picked != null) await lib.assign(e, picked);
  }

  @override
  Widget build(BuildContext context) {
    final e = _entry;
    if (e == null) return Scaffold(appBar: AppBar(), body: const Center(child: Text('Nicht mehr in der Bibliothek.')));
    final m = lib.meta[e.key];
    final cs = Theme.of(context).colorScheme;
    final title = lib.titleOf(e);
    final poster = lib.posterOf(e);
    final own = lib.category(e) == KinoCat.eigene;
    final fav = lib.favorites.contains(e.key);
    final seasons = e.seasons;
    final season = _season ?? (seasons.keys.isEmpty ? 0 : seasons.keys.first);
    final movieFile = e.isSeries ? null : e.files.first;
    final pr = movieFile == null ? null : lib.progressOf(movieFile);
    return Scaffold(
      appBar: AppBar(
        title: Text(title, maxLines: 1, overflow: TextOverflow.ellipsis),
        actions: [
          IconButton(key: const Key('kino-fav'), tooltip: fav ? 'Favorit entfernen' : 'Favorit', icon: Icon(fav ? Icons.favorite : Icons.favorite_border), onPressed: () => lib.toggleFavorite(e)),
          PopupMenuButton<String>(
            onSelected: (v) {
              switch (v) {
                case 'other':
                  _otherHit(e);
                case 'rename':
                  renameKinoEntry(context, e);
                case 'genres':
                  editKinoGenres(context, e);
                case 'move':
                  lib.setCategory(e, own ? (e.isSeries ? KinoCat.serie : KinoCat.film) : KinoCat.eigene);
                case 'seen':
                  lib.setWatched(e.files, watched: true);
                case 'unseen':
                  lib.setWatched(e.files, watched: false);
              }
            },
            itemBuilder: (_) => [
              if (!own) const PopupMenuItem(value: 'other', child: Text('Anderer TMDB-Treffer …')),
              const PopupMenuItem(value: 'rename', child: Text('Titel ändern …')),
              const PopupMenuItem(value: 'genres', child: Text('Genres ändern …')),
              PopupMenuItem(value: 'move', child: Text(own ? (e.isSeries ? 'Nach „Serien“ verschieben' : 'Nach „Filme“ verschieben') : 'Nach „Eigene Filme“ verschieben')),
              const PopupMenuItem(value: 'seen', child: Text('Als gesehen markieren')),
              const PopupMenuItem(value: 'unseen', child: Text('Als ungesehen markieren')),
            ],
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(
                width: 120,
                height: 180,
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(8),
                  child: poster != null ? Image.file(poster, fit: BoxFit.cover) : ColoredBox(color: cs.surfaceContainerHighest, child: const Icon(Icons.movie_outlined, size: 48)),
                ),
              ),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title, style: Theme.of(context).textTheme.titleLarge),
                    const SizedBox(height: 4),
                    Text([
                      if ((m?.year ?? e.year) != null) '${m?.year ?? e.year}',
                      if ((m?.runtime ?? 0) > 0) '${m!.runtime} Min.',
                      if ((m?.rating ?? 0) > 0) '★ ${m!.rating.toStringAsFixed(1)}',
                      if (e.isSeries && (m?.seasons ?? 0) > 0) '${m!.seasons} Staffeln',
                    ].join('  ·  ')),
                    if (lib.countriesOf(e).isNotEmpty) Padding(padding: const EdgeInsets.only(top: 4), child: Text(lib.countriesOf(e).join(', '), key: const Key('kino-countries'), style: TextStyle(color: cs.onSurfaceVariant))),
                    if (lib.genresOf(e).isNotEmpty) Padding(padding: const EdgeInsets.only(top: 4), child: Text(lib.genresOf(e).join(', '), style: TextStyle(color: cs.onSurfaceVariant))),
                    Padding(
                      padding: const EdgeInsets.only(top: 6),
                      child: Row(
                        children: [
                          KinoStars(key: const Key('kino-my-stars'), value: lib.myRating[e.key] ?? 0, size: 28, onChanged: (v) => lib.setMyRating(e, v)),
                          if ((lib.myRating[e.key] ?? 0) > 0) Padding(padding: const EdgeInsets.only(left: 6), child: Text(KinoStars.label(lib.myRating[e.key]!))),
                        ],
                      ),
                    ),
                    if (movieFile != null) ...[
                      const SizedBox(height: 12),
                      FilledButton.icon(
                        key: const Key('kino-play-movie'),
                        onPressed: () => _play(e, movieFile, title, m?.overview ?? ''),
                        icon: const Icon(Icons.play_arrow),
                        label: Text(pr != null && pr.posMs > 5000 ? 'Weiter ab ${KinoPlayerPage.clock(Duration(milliseconds: pr.posMs))}' : 'Abspielen'),
                      ),
                      const SizedBox(height: 8),
                      OutlinedButton.icon(
                        key: const Key('kino-mark-seen'),
                        onPressed: () => lib.setWatched([movieFile], watched: !(pr?.watched ?? false) || (pr?.posMs ?? 0) > 0),
                        icon: Icon((pr?.watched ?? false) && (pr?.posMs ?? 0) == 0 ? Icons.visibility_off : Icons.check_circle_outline),
                        label: Text((pr?.watched ?? false) && (pr?.posMs ?? 0) == 0 ? 'Als ungesehen markieren' : 'Als gesehen markieren'),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          if (m != null && m.overview.isNotEmpty) Text(m.overview) else if (m == null && !own) Text(lib.tmdbKey.isEmpty ? 'Keine Beschreibung: TMDB-Schlüssel fehlt.' : 'Keine Beschreibung gefunden. Über ⋮ → „Anderer TMDB-Treffer“ zuordnen.', style: TextStyle(color: cs.onSurfaceVariant)),
          if (e.isSeries) ...[
            const SizedBox(height: 16),
            Wrap(
              spacing: 8,
              children: [
                for (final s in seasons.keys)
                  ChoiceChip(label: Text(s == 0 ? 'Folgen' : 'Staffel $s'), selected: s == season, onSelected: (_) => setState(() => _season = s)),
              ],
            ),
            for (final f in seasons[season] ?? const <KinoFile>[])
              ListTile(
                key: Key('kino-ep-${f.rel}'),
                contentPadding: EdgeInsets.zero,
                leading: Icon(lib.progressOf(f).watched ? Icons.check_circle : Icons.play_circle_outline),
                title: Text('${(f.name.episode ?? 0).toString().padLeft(2, '0')}  ${f.name.episodeTitle}', maxLines: 2, overflow: TextOverflow.ellipsis),
                subtitle: lib.progressOf(f).posMs > 5000 ? Text('ab ${KinoPlayerPage.clock(Duration(milliseconds: lib.progressOf(f).posMs))}') : null,
                trailing: IconButton(
                  tooltip: lib.progressOf(f).watched ? 'Als ungesehen' : 'Als gesehen',
                  icon: Icon(lib.progressOf(f).watched ? Icons.visibility_off : Icons.visibility),
                  onPressed: () => lib.setWatched([f], watched: !lib.progressOf(f).watched),
                ),
                onTap: () => _play(e, f, title, m?.overview ?? ''),
              ),
          ],
          const SizedBox(height: 24),
          Text('Quelle: TMDB', style: TextStyle(fontSize: 11, color: cs.onSurfaceVariant)),
        ],
      ),
    );
  }
}
