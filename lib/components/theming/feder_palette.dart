import 'package:material_ui/material_ui.dart';
import 'package:saber/components/theming/saber_theme.dart';
import 'package:saber/data/prefs.dart';

/// Eine wählbare Farbmischung: Leiste oben und Akzent sowie je ein helles und dunkles Schema.
class FederPalette {
  const FederPalette._({required this.id, required this.name, required this.bar, required this.accent, required this.light, required this.dark});

  final String id, name;

  /// Hintergrund der oberen Leiste und Farbe des gewählten Reiters darauf.
  final Color bar, accent;
  final ColorScheme light, dark;

  static ColorScheme _make(Brightness b, Color primary, Color onPrimary, Color container, Color onContainer, Color surface, Color low, Color mid, Color high, Color highest, Color onSurface) =>
      ColorScheme.fromSeed(seedColor: primary, brightness: b).copyWith(
        primary: primary,
        onPrimary: onPrimary,
        primaryContainer: container,
        onPrimaryContainer: onContainer,
        secondary: primary,
        onSecondary: onPrimary,
        surface: surface,
        surfaceContainerLowest: b == Brightness.light ? const Color(0xFFFFFFFF) : surface,
        surfaceContainerLow: low,
        surfaceContainer: mid,
        surfaceContainerHigh: high,
        surfaceContainerHighest: highest,
        onSurface: onSurface,
      );

  static final all = <FederPalette>[
    FederPalette._(
      id: 'nacht',
      name: 'Nachtblau und Gold',
      bar: const Color(0xFF0B1A33),
      accent: const Color(0xFFE3B84B),
      light: SaberTheme.federLight,
      dark: SaberTheme.federDark,
    ),
    FederPalette._(
      id: 'wald',
      name: 'Waldgrün und Sand',
      bar: const Color(0xFF14321F),
      accent: const Color(0xFFD9B66A),
      light: _make(Brightness.light, const Color(0xFF1F4D32), const Color(0xFFFFFFFF), const Color(0xFFE6E2BC), const Color(0xFF26300C), const Color(0xFFF9F8F0), const Color(0xFFF2F1E3), const Color(0xFFEBEAD6), const Color(0xFFE4E3CA), const Color(0xFFDDDCBF), const Color(0xFF10261A)),
      dark: _make(Brightness.dark, const Color(0xFFD9B66A), const Color(0xFF1C1503), const Color(0xFF4C4114), const Color(0xFFF2E0AC), const Color(0xFF0F2418), const Color(0xFF132B1D), const Color(0xFF173222), const Color(0xFF1D3A28), const Color(0xFF23432F), const Color(0xFFE8EBDD)),
    ),
    FederPalette._(
      id: 'wein',
      name: 'Bordeaux und Creme',
      bar: const Color(0xFF45101F),
      accent: const Color(0xFFE8C07D),
      light: _make(Brightness.light, const Color(0xFF6E1E33), const Color(0xFFFFFFFF), const Color(0xFFF4DEC0), const Color(0xFF3D2406), const Color(0xFFFCF7F2), const Color(0xFFF7EEE6), const Color(0xFFF1E6DB), const Color(0xFFEBDDD0), const Color(0xFFE5D5C6), const Color(0xFF2E0D16)),
      dark: _make(Brightness.dark, const Color(0xFFE8C07D), const Color(0xFF241504), const Color(0xFF573C18), const Color(0xFFF8DDB0), const Color(0xFF2A0C15), const Color(0xFF32101B), const Color(0xFF3A1421), const Color(0xFF431A28), const Color(0xFF4D2130), const Color(0xFFF2E4DC)),
    ),
    FederPalette._(
      id: 'schiefer',
      name: 'Schiefer und Kupfer',
      bar: const Color(0xFF232A31),
      accent: const Color(0xFFE09A6B),
      light: _make(Brightness.light, const Color(0xFF36454F), const Color(0xFFFFFFFF), const Color(0xFFF3D9C6), const Color(0xFF432008), const Color(0xFFF8F8F7), const Color(0xFFF0F0EE), const Color(0xFFE9E9E6), const Color(0xFFE2E2DE), const Color(0xFFDBDBD6), const Color(0xFF1C2328)),
      dark: _make(Brightness.dark, const Color(0xFFE09A6B), const Color(0xFF26120A), const Color(0xFF5A3420), const Color(0xFFFBDAC6), const Color(0xFF181D22), const Color(0xFF1E242A), const Color(0xFF232A31), const Color(0xFF2A323A), const Color(0xFF323B44), const Color(0xFFE6E8EA)),
    ),
  ];

  static FederPalette get current => all.firstWhere((p) => p.id == stows.federPalette.value, orElse: () => all.first);

  /// Die Mischung, zu der [scheme] gehört, sonst `null` (eigene Akzentfarbe).
  static FederPalette? of(ColorScheme scheme) {
    for (final p in all) {
      if (scheme == p.light || scheme == p.dark) return p;
    }
    return null;
  }
}

/// Auswahl der Farbmischung in den Einstellungen.
class FederPaletteTile extends StatelessWidget {
  const FederPaletteTile({super.key});

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: stows.federPalette,
    builder: (context, _) => ListTile(
      leading: const Icon(Icons.palette_outlined),
      title: const Text('Farbmischung'),
      subtitle: Padding(
        padding: const EdgeInsets.only(top: 6),
        child: Wrap(
          spacing: 8,
          runSpacing: 4,
          children: [
            for (final p in FederPalette.all)
              ChoiceChip(
                key: Key('palette-${p.id}'),
                avatar: CircleAvatar(backgroundColor: p.bar, child: CircleAvatar(radius: 5, backgroundColor: p.accent)),
                showCheckmark: false,
                label: Text(p.name),
                selected: FederPalette.current.id == p.id,
                onSelected: (_) => stows.federPalette.value = p.id,
              ),
          ],
        ),
      ),
    ),
  );
}
