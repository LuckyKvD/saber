import 'package:material_ui/material_ui.dart';
import 'package:saber/data/figure_images.dart';
import 'package:saber/data/prefs.dart';

/// Zeigt eine Bildfigur auf einem [size]-Feld (unten mittig, darf um [scale] größer sein und nach oben herausragen).
/// Gibt es das Bild nicht oder ist der Stil „Gezeichnet“, erscheint [fallback].
class FigureImage extends StatelessWidget {
  const FigureImage({super.key, required this.name, required this.size, required this.fallback, this.scale = 1.15, this.alignment = Alignment.bottomCenter});

  final String name;
  final double size;
  final double scale;
  final Alignment alignment;
  final Widget fallback;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([stows.figureStyle, FigureImages.instance]),
      builder: (context, _) {
        if (stows.figureStyle.value != 1) return fallback;
        final img = FigureImages.instance.get(name, width: (size * scale * 2).round().clamp(64, 256).toInt());
        if (img == null) return fallback;
        final d = size * scale;
        return SizedBox(
          width: size,
          height: size,
          child: OverflowBox(
            maxWidth: d,
            maxHeight: d,
            minWidth: d,
            minHeight: d,
            alignment: alignment,
            child: Image(key: Key('figure-$name'), image: img, width: d, height: d, fit: BoxFit.contain, gaplessPlayback: true, errorBuilder: (_, _, _) => const SizedBox()),
          ),
        );
      },
    );
  }
}

/// Brettbild (z. B. `brett_ludo`), wenn Bildbretter eingeschaltet und eingelesen sind.
class BoardSkin extends StatelessWidget {
  const BoardSkin({super.key, required this.name});

  final String name;

  static bool usable(String name) => stows.boardStyle.value == 1 && FigureImages.instance.hasFile(name);

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: FigureImages.instance,
      builder: (context, _) {
        final p = FigureImages.instance.get(name, width: 1600);
        if (p == null) return const SizedBox.shrink();
        return Image(image: p, fit: BoxFit.fill, gaplessPlayback: true, filterQuality: FilterQuality.medium);
      },
    );
  }
}
