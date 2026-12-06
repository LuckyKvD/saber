import 'package:material_ui/material_ui.dart';

/// Feder: Farbauswahl für Aufgaben und Termine. `null` = keine eigene Farbe (Farbe der Liste/des Kalenders).
class ColorDots extends StatelessWidget {
  const ColorDots({super.key, required this.selected, required this.onChanged, this.inheritLabel = 'Wie Liste'});

  final int? selected;
  final ValueChanged<int?> onChanged;
  final String inheritLabel;

  static const palette = <int>[
    0xFFE53935, // Rot
    0xFFFB8C00, // Orange
    0xFFFDD835, // Gelb
    0xFF43A047, // Grün
    0xFF00ACC1, // Türkis
    0xFF1E88E5, // Blau
    0xFF5E35B1, // Violett
    0xFFD81B60, // Pink
    0xFF6D4C41, // Braun
    0xFF757575, // Grau
  ];

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    Widget dot(int? c) {
      final on = selected == c;
      return Semantics(
        button: true,
        selected: on,
        label: c == null ? inheritLabel : 'Farbe',
        child: InkWell(
          key: Key('color-${c == null ? 'none' : c.toRadixString(16)}'),
          customBorder: const CircleBorder(),
          onTap: () => onChanged(c),
          child: Container(
            width: 34,
            height: 34,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: c == null ? null : Color(c),
              border: Border.all(color: on ? scheme.onSurface : scheme.outlineVariant, width: on ? 3 : 1),
            ),
            child: c == null ? Icon(Icons.format_color_reset, size: 18, color: scheme.onSurfaceVariant) : (on ? const Icon(Icons.check, size: 18, color: Colors.white) : null),
          ),
        ),
      );
    }

    return Wrap(spacing: 8, runSpacing: 8, children: [dot(null), for (final c in palette) dot(c)]);
  }
}
