import 'package:material_ui/material_ui.dart';

/// Kleines Vorschaubild eines Artikels (aus dem Feed). Lädt nur bei Bedarf und
/// zeigt bei Fehlern eine ruhige Fläche statt einer Fehlermeldung.
class NewsThumb extends StatelessWidget {
  const NewsThumb({super.key, required this.url, this.size = 64});

  final String url;
  final double size;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    Widget placeholder([IconData? icon]) => ColoredBox(
      color: cs.surfaceContainerHighest,
      child: icon == null ? null : Icon(icon, size: size / 2.5, color: cs.onSurfaceVariant),
    );
    return ClipRRect(
      borderRadius: BorderRadius.circular(8),
      child: SizedBox(
        width: size,
        height: size,
        child: Image.network(
          url,
          fit: BoxFit.cover,
          cacheWidth: (size * 3).round(),
          errorBuilder: (_, _, _) => placeholder(Icons.image_not_supported_outlined),
          loadingBuilder: (c, w, p) => p == null ? w : placeholder(),
        ),
      ),
    );
  }
}
