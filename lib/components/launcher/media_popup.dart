import 'dart:async';

import 'package:flutter/scheduler.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/components/launcher/media_bar.dart';
import 'package:saber/data/launcher/launcher_api.dart';
import 'package:saber/data/launcher/media_state.dart';

/// Seiten, auf denen das Musik-Fenster nicht erscheint (Filme und Kino, Startseite mit eigener Leiste), melden sich hier an.
abstract class MediaPopup {
  static final ValueNotifier<int> suppress = ValueNotifier(0);

  /// Beim Öffnen der Seite aufrufen (in `initState`).
  static void hide() => scheduleMicrotask(() => suppress.value++);

  /// Beim Schließen der Seite aufrufen (in `dispose`).
  static void unhide() => scheduleMicrotask(() {
    if (suppress.value > 0) suppress.value--;
  });
}

/// Liegt über der ganzen App: ein kleiner Reiter am rechten Rand, solange irgendwo Musik läuft oder pausiert ist.
/// Antippen klappt die volle Musik-Leiste auf (Pause, Weiter, Zurück). Der Reiter lässt sich senkrecht verschieben.
class MediaPopupOverlay extends StatefulWidget {
  const MediaPopupOverlay({super.key, required this.child});

  final Widget child;

  @override
  State<MediaPopupOverlay> createState() => _MediaPopupOverlayState();
}

class _MediaPopupOverlayState extends State<MediaPopupOverlay> {
  bool _open = false;
  double _y = 0.42;

  late final Listenable _all = Listenable.merge([LauncherApi.media, MediaPopup.suppress]);

  @override
  void initState() {
    super.initState();
    _all.addListener(_rebuild);
  }

  @override
  void dispose() {
    _all.removeListener(_rebuild);
    super.dispose();
  }

  void _rebuild() {
    if (!mounted) return;
    final phase = SchedulerBinding.instance.schedulerPhase;
    if (phase == SchedulerPhase.idle || phase == SchedulerPhase.postFrameCallbacks) {
      setState(() {});
    } else {
      SchedulerBinding.instance.addPostFrameCallback((_) {
        if (mounted) setState(() {});
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final items = LauncherApi.media.value;
    final show = LauncherApi.supported && items.isNotEmpty && MediaPopup.suppress.value == 0;
    final children = <Widget>[Positioned.fill(child: widget.child)];
    if (show) {
      final size = MediaQuery.sizeOf(context);
      final pad = MediaQuery.paddingOf(context);
      final cs = Theme.of(context).colorScheme;
      final playing = items.any((i) => i.playing);
      if (_open) {
        children.add(
          Positioned(
            left: 8,
            right: 8,
            top: pad.top + 56,
            child: Directionality(
              textDirection: TextDirection.ltr,
              child: Material(
                key: const Key('media-popup'),
                elevation: 8,
                borderRadius: BorderRadius.circular(16),
                color: cs.surface,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(0, 4, 0, 0),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const MediaBar(),
                      Align(
                        alignment: Alignment.centerRight,
                        child: TextButton.icon(
                          key: const Key('media-popup-close'),
                          onPressed: () => setState(() => _open = false),
                          icon: const Icon(Icons.close, size: 18),
                          label: const Text('Schließen'),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        );
      } else {
        final top = (_y * size.height).clamp(pad.top + 56, size.height - pad.bottom - 120);
        children.add(
          Positioned(
            right: 0,
            top: top,
            child: Directionality(
              textDirection: TextDirection.ltr,
              child: GestureDetector(
                onVerticalDragUpdate: (d) => setState(() => _y = ((top + d.delta.dy) / size.height).clamp(0.1, 0.9)),
                child: Material(
                  key: const Key('media-popup-tab'),
                  elevation: 4,
                  color: cs.primaryContainer.withValues(alpha: 0.92),
                  borderRadius: const BorderRadius.horizontal(left: Radius.circular(22)),
                  child: InkWell(
                    borderRadius: const BorderRadius.horizontal(left: Radius.circular(22)),
                    onTap: () => setState(() => _open = true),
                    child: SizedBox(
                      width: 44,
                      height: 44,
                      child: Icon(playing ? Icons.graphic_eq : Icons.music_note, color: cs.onPrimaryContainer),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
      }
    }
    return Stack(children: children);
  }
}
