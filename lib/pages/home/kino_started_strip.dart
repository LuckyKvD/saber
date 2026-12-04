import 'package:material_ui/material_ui.dart';
import 'package:saber/data/kino/kino_library.dart';
import 'package:saber/pages/kino/kino_detail_page.dart';
import 'package:saber/pages/kino/kino_player_page.dart';

/// Feder-Startseite: angefangene Filme und Serien (nur auf Geräten mit Kino-Ordner).
/// Antippen spielt weiter, lange drücken öffnet „als gesehen markieren“ u. a.
class KinoStartedStrip extends StatefulWidget {
  const KinoStartedStrip({super.key});

  @override
  State<KinoStartedStrip> createState() => _KinoStartedStripState();
}

class _KinoStartedStripState extends State<KinoStartedStrip> {
  final lib = KinoLibrary.instance;

  @override
  void initState() {
    super.initState();
    lib.addListener(_refresh);
    lib.load();
  }

  @override
  void dispose() {
    lib.removeListener(_refresh);
    super.dispose();
  }

  void _refresh() {
    if (mounted) setState(() {});
  }

  static const _tileWidth = 92.0;
  static const _posterHeight = 118.0;

  static String _ep(KinoFile f) => 'S${(f.name.season ?? 0).toString().padLeft(2, '0')}E${(f.name.episode ?? 0).toString().padLeft(2, '0')}';

  void _play(KinoStarted s) {
    final e = s.entry;
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => KinoPlayerPage(
          file: s.file,
          title: lib.titleOf(e),
          queue: e.isSeries ? [for (final l in e.seasons.values) ...l] : const [],
          overview: lib.meta[e.key]?.overview ?? '',
        ),
      ),
    );
  }

  void _menu(KinoStarted s) {
    final e = s.entry;
    showModalBottomSheet<void>(
      context: context,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(title: Text(lib.titleOf(e), maxLines: 1, overflow: TextOverflow.ellipsis, style: Theme.of(ctx).textTheme.titleMedium), subtitle: e.isSeries ? Text(_ep(s.file)) : null),
            ListTile(
              key: const Key('kino-started-seen'),
              leading: const Icon(Icons.check_circle_outline),
              title: Text(e.isSeries ? 'Diese Folge als gesehen markieren' : 'Als gesehen markieren'),
              onTap: () {
                Navigator.pop(ctx);
                lib.setWatched([s.file], watched: true);
              },
            ),
            if (e.isSeries)
              ListTile(
                key: const Key('kino-started-seen-all'),
                leading: const Icon(Icons.done_all),
                title: const Text('Ganze Serie als gesehen markieren'),
                onTap: () {
                  Navigator.pop(ctx);
                  lib.setWatched(e.files, watched: true);
                },
              ),
            if (s.posMs > 0)
              ListTile(
                key: const Key('kino-started-reset'),
                leading: const Icon(Icons.restart_alt),
                title: const Text('Von vorn beginnen (Fortschritt löschen)'),
                onTap: () {
                  Navigator.pop(ctx);
                  lib.resetPosition(e);
                },
              ),
            ListTile(
              leading: const Icon(Icons.info_outline),
              title: const Text('Details'),
              onTap: () {
                Navigator.pop(ctx);
                Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => KinoDetailPage(entryKey: e.key)));
              },
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (!lib.loaded || lib.rootUri == null) return const SizedBox.shrink();
    final items = lib.started;
    if (items.isEmpty) return const SizedBox.shrink();
    final cs = Theme.of(context).colorScheme;
    return Padding(
      key: const Key('kino-started-strip'),
      padding: const EdgeInsets.only(top: 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(padding: const EdgeInsets.only(left: 4, bottom: 2), child: Text('Angefangen', style: Theme.of(context).textTheme.labelMedium)),
          SizedBox(
            height: _posterHeight + 40,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: items.length,
              separatorBuilder: (_, _) => const SizedBox(width: 8),
              itemBuilder: (_, i) {
                final s = items[i];
                final poster = lib.posterOf(s.entry);
                final title = lib.titleOf(s.entry);
                return InkWell(
                  key: Key('kino-started-${s.entry.key}'),
                  borderRadius: BorderRadius.circular(8),
                  onTap: () => _play(s),
                  onLongPress: () => _menu(s),
                  child: SizedBox(
                    width: _tileWidth,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        SizedBox(
                          height: _posterHeight,
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(8),
                            child: Stack(
                              fit: StackFit.expand,
                              children: [
                                if (poster != null)
                                  Image.file(poster, fit: BoxFit.cover, cacheWidth: 220)
                                else
                                  ColoredBox(color: cs.surfaceContainerHighest, child: Center(child: Padding(padding: const EdgeInsets.all(6), child: Text(title, textAlign: TextAlign.center, maxLines: 4, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 11))))),
                                const Center(child: Icon(Icons.play_circle_fill, color: Colors.white70, size: 30, shadows: [Shadow(blurRadius: 6)])),
                                if (s.entry.isSeries)
                                  Positioned(
                                    left: 4,
                                    top: 4,
                                    child: DecoratedBox(
                                      decoration: BoxDecoration(color: Colors.black54, borderRadius: BorderRadius.circular(4)),
                                      child: Padding(padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1), child: Text(_ep(s.file), style: const TextStyle(color: Colors.white, fontSize: 10))),
                                    ),
                                  ),
                                if (s.posMs > 0) Positioned(left: 0, right: 0, bottom: 0, child: LinearProgressIndicator(value: s.fraction, minHeight: 4)),
                              ],
                            ),
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(title, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w600)),
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}
