import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

/// Geräte mit eingeblendeten Navigationstasten: Feder endet oberhalb der Leiste, statt durch die
/// durchsichtige Leiste hindurchzulaufen. Ohne Leiste (echte Tasten, Vollbild) oder bei der schmalen
/// Gestenlinie bleibt alles wie bisher.
class NavBarSpace extends StatelessWidget {
  const NavBarSpace({super.key, required this.child});
  final Widget child;

  /// Die Tastenleiste ist rund 48 hoch, die Gestenlinie höchstens rund 24.
  static const minButtons = 32.0;

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    // Bei offener Tastatur ist `padding.bottom` 0, dann regelt die Tastatur den Platz.
    final bar = media.viewPadding.bottom >= minButtons ? media.padding.bottom : 0.0;
    final theme = Theme.of(context);
    final color = theme.colorScheme.surface.withValues(alpha: 1);
    final icons = theme.brightness == Brightness.dark ? Brightness.light : Brightness.dark;
    // Der Aufbau bleibt immer gleich, damit beim Drehen oder im Vollbild keine Seite neu entsteht.
    return Column(
      children: [
        Expanded(
          child: MediaQuery(
            data: bar > 0 ? media.removePadding(removeBottom: true) : media,
            child: child,
          ),
        ),
        AnnotatedRegion<SystemUiOverlayStyle>(
          value: SystemUiOverlayStyle(
            systemNavigationBarColor: color,
            systemNavigationBarIconBrightness: icons,
            systemNavigationBarContrastEnforced: false,
          ),
          child: SizedBox(key: const Key('nav-bar-space'), height: bar, width: double.infinity, child: ColoredBox(color: color)),
        ),
      ],
    );
  }
}
