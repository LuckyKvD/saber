import 'package:material_ui/material_ui.dart';
import 'package:saber/data/image_library.dart';

/// Zartes Bild hinter dem Schreibbereich (Papierbild), aus der Bildersammlung.
/// Solange das Bild noch nicht da ist (Abgleich), bleibt die Fläche leer.
class PaperImageLayer extends StatelessWidget {
  const PaperImageLayer({
    super.key,
    required this.imageId,
    required this.opacity,
  });

  final int imageId;
  final double opacity;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: ImageLibrary.instance,
      builder: (context, _) {
        final provider = ImageLibrary.instance.provider(imageId, width: 1200);
        if (provider == null) return const SizedBox.expand();
        return Opacity(
          opacity: opacity.clamp(0.0, 1.0),
          child: Image(
            image: provider,
            fit: BoxFit.cover,
            width: double.infinity,
            height: double.infinity,
            gaplessPlayback: true,
          ),
        );
      },
    );
  }
}
