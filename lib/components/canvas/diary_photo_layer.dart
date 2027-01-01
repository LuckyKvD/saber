import 'package:flutter/material.dart';
import 'package:saber/components/canvas/image/editor_image.dart';
import 'package:saber/data/diary_media.dart';

/// Feder-Tagebuch: Fotos stehen als kleine Bildleiste über dem Blatt, getrennt vom
/// Text. Antippen vergrößert ein Foto auf etwa die halbe Höhe; erneutes Antippen
/// (oder Loslassen nach längerem Halten) macht es wieder klein. Langes Halten auf
/// der Miniatur ist dafür das Halten; zum Löschen dient der Knopf am großen Bild.
class DiaryPhotoLayer extends StatefulWidget {
  const DiaryPhotoLayer({
    super.key,
    required this.images,
    required this.onDelete,
    required this.child,
    this.onReorder,
    this.media = const [],
    this.onOpenMedia,
    this.onDeleteMedia,
    this.readOnly = false,
  });

  /// Alle Leistenfotos des Eintrags in Reihenfolge.
  final List<EditorImage> images;
  final void Function(EditorImage image) onDelete;

  /// Wird nach dem Umsortieren aufgerufen (Indizes wie bei [ReorderableListView.onReorder],
  /// [newIndex] ist bereits korrigiert). Null = nicht umsortierbar.
  final void Function(int oldIndex, int newIndex)? onReorder;
  final bool readOnly;
  final Widget child;

  /// Videos und Sprachnotizen des Eintrags; sie stehen hinter den Fotos in der Leiste.
  final List<DiaryMedia> media;
  final void Function(DiaryMedia media)? onOpenMedia;

  /// Wird nach der Rückfrage aufgerufen.
  final void Function(DiaryMedia media)? onDeleteMedia;

  @override
  State<DiaryPhotoLayer> createState() => _DiaryPhotoLayerState();
}

class _DiaryPhotoLayerState extends State<DiaryPhotoLayer> {
  EditorImage? _open;
  DateTime? _downAt;
  bool _wasOpen = false;

  static const _barHeight = 78.0;
  static const _holdMs = 350;

  Widget _picture(EditorImage image, BoxFit fit, int cacheWidth) {
    if (image is PngEditorImage) {
      return Image(
        // Nur so groß dekodieren wie angezeigt: Originalfotos sind sehr groß.
        image: ResizeImage.resizeIfNeeded(cacheWidth, null, image.imageProvider),
        fit: fit,
        gaplessPlayback: true,
        errorBuilder: (_, _, _) => const Center(child: Icon(Icons.broken_image_outlined)),
      );
    }
    return const Center(child: Icon(Icons.image_outlined));
  }

  void _down(EditorImage image) {
    _downAt = DateTime.now();
    _wasOpen = identical(_open, image);
    if (!_wasOpen) setState(() => _open = image);
  }

  void _up(EditorImage image) {
    final held = _downAt == null ? 0 : DateTime.now().difference(_downAt!).inMilliseconds;
    _downAt = null;
    if (_wasOpen || held >= _holdMs) {
      // Zweites Antippen oder Loslassen nach Halten: wieder klein.
      setState(() => _open = null);
    }
  }

  Future<void> _confirmDelete(EditorImage image) async {
    final ok = await showDialog<bool>(useRootNavigator: false, 
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Foto löschen?'),
        content: const Text('Das Foto wird aus diesem Eintrag entfernt.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Abbrechen')),
          TextButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Löschen')),
        ],
      ),
    );
    if (ok == true && mounted) {
      setState(() => _open = null);
      widget.onDelete(image);
    }
  }

  Future<void> _confirmDeleteMedia(DiaryMedia m) async {
    final what = m.isVideo ? 'Video' : 'Sprachnotiz';
    final ok = await showDialog<bool>(useRootNavigator: false, 
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('$what löschen?'),
        content: Text(
          m.isVideo
              ? 'Das Video wird endgültig entfernt (auch auf dem Server).'
              : 'Die Sprachnotiz wird endgültig entfernt (auch auf dem Server).',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Abbrechen')),
          TextButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Löschen')),
        ],
      ),
    );
    if (ok == true && mounted) widget.onDeleteMedia?.call(m);
  }

  Widget _mediaTile(DiaryMedia m, ColorScheme scheme) {
    String two(int n) => n.toString().padLeft(2, '0');
    return Padding(
      padding: const EdgeInsets.only(right: 8),
      // Die verschiebbare Liste liegt in einer eigenen Ebene ohne Material darüber.
      child: Material(
        type: MaterialType.transparency,
        child: SizedBox(
        width: 78,
        child: Stack(
          children: [
            Positioned.fill(
              child: Material(
                color: scheme.secondaryContainer,
                borderRadius: BorderRadius.circular(6),
                child: InkWell(
                  borderRadius: BorderRadius.circular(6),
                  onTap: () => widget.onOpenMedia?.call(m),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(m.isVideo ? Icons.play_circle_outline : Icons.mic, color: scheme.onSecondaryContainer),
                      Text(
                        '${two(m.time.hour)}:${two(m.time.minute)}',
                        style: TextStyle(fontSize: 12, color: scheme.onSecondaryContainer),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            if (!widget.readOnly && widget.onDeleteMedia != null)
              Positioned(
                right: 0,
                top: 0,
                child: InkResponse(
                  key: Key('diary-media-delete-${m.isVideo ? 'v' : 's'}-${m.time.millisecondsSinceEpoch}'),
                  radius: 16,
                  onTap: () => _confirmDeleteMedia(m),
                  child: Padding(
                    padding: const EdgeInsets.all(3),
                    child: Icon(Icons.close, size: 16, color: scheme.onSecondaryContainer),
                  ),
                ),
              ),
          ],
        ),
      ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final images = widget.images;
    final media = widget.media;
    final total = images.length + media.length;
    if (_open != null && !images.contains(_open)) _open = null;
    final scheme = Theme.of(context).colorScheme;
    final screenH = MediaQuery.sizeOf(context).height;
    return Stack(
      children: [
        Column(
          children: [
            Container(
              height: total == 0 ? 0 : _barHeight,
              width: double.infinity,
              color: scheme.surfaceContainerHighest,
              padding: total == 0 ? EdgeInsets.zero : const EdgeInsets.symmetric(vertical: 6, horizontal: 8),
              child: total == 0 ? null : ReorderableListView.builder(
                scrollDirection: Axis.horizontal,
                buildDefaultDragHandles: false,
                itemCount: total,
                onReorderStart: (_) => setState(() => _open = null),
                onReorder: (oldIndex, newIndex) {
                  if (widget.readOnly || widget.onReorder == null) return;
                  if (newIndex > oldIndex) newIndex -= 1;
                  // Nur Fotos lassen sich verschieben; Videos und Sprachnotizen bleiben dahinter.
                  if (oldIndex >= images.length) return;
                  if (newIndex >= images.length) newIndex = images.length - 1;
                  if (newIndex == oldIndex) return;
                  widget.onReorder!(oldIndex, newIndex);
                },
                proxyDecorator: (child, _, _) => Material(
                  color: Colors.transparent,
                  elevation: 6,
                  borderRadius: BorderRadius.circular(6),
                  child: child,
                ),
                itemBuilder: (context, i) {
                  if (i >= images.length) {
                    final m = media[i - images.length];
                    return KeyedSubtree(
                      key: ValueKey('diary-strip-media-${m.isVideo ? 'v' : 's'}-${m.time.millisecondsSinceEpoch}'),
                      child: _mediaTile(m, scheme),
                    );
                  }
                  final image = images[i];
                  final open = identical(_open, image);
                  final tile = Listener(
                    onPointerDown: (_) => _down(image),
                    onPointerUp: (_) => _up(image),
                    onPointerCancel: (_) => _downAt = null,
                    child: Padding(
                      padding: const EdgeInsets.only(right: 8),
                      child: Container(
                        width: 78,
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(6),
                          border: Border.all(
                            color: open ? scheme.primary : scheme.outlineVariant,
                            width: open ? 2.5 : 1,
                          ),
                        ),
                        clipBehavior: Clip.antiAlias,
                        child: _picture(image, BoxFit.cover, 240),
                      ),
                    ),
                  );
                  return KeyedSubtree(
                    key: ValueKey('diary-strip-${image.id}'),
                    child: widget.readOnly || widget.onReorder == null
                        ? tile
                        : ReorderableDelayedDragStartListener(index: i, child: tile),
                  );
                },
              ),
            ),
            Expanded(child: widget.child),
          ],
        ),
        if (_open != null)
          Positioned(
            top: _barHeight,
            left: 0,
            right: 0,
            child: Material(
              elevation: 8,
              color: scheme.surface,
              child: SizedBox(
                height: screenH * 0.45,
                child: Stack(
                  children: [
                    Positioned.fill(
                      child: GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTap: () => setState(() => _open = null),
                        child: Padding(
                          padding: const EdgeInsets.all(8),
                          child: _picture(_open!, BoxFit.contain, 2000),
                        ),
                      ),
                    ),
                    if (!widget.readOnly)
                      Positioned(
                        right: 8,
                        top: 8,
                        child: IconButton.filledTonal(
                          tooltip: 'Foto löschen',
                          icon: const Icon(Icons.delete_outline),
                          onPressed: () => _confirmDelete(_open!),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
      ],
    );
  }
}
