import 'package:material_ui/material_ui.dart';

/// AppBar-Knöpfe, die auf schmalen Geräten nicht alle nebeneinander passen: Die Reihe lässt sich
/// seitwärts schieben und beginnt am rechten Ende, damit das letzte Menü (⋮) sofort im Bild steht.
/// Auf breiten Geräten sieht es aus wie vorher.
class ScrollActions extends StatelessWidget {
  const ScrollActions({super.key, required this.children, this.reservedWidth = 56 + 120});

  final List<Widget> children;

  /// Breite, die für Zurück-Knopf und Titel frei bleibt.
  final double reservedWidth;

  @override
  Widget build(BuildContext context) {
    final w = (MediaQuery.sizeOf(context).width - reservedWidth).clamp(120.0, 4000.0);
    return ConstrainedBox(
      constraints: BoxConstraints(maxWidth: w),
      child: SingleChildScrollView(
        key: const Key('scroll-actions'),
        scrollDirection: Axis.horizontal,
        reverse: true,
        child: Row(mainAxisSize: MainAxisSize.min, children: children),
      ),
    );
  }
}
