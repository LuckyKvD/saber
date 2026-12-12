import 'dart:async';
import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';
import 'package:saber/data/launcher/launcher_api.dart';
import 'package:saber/data/launcher/media_state.dart';
import 'package:saber/data/prefs.dart';

/// Schmale Musik-Leiste fürs Dashboard: steuert die laufende Wiedergabe anderer Apps (Spotify usw.).
/// Nur sichtbar, solange irgendwo Musik läuft oder pausiert ist; ein- und ausklappbar.
class MediaBar extends StatefulWidget {
  const MediaBar({super.key});

  @override
  State<MediaBar> createState() => _MediaBarState();
}

class _MediaBarState extends State<MediaBar> {
  String? _selected;
  late bool _open = stows.mediaBarOpen.value;
  Future<Uint8List?>? _art;
  String _artKey = '';

  String _label(String pkg) {
    for (final a in LauncherApi.apps.value) {
      if (a.package == pkg) return a.label;
    }
    return pkg;
  }

  Future<void> _openApp(String pkg) async {
    for (final a in LauncherApi.apps.value) {
      if (a.package == pkg) {
        final err = await LauncherApi.launch(a);
        if (err != null && mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(err)));
        return;
      }
    }
  }

  void _toggleOpen() {
    setState(() => _open = !_open);
    stows.mediaBarOpen.value = _open;
  }

  @override
  Widget build(BuildContext context) {
    if (!LauncherApi.supported) return const SizedBox.shrink();
    return ValueListenableBuilder<List<MediaItem>>(
      valueListenable: LauncherApi.media,
      builder: (context, items, _) {
        final i = MediaPick.index(items, _selected);
        if (i < 0) return const SizedBox.shrink();
        final it = items[i];
        final key = '${it.package}|${it.title}';
        if (key != _artKey) {
          _artKey = key;
          _art = LauncherApi.mediaArt(it.package);
        }
        final theme = Theme.of(context);
        final title = it.title.isEmpty ? _label(it.package) : it.title;
        final sub = [if (it.artist.isNotEmpty) it.artist, _label(it.package)].join(' · ');
        final play = IconButton(
          key: const Key('media-play'),
          tooltip: it.playing ? 'Pause' : 'Abspielen',
          icon: Icon(it.playing ? Icons.pause : Icons.play_arrow),
          onPressed: () => unawaited(LauncherApi.mediaControl(it.package, it.playing ? 'pause' : 'play')),
        );
        final toggle = IconButton(
          key: const Key('media-toggle'),
          tooltip: _open ? 'Einklappen' : 'Ausklappen',
          icon: Icon(_open ? Icons.expand_less : Icons.expand_more),
          onPressed: _toggleOpen,
        );
        return Card(
          key: const Key('media-bar'),
          margin: const EdgeInsets.only(bottom: 6),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(8, 2, 0, 2),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  children: [
                    if (_open)
                      Padding(
                        padding: const EdgeInsets.only(right: 8),
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(6),
                          child: SizedBox.square(
                            dimension: 44,
                            child: FutureBuilder(
                              future: _art,
                              builder: (context, snap) {
                                final b = snap.data;
                                return b == null
                                    ? ColoredBox(color: theme.colorScheme.surfaceContainerHighest, child: const Icon(Icons.music_note))
                                    : Image.memory(b, fit: BoxFit.cover, gaplessPlayback: true);
                              },
                            ),
                          ),
                        ),
                      )
                    else
                      const Padding(padding: EdgeInsets.only(right: 8), child: Icon(Icons.music_note, size: 20)),
                    Expanded(
                      child: InkWell(
                        onTap: () => unawaited(_openApp(it.package)),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: theme.textTheme.titleSmall),
                            if (_open) Text(sub, maxLines: 1, overflow: TextOverflow.ellipsis, style: theme.textTheme.bodySmall),
                          ],
                        ),
                      ),
                    ),
                    if (_open)
                      IconButton(
                        key: const Key('media-prev'),
                        tooltip: 'Zurück',
                        icon: const Icon(Icons.skip_previous),
                        onPressed: () => unawaited(LauncherApi.mediaControl(it.package, 'prev')),
                      ),
                    play,
                    if (_open)
                      IconButton(
                        key: const Key('media-next'),
                        tooltip: 'Weiter',
                        icon: const Icon(Icons.skip_next),
                        onPressed: () => unawaited(LauncherApi.mediaControl(it.package, 'next')),
                      ),
                    toggle,
                  ],
                ),
                if (_open && items.length > 1)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 4, right: 8),
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: Wrap(
                        spacing: 6,
                        children: [
                          for (var k = 0; k < items.length; k++)
                            ChoiceChip(
                              visualDensity: VisualDensity.compact,
                              label: Text(_label(items[k].package)),
                              selected: k == i,
                              onSelected: (_) => setState(() => _selected = items[k].package),
                            ),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
          ),
        );
      },
    );
  }
}
