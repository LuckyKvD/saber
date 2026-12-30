import 'package:material_ui/material_ui.dart';
import 'package:saber/components/theming/feder_palette.dart';

/// Feders eigener runder Knopf, im selben Aussehen wie die App-Symbole im „Feder-Stil“:
/// schräger Verlauf, Zeichen mit langem Schatten, Farben aus der Farbmischung.
class FederKnob extends StatelessWidget {
  const FederKnob({super.key, required this.size, required this.child, this.active = false, this.ground, this.ink});

  final double size;
  final Widget child;

  /// Eingeschaltet: Grund und Zeichen tauschen die Farben.
  final bool active;

  /// Eigene Farben (z. B. „Nicht stören“).
  final Color? ground, ink;

  static (Color ground, Color ink) colors({bool active = false}) {
    final p = FederPalette.current;
    return active ? (p.accent, p.bar) : (p.bar, p.accent);
  }

  static List<Shadow> longShadow(double size) => [
    for (var d = 1.0; d <= size * 0.28; d += 1) Shadow(offset: Offset(d, d), color: const Color(0x12000000)),
  ];

  @override
  Widget build(BuildContext context) {
    final (g, i) = colors(active: active);
    final base = ground ?? g;
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color.lerp(base, Colors.white, 0.24)!, Color.lerp(base, Colors.black, 0.18)!],
        ),
      ),
      child: IconTheme.merge(data: IconThemeData(color: ink ?? i, shadows: longShadow(size)), child: child),
    );
  }
}
