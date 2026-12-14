import 'package:material_ui/material_ui.dart';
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
    return ValueListenableBuilder<String>(
      valueListenable: NetStatus.kind,
      builder: (context, kind, _) {
        if (kind == 'unknown') return const SizedBox.shrink();
        final (icon, label) = describe(kind);
        final scheme = Theme.of(context).colorScheme;
        final warn = kind == 'roaming' || kind == 'none';
        return Tooltip(
          message: label,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4),
            child: Icon(icon, key: Key('net-icon-$kind'), size: size, color: warn ? scheme.error : scheme.onSurfaceVariant),
          ),
        );
      },
    );
  }
}
