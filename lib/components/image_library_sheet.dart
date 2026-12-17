import 'package:saber/components/theming/feder_context_menu.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/data/image_library.dart';

/// Bildersammlung als Auswahl (Tippen wählt, liefert die Nummer; 0 = „Kein Bild“) oder zum Verwalten
/// ([manage]: Tippen öffnet Umbenennen und Löschen). Abbrechen liefert null.
Future<int?> showImageLibrary(BuildContext context, {bool manage = false, int? current}) {
  ImageLibrary.instance.load();
  return showModalBottomSheet<int>(useRootNavigator: false, 
    context: context,
    isScrollControlled: true,
    builder: (ctx) => FractionallySizedBox(heightFactor: 0.7, child: ImageLibrarySheet(manage: manage, current: current)),
  );
}

class ImageLibrarySheet extends StatefulWidget {
  const ImageLibrarySheet({super.key, this.manage = false, this.current});

  final bool manage;
  final int? current;

  @override
  State<ImageLibrarySheet> createState() => _ImageLibrarySheetState();
}

class _ImageLibrarySheetState extends State<ImageLibrarySheet> {
  Future<void> _add() async {
    final r = await ImageLibrary.instance.pickAndAdd();
    if (!mounted) return;
    if (r.error != null) {
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(content: Text(r.error!)));
    } else if (r.id != null && !widget.manage) {
      Navigator.of(context).pop(r.id);
    }
  }

  Future<void> _menu(LibImage im) async {
    final v = await showModalBottomSheet<String>(useRootNavigator: false, 
      context: context,
      builder: (c) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(leading: const Icon(Icons.edit), title: const Text('Umbenennen'), onTap: () => Navigator.pop(c, 'rename')),
            ListTile(leading: const Icon(Icons.delete_outline), title: const Text('Löschen'), onTap: () => Navigator.pop(c, 'delete')),
          ],
        ),
      ),
    );
    if (!mounted || v == null) return;
    if (v == 'rename') {
      final ctrl = TextEditingController(text: im.name);
      final name = await showDialog<String>(useRootNavigator: false, 
        context: context,
        builder: (c) => AlertDialog(
          title: const Text('Bild umbenennen'),
          content: TextField(contextMenuBuilder: federContextMenu, controller: ctrl, autofocus: true, maxLength: 40, decoration: const InputDecoration(labelText: 'Name')),
          actions: [
            TextButton(onPressed: () => Navigator.pop(c), child: const Text('Abbrechen')),
            FilledButton(onPressed: () => Navigator.pop(c, ctrl.text), child: const Text('OK')),
          ],
        ),
      );
      if (name != null && name.trim().isNotEmpty) await ImageLibrary.instance.rename(im.id, name);
    } else {
      final ok = await showDialog<bool>(useRootNavigator: false, 
        context: context,
        builder: (c) => AlertDialog(
          title: const Text('Bild löschen?'),
          content: Text('„${im.name}“ verschwindet auf allen Geräten. Rücken, Bänder oder Hintergründe, die es nutzen, fallen auf die Standardansicht zurück.'),
          actions: [
            TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Abbrechen')),
            FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Löschen')),
          ],
        ),
      );
      if (ok == true) await ImageLibrary.instance.remove(im.id);
    }
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return ListenableBuilder(
      listenable: ImageLibrary.instance,
      builder: (context, _) {
        final items = ImageLibrary.instance.items;
        return Padding(
          padding: const EdgeInsets.all(12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(widget.manage ? 'Bildersammlung' : 'Bild wählen', style: Theme.of(context).textTheme.titleMedium),
              Text(
                widget.manage
                    ? 'Die Bilder werden verschlüsselt über Nextcloud abgeglichen und sehen so auf jedem Gerät gleich aus.'
                    : (items.isEmpty ? 'Noch keine Bilder. Neue Bilder legst du in den Einstellungen unter „Bildersammlung“ an.' : 'Bilder legst du in den Einstellungen unter „Bildersammlung“ an.'),
                style: const TextStyle(fontSize: 12),
              ),
              const SizedBox(height: 8),
              Expanded(
                child: GridView.extent(
                  maxCrossAxisExtent: 110,
                  mainAxisSpacing: 8,
                  crossAxisSpacing: 8,
                  childAspectRatio: 0.85,
                  children: [
                    if (!widget.manage)
                      _Tile(
                        key: const Key('lib-none'),
                        selected: widget.current == 0,
                        label: 'Kein Bild',
                        onTap: () => Navigator.of(context).pop(0),
                        child: const Icon(Icons.hide_image_outlined, size: 36),
                      ),
                    for (final im in items)
                      _Tile(
                        key: Key('lib-${im.id}'),
                        selected: widget.current == im.id,
                        label: im.name,
                        onTap: widget.manage ? () => _menu(im) : () => Navigator.of(context).pop(im.id),
                        onLongPress: () => _menu(im),
                        child: _Thumb(im.id),
                      ),
                    if (widget.manage)
                      _Tile(
                        key: const Key('lib-add'),
                        label: 'Neues Bild …',
                        color: cs.primaryContainer,
                        onTap: _add,
                        child: const Icon(Icons.add_photo_alternate_outlined, size: 36),
                      ),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _Thumb extends StatelessWidget {
  const _Thumb(this.id);
  final int id;

  @override
  Widget build(BuildContext context) {
    final p = ImageLibrary.instance.provider(id, width: 200);
    if (p == null) return const Center(child: SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2)));
    return Image(image: p, fit: BoxFit.cover, width: double.infinity, height: double.infinity, errorBuilder: (_, _, _) => const Icon(Icons.broken_image_outlined));
  }
}

class _Tile extends StatelessWidget {
  const _Tile({super.key, required this.child, required this.label, required this.onTap, this.onLongPress, this.selected = false, this.color});

  final Widget child;
  final String label;
  final VoidCallback onTap;
  final VoidCallback? onLongPress;
  final bool selected;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return InkWell(
      onTap: onTap,
      onLongPress: onLongPress,
      borderRadius: BorderRadius.circular(8),
      child: Column(
        children: [
          Expanded(
            child: Container(
              width: double.infinity,
              clipBehavior: Clip.antiAlias,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: color ?? cs.surfaceContainerHighest,
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: selected ? cs.primary : cs.outlineVariant, width: selected ? 3 : 1),
              ),
              child: child,
            ),
          ),
          const SizedBox(height: 2),
          Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12)),
        ],
      ),
    );
  }
}
