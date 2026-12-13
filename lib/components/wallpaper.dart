import 'package:material_ui/material_ui.dart';
import 'package:saber/data/custom_images.dart';
import 'package:saber/data/prefs.dart';

/// Eigenes Hintergrundbild, durchscheinend hinter [child]; reagiert nicht auf Berührungen.
class Wallpaper extends StatefulWidget {
  const Wallpaper({super.key, required this.child});

  final Widget child;

  @override
  State<Wallpaper> createState() => _WallpaperState();
}

class _WallpaperState extends State<Wallpaper> {
  @override
  void initState() {
    super.initState();
    CustomImages.instance.load();
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: CustomImages.instance,
      builder: (context, _) {
        final img = CustomImages.instance.provider(ImageSlot.wallpaper, width: 1600);
        final bg = Theme.of(context).scaffoldBackgroundColor;
        return Stack(
          fit: StackFit.expand,
          children: [
            ColoredBox(color: bg),
            if (img != null)
              Positioned.fill(
                child: IgnorePointer(
                  child: ListenableBuilder(
                    listenable: stows.wallpaperOpacity,
                    builder: (context, _) => Opacity(
                      opacity: stows.wallpaperOpacity.value.clamp(0.05, 1.0).toDouble(),
                      child: Image(image: img, fit: BoxFit.cover, errorBuilder: (_, _, _) => const SizedBox()),
                    ),
                  ),
                ),
              ),
            widget.child,
          ],
        );
      },
    );
  }
}

/// Auswahl: Bild hochladen, entfernen, Deckkraft.
Future<void> showWallpaperSheet(BuildContext context) {
  return showModalBottomSheet<void>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setS) {
        final has = CustomImages.instance.has(ImageSlot.wallpaper);
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Hintergrund der Startseite', style: Theme.of(ctx).textTheme.titleMedium),
                const SizedBox(height: 4),
                const Text('Das Bild bleibt auf diesem Gerät. Die Widgets werden durchsichtig, sobald ein Bild gesetzt ist.'),
                const SizedBox(height: 12),
                Row(
                  children: [
                    FilledButton.icon(
                      key: const Key('wallpaper-pick'),
                      icon: const Icon(Icons.image),
                      label: Text(has ? 'Anderes Bild …' : 'Bild hochladen …'),
                      onPressed: () async {
                        final m = await CustomImages.instance.pick(ImageSlot.wallpaper);
                        if (m != null && ctx.mounted) ScaffoldMessenger.of(ctx).showSnackBar(SnackBar(content: Text(m)));
                        setS(() {});
                      },
                    ),
                    const SizedBox(width: 8),
                    if (has)
                      TextButton(
                        key: const Key('wallpaper-clear'),
                        onPressed: () async {
                          await CustomImages.instance.clear(ImageSlot.wallpaper);
                          setS(() {});
                        },
                        child: const Text('Entfernen'),
                      ),
                  ],
                ),
                if (has) ...[
                  const SizedBox(height: 8),
                  const Text('Deckkraft'),
                  Slider(
                    key: const Key('wallpaper-opacity'),
                    min: 0.05,
                    max: 1,
                    value: stows.wallpaperOpacity.value.clamp(0.05, 1.0).toDouble(),
                    onChanged: (v) => setS(() => stows.wallpaperOpacity.value = v),
                  ),
                  const Text('Deckkraft der Widgets (niedrig = durchsichtiger)'),
                  Slider(
                    key: const Key('widget-opacity'),
                    min: 0,
                    max: 1,
                    value: stows.widgetOpacity.value.clamp(0.0, 1.0).toDouble(),
                    onChanged: (v) => setS(() => stows.widgetOpacity.value = v),
                  ),
                ],
              ],
            ),
          ),
        );
      },
    ),
  );
}
