import 'package:material_ui/material_ui.dart';
import 'package:saber/data/net_policy.dart';

/// Liegt über der ganzen App: zeigt unten einen Hinweis, wenn Feder wegen der Netz-Einstellung
/// (Mobilfunk oder Roaming gesperrt) nicht lädt. Mit einem Tipp lässt sich für eine Stunde erlauben.
class NetGateOverlay extends StatelessWidget {
  const NetGateOverlay({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Stack(
      textDirection: TextDirection.ltr,
      children: [
        Positioned.fill(child: child),
        ValueListenableBuilder<String?>(
          valueListenable: NetPolicy.banner,
          builder: (context, reason, _) {
            if (reason == null) return const SizedBox.shrink();
            final scheme = Theme.of(context).colorScheme;
            return Positioned(
              left: 12,
              right: 12,
              bottom: 24,
              child: SafeArea(
                child: Material(
                  key: const Key('net-gate-banner'),
                  elevation: 8,
                  borderRadius: BorderRadius.circular(12),
                  color: scheme.inverseSurface,
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(16, 8, 4, 8),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            '$reason Feder lädt gerade nur im WLAN.',
                            style: TextStyle(color: scheme.onInverseSurface),
                          ),
                        ),
                        TextButton(
                          key: const Key('net-gate-allow'),
                          onPressed: () => NetPolicy.allowFor(const Duration(hours: 1)),
                          child: const Text('1 Stunde erlauben'),
                        ),
                        IconButton(
                          key: const Key('net-gate-close'),
                          tooltip: 'Schließen',
                          icon: Icon(Icons.close, color: scheme.onInverseSurface),
                          onPressed: NetPolicy.dismiss,
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            );
          },
        ),
      ],
    );
  }
}
