import 'package:material_ui/material_ui.dart';
import 'package:saber/components/theming/saber_theme.dart';
import 'package:saber/data/prefs.dart';

/// Eine wählbare Farbmischung: Leiste oben und Akzent sowie je ein helles und dunkles Schema.
class FederPalette {
  const FederPalette._({required this.id, required this.name, required this.bar, required this.accent, required this.light, required this.dark}) : fixed = false;

  /// Mischung mit nur einem Aussehen: hell oder dunkel, unabhängig vom eingestellten Modus.
  const FederPalette._fixed({required this.id, required this.name, required this.bar, required this.accent, required ColorScheme scheme}) : light = scheme, dark = scheme, fixed = true;

  final bool fixed;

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

  /// Schema aus Grund, Fläche, Text, Nebentext und Akzent.
  static ColorScheme _sheet(Brightness b, {required Color ground, required Color panel, required Color text, required Color muted, required Color primary, required Color onPrimary, bool mono = false}) {
    Color step(double t) => Color.lerp(ground, text, t)!;
    final container = Color.lerp(ground, primary, 0.18)!;
    return ColorScheme.fromSeed(seedColor: primary, brightness: b, dynamicSchemeVariant: mono ? DynamicSchemeVariant.monochrome : DynamicSchemeVariant.tonalSpot).copyWith(
      primary: primary,
      onPrimary: onPrimary,
      primaryContainer: container,
      onPrimaryContainer: text,
      secondary: primary,
      onSecondary: onPrimary,
      secondaryContainer: container,
      onSecondaryContainer: text,
      surface: ground,
      surfaceContainerLowest: panel,
      surfaceContainerLow: panel,
      surfaceContainer: Color.lerp(ground, panel, 0.6),
      surfaceContainerHigh: step(0.06),
      surfaceContainerHighest: step(0.1),
      onSurface: text,
      onSurfaceVariant: muted,
      outline: muted,
      outlineVariant: step(0.18),
    );
  }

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
    FederPalette._fixed(
      id: 'blau',
      name: 'Schiefer + Blau',
      bar: const Color(0xFF0F172A),
      accent: const Color(0xFF93C5FD),
      scheme: _sheet(Brightness.light, ground: const Color(0xFFF8FAFC), panel: const Color(0xFFFFFFFF), text: const Color(0xFF0F172A), muted: const Color(0xFF475569), primary: const Color(0xFF1D4ED8), onPrimary: const Color(0xFFFFFFFF)),
    ),
    FederPalette._fixed(
      id: 'petrol',
      name: 'Warmgrau + Petrol',
      bar: const Color(0xFF1C1917),
      accent: const Color(0xFF5EEAD4),
      scheme: _sheet(Brightness.light, ground: const Color(0xFFFAF9F6), panel: const Color(0xFFFFFFFF), text: const Color(0xFF1C1917), muted: const Color(0xFF57534E), primary: const Color(0xFF0F766E), onPrimary: const Color(0xFFFFFFFF)),
    ),
    FederPalette._fixed(
      id: 'violett',
      name: 'Neutral + Violett',
      bar: const Color(0xFF18181B),
      accent: const Color(0xFFC4B5FD),
      scheme: _sheet(Brightness.light, ground: const Color(0xFFFAFAFA), panel: const Color(0xFFFFFFFF), text: const Color(0xFF18181B), muted: const Color(0xFF52525B), primary: const Color(0xFF6D28D9), onPrimary: const Color(0xFFFFFFFF)),
    ),
    FederPalette._fixed(
      id: 'cyan',
      name: 'Nachtblau + Cyan',
      bar: const Color(0xFF152033),
      accent: const Color(0xFF22D3EE),
      scheme: _sheet(Brightness.dark, ground: const Color(0xFF0B1220), panel: const Color(0xFF152033), text: const Color(0xFFE2E8F0), muted: const Color(0xFF94A3B8), primary: const Color(0xFF22D3EE), onPrimary: const Color(0xFF0B1220)),
    ),
    FederPalette._fixed(
      id: 'bernstein',
      name: 'Anthrazit + Bernstein',
      bar: const Color(0xFF1E1E1E),
      accent: const Color(0xFFFBBF24),
      scheme: _sheet(Brightness.dark, ground: const Color(0xFF121212), panel: const Color(0xFF1E1E1E), text: const Color(0xFFEDEDED), muted: const Color(0xFFA3A3A3), primary: const Color(0xFFFBBF24), onPrimary: const Color(0xFF121212)),
    ),
    FederPalette._fixed(
      id: 'mint',
      name: 'Tannengrün + Mint',
      bar: const Color(0xFF17231E),
      accent: const Color(0xFF6EE7B7),
      scheme: _sheet(Brightness.dark, ground: const Color(0xFF0D1512), panel: const Color(0xFF17231E), text: const Color(0xFFE3EDE8), muted: const Color(0xFF9DB0A7), primary: const Color(0xFF6EE7B7), onPrimary: const Color(0xFF0D1512)),
    ),
    FederPalette._fixed(
      id: 'grau',
      name: 'Reines Grau + Weiß',
      bar: const Color(0xFF111827),
      accent: const Color(0xFFE5E7EB),
      scheme: _sheet(Brightness.light, ground: const Color(0xFFF3F4F6), panel: const Color(0xFFFFFFFF), text: const Color(0xFF111827), muted: const Color(0xFF4B5563), primary: const Color(0xFF374151), onPrimary: const Color(0xFFFFFFFF), mono: true),
    ),
    FederPalette._fixed(
      id: 'mittelgrau',
      name: 'Mittelgrau + Weiß + Blau',
      bar: const Color(0xFF1F2937),
      accent: const Color(0xFF93C5FD),
      scheme: _sheet(Brightness.light, ground: const Color(0xFFE5E7EB), panel: const Color(0xFFFFFFFF), text: const Color(0xFF1F2937), muted: const Color(0xFF4B5563), primary: const Color(0xFF1D4ED8), onPrimary: const Color(0xFFFFFFFF)),
    ),
    FederPalette._fixed(
      id: 'dunkelgrau',
      name: 'Dunkelgrau + Weiß',
      bar: const Color(0xFF383A40),
      accent: const Color(0xFFFFFFFF),
      scheme: _sheet(Brightness.dark, ground: const Color(0xFF2B2D31), panel: const Color(0xFF383A40), text: const Color(0xFFFFFFFF), muted: const Color(0xFFB8BCC4), primary: const Color(0xFFFFFFFF), onPrimary: const Color(0xFF2B2D31), mono: true),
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
                avatar: CircleAvatar(
                  backgroundColor: p.fixed ? p.light.surface : p.bar,
                  child: CircleAvatar(radius: 5, backgroundColor: p.fixed ? p.light.primary : p.accent),
                ),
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
