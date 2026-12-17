import 'package:material_ui/material_ui.dart';
import 'package:saber/pages/home/dash/dash_registry.dart';

/// Galerie aller Widget-Typen mit Vorschau. Antippen wählt den Typ.
Future<DashWidgetType?> showDashGallery(BuildContext context) => showModalBottomSheet<DashWidgetType>(useRootNavigator: false, 
  context: context,
  isScrollControlled: true,
  showDragHandle: true,
  builder: (c) => SafeArea(
    child: ConstrainedBox(
      constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(c).height * 0.8),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Padding(padding: const EdgeInsets.fromLTRB(16, 0, 16, 8), child: Text('Widget hinzufügen', style: Theme.of(c).textTheme.titleLarge)),
          Flexible(
            child: GridView.builder(
              shrinkWrap: true,
              padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
              gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(maxCrossAxisExtent: 280, mainAxisExtent: 210, crossAxisSpacing: 8, mainAxisSpacing: 8),
              itemCount: DashRegistry.all.length,
              itemBuilder: (c, i) => _GalleryCard(type: DashRegistry.all[i]),
            ),
          ),
        ],
      ),
    ),
  ),
);

class _GalleryCard extends StatelessWidget {
  const _GalleryCard({required this.type});
  final DashWidgetType type;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Card(
      margin: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        key: Key('dash-gallery-${type.id}'),
        onTap: () => Navigator.pop(context, type),
        child: Padding(
          padding: const EdgeInsets.all(10),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(child: Center(child: _Preview(type: type))),
              const SizedBox(height: 6),
              Row(children: [Icon(type.icon, size: 18, color: cs.primary), const SizedBox(width: 6), Expanded(child: Text(type.name, style: Theme.of(context).textTheme.titleSmall, maxLines: 1, overflow: TextOverflow.ellipsis))]),
              Text(type.description, style: Theme.of(context).textTheme.bodySmall, maxLines: 2, overflow: TextOverflow.ellipsis),
              Text('Standard ${type.defW}×${type.defH} Zellen', style: Theme.of(context).textTheme.labelSmall?.copyWith(color: cs.onSurfaceVariant)),
            ],
          ),
        ),
      ),
    );
  }
}

/// Schematische Vorschau in den Proportionen der Standardgröße.
class _Preview extends StatelessWidget {
  const _Preview({required this.type});
  final DashWidgetType type;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final bar = cs.onSurface.withValues(alpha: 0.12);
    return AspectRatio(
      aspectRatio: (type.defW / type.defH).clamp(0.6, 3.5),
      child: DecoratedBox(
        decoration: BoxDecoration(color: cs.surfaceContainerHighest, borderRadius: BorderRadius.circular(8), border: Border.all(color: cs.outlineVariant)),
        child: Padding(
          padding: const EdgeInsets.all(6),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(children: [Icon(type.icon, size: 14, color: cs.primary), const SizedBox(width: 4), Expanded(child: Container(height: 5, color: bar))]),
              const SizedBox(height: 5),
              Expanded(
                child: LayoutBuilder(
                  builder: (c, b) {
                    final n = (b.maxHeight / 11).floor().clamp(1, 7);
                    return Column(children: [for (var i = 0; i < n; i++) Padding(padding: const EdgeInsets.only(bottom: 6), child: Container(height: 5, color: bar))]);
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
