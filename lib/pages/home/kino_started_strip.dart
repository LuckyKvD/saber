import 'package:material_ui/material_ui.dart';
import 'package:saber/data/kino/kino_library.dart';
import 'package:saber/data/notify/resume_reminders.dart';
import 'package:saber/data/strip_hidden.dart';
import 'package:saber/pages/kino/kino_detail_page.dart';
import 'package:saber/pages/kino/kino_player_page.dart';

/// Ein angefangener Film bzw. eine angefangene Serie als Kachel in der Favoriten-Leiste der
/// Startseite. Antippen spielt weiter, lange drücken öffnet „als gesehen markieren“ u. a.
class KinoStartedTile extends StatelessWidget {
  const KinoStartedTile({super.key, required this.item});

  final KinoStarted item;

  static const width = 104.0;

  static String _ep(KinoFile f) => 'S${(f.name.season ?? 0).toString().padLeft(2, '0')}E${(f.name.episode ?? 0).toString().padLeft(2, '0')}';

  void _play(BuildContext context, KinoStarted s) {
    final e = s.entry;
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => KinoPlayerPage(
          file: s.file,
          title: KinoLibrary.instance.titleOf(e),
          queue: e.isSeries ? [for (final l in e.seasons.values) ...l] : const [],
          overview: KinoLibrary.instance.meta[e.key]?.overview ?? '',
        ),
      ),
    );
  }

  void _menu(BuildContext context, KinoStarted s) {
    final e = s.entry;
    showModalBottomSheet<void>(useRootNavigator: false, 
      context: context,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(title: Text(KinoLibrary.instance.titleOf(e), maxLines: 1, overflow: TextOverflow.ellipsis, style: Theme.of(ctx).textTheme.titleMedium), subtitle: e.isSeries ? Text(_ep(s.file)) : null),
            ListTile(
              key: const Key('kino-started-seen'),
              leading: const Icon(Icons.check_circle_outline),
              title: Text(e.isSeries ? 'Diese Folge als gesehen markieren' : 'Als gesehen markieren'),
              onTap: () {
                Navigator.pop(ctx);
                KinoLibrary.instance.setWatched([s.file], watched: true);
              },
            ),
            if (e.isSeries)
              ListTile(
                key: const Key('kino-started-seen-all'),
                leading: const Icon(Icons.done_all),
                title: const Text('Ganze Serie als gesehen markieren'),
                onTap: () {
                  Navigator.pop(ctx);
                  KinoLibrary.instance.setWatched(e.files, watched: true);
                },
              ),
            if (s.posMs > 0)
              ListTile(
                key: const Key('kino-started-reset'),
                leading: const Icon(Icons.restart_alt),
                title: const Text('Von vorn beginnen (Fortschritt löschen)'),
                onTap: () {
                  Navigator.pop(ctx);
                  KinoLibrary.instance.resetPosition(e);
                },
              ),
            ListTile(
              key: const Key('kino-started-hide'),
              leading: const Icon(Icons.visibility_off_outlined),
              title: const Text('Aus der Leiste entfernen'),
              subtitle: const Text('Fortschritt bleibt; kommt wieder, wenn du weiterschaust.'),
              onTap: () {
                Navigator.pop(ctx);
                StripHidden.hide('k:${e.key}', s.ts);
              },
            ),
            ListTile(
              key: const Key('kino-started-remind'),
              leading: Icon(ResumeReminders.instance.isOff('k:${e.key}') ? Icons.notifications_none : Icons.notifications_off_outlined),
              title: Text(ResumeReminders.instance.isOff('k:${e.key}') ? 'Tägliche Erinnerung (20:00) einschalten' : 'Tägliche Erinnerung abschalten'),
              onTap: () {
                Navigator.pop(ctx);
                ResumeReminders.instance.setOff('k:${e.key}', !ResumeReminders.instance.isOff('k:${e.key}'));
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
    final lib = KinoLibrary.instance;
    final s = item;
    final cs = Theme.of(context).colorScheme;
    final poster = lib.posterOf(s.entry);
    final title = lib.titleOf(s.entry);
    return SizedBox(
      width: width,
      child: InkWell(
        key: Key('kino-started-${s.entry.key}'),
        borderRadius: BorderRadius.circular(8),
        onTap: () => _play(context, s),
        onLongPress: () => _menu(context, s),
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
                      Image.file(poster, fit: BoxFit.cover, cacheWidth: 260)
                    else
                      ColoredBox(color: cs.surfaceContainerHighest, child: Center(child: Padding(padding: const EdgeInsets.all(6), child: Text(title, textAlign: TextAlign.center, maxLines: 5, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 11))))),
                    const Center(child: Icon(Icons.play_circle_fill, color: Colors.white70, size: 30, shadows: [Shadow(blurRadius: 6)])),
                    Positioned(
                      left: 4,
                      bottom: (lib.progressFraction(s.entry) != null || s.posMs > 0) ? 10 : 4,
                      child: DecoratedBox(
                        decoration: BoxDecoration(color: cs.surface.withValues(alpha: 0.85), shape: BoxShape.circle),
                        child: const Padding(padding: EdgeInsets.all(3), child: Icon(Icons.movie, size: 14)),
                      ),
                    ),
                    if (s.entry.isSeries)
                      Positioned(
                        right: 4,
                        top: 4,
                        child: DecoratedBox(
                          decoration: BoxDecoration(color: Colors.black54, borderRadius: BorderRadius.circular(4)),
                          child: Padding(padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1), child: Text(_ep(s.file), style: const TextStyle(color: Colors.white, fontSize: 10))),
                        ),
                      ),
                    if (lib.progressFraction(s.entry) != null || s.posMs > 0)
                      Positioned(
                        left: 0,
                        right: 0,
                        bottom: 0,
                        child: ColoredBox(color: Colors.black54, child: LinearProgressIndicator(key: Key('kino-started-progress-${s.entry.key}'), value: lib.progressFraction(s.entry) ?? s.fraction, minHeight: 6)),
                      ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 3),
            Text(title, maxLines: 2, overflow: TextOverflow.ellipsis, textAlign: TextAlign.center, style: Theme.of(context).textTheme.bodySmall),
            if (lib.progressLabel(s.entry) != null) FittedBox(fit: BoxFit.scaleDown, child: Text(lib.progressLabel(s.entry)!, key: Key('kino-started-label-${s.entry.key}'), style: TextStyle(fontSize: 10, color: cs.primary))),
          ],
        ),
      ),
    );
  }
}
