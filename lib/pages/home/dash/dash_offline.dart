import 'package:material_ui/material_ui.dart';
import 'package:saber/data/dash/dash_defaults.dart';
import 'package:saber/data/net_status.dart';

/// Feder: Widgets, die ohne Internet nichts Neues zeigen können, sagen das auch.
const onlineDashTypes = {DashTypes.news, DashTypes.kino, DashTypes.mail, DashTypes.wetter, DashTypes.kurse};

const dashOfflineText = 'Keine Internetverbindung, deshalb im Moment keine neuen Daten';

class DashOfflineHint extends StatelessWidget {
  const DashOfflineHint({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return ValueListenableBuilder<bool>(
      valueListenable: NetStatus.offline,
      child: child,
      builder: (context, offline, child) => Stack(
        fit: StackFit.passthrough,
        children: [
          child!,
          if (offline)
            Positioned(
              left: 6,
              right: 6,
              bottom: 6,
              child: IgnorePointer(
                child: DecoratedBox(
                  decoration: BoxDecoration(color: cs.surfaceContainerHighest.withValues(alpha: 0.95), borderRadius: BorderRadius.circular(8)),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                    child: Row(
                      children: [
                        Icon(Icons.cloud_off_outlined, size: 14, color: cs.onSurfaceVariant),
                        const SizedBox(width: 6),
                        Expanded(child: Text(dashOfflineText, maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 11, color: cs.onSurfaceVariant))),
                      ],
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
