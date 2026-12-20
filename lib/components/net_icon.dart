import 'package:material_ui/material_ui.dart';
import 'package:saber/data/net/net_countries.dart';
import 'package:saber/data/net/net_policy.dart';
import 'package:saber/data/net_status.dart';

/// Kleines Symbol für die Verbindung: WLAN, Mobilfunk, Roaming (mit Hinweis) oder offline.
class NetIcon extends StatelessWidget {
  const NetIcon({super.key, this.size = 18});

  final double size;

  static (IconData, String) describe(String kind) => switch (kind) {
    'wifi' => (Icons.wifi, 'WLAN'),
    'cell' => (Icons.signal_cellular_alt, 'Mobilfunk'),
    'roaming' => (Icons.public, 'Roaming (Ausland)'),
    'none' => (Icons.cloud_off_outlined, 'Offline'),
    _ => (Icons.language, 'Verbunden'),
  };

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([NetStatus.kind, NetPolicy.simulating, NetPolicy.changed]),
      builder: (context, _) {
        final kind = NetPolicy.observed().$1;
        if (kind == 'unknown' && !NetPolicy.simulating.value) return const SizedBox.shrink();
        final (icon, label) = describe(kind);
        final scheme = Theme.of(context).colorScheme;
        if (NetPolicy.simulating.value) {
          return Tooltip(
            message: 'SIMULIERT: $label',
            child: Container(
              key: const Key('net-icon-sim'),
              margin: const EdgeInsets.symmetric(horizontal: 4),
              padding: const EdgeInsets.all(2),
              color: scheme.errorContainer,
              child: Icon(icon, size: size, color: scheme.onErrorContainer),
            ),
          );
        }
        return ValueListenableBuilder<String>(
          valueListenable: NetStatus.country,
          builder: (context, country, _) => _icon(context, kind, icon, label, scheme, country),
        );
      },
    );
  }

  Widget _icon(BuildContext context, String kind, IconData icon, String label, ColorScheme scheme, String country) {
    // Rot bleibt bei Roaming und Offline; die Länderliste ergänzt den Hinweistext (auch bei unbekanntem Land).
    final warn = kind == 'roaming' || kind == 'none';
    var land = '';
    if (kind == 'roaming') {
      var outside = false;
      try {
        final i = NetPolicy.current();
        outside = i.roamingEuOnly && !i.countries.contains(country);
      } on Object {
        // Einstellungen noch nicht geladen: nur Land anzeigen
      }
      land = '\nLand: ${country.isEmpty ? 'unbekannt' : NetCountries.name(country)}${outside ? ' (außerhalb der Liste: Übertragungen warten)' : ''}';
    }
    return Tooltip(
          triggerMode: TooltipTriggerMode.tap,
          message: '$label$land',
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4),
            child: Icon(icon, key: Key('net-icon-$kind'), size: size, color: warn ? scheme.error : scheme.onSurfaceVariant),
          ),
        );
  }
}
