import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/data/routes.dart';

/// „Office“ öffnet direkt die Ablage (Dokumente und Tabellen liegen dort, der Rechner ist im Organizer).
const officeLabels = ['Office'];

/// Zuletzt geöffneter Office-Bereich dieser Sitzung (der Reiter „Office“ springt dorthin).
String lastOfficeLabel = officeLabels.first;

/// Rahmen um den Office-Bereich. Mit nur einem Bereich gibt es keine Schaltflächenzeile mehr.
class OfficeTabs extends StatelessWidget {
  const OfficeTabs({super.key, required this.current, required this.child, this.onGo});

  /// Name des gerade offenen Bereichs.
  final String current;
  final Widget child;

  /// Für Tests: statt zur Route zu wechseln.
  final void Function(String path)? onGo;

  static const _icons = {
    'Office': Icons.folder_copy_outlined,
  };

  @override
  Widget build(BuildContext context) {
    lastOfficeLabel = current;
    final routes = HomeRoutes.routes;
    if (officeLabels.length < 2) return SafeArea(bottom: false, child: child);
    return SafeArea(
      bottom: false,
      child: Column(
        children: [
          SizedBox(
            height: 52,
            child: ListView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              children: [
                for (final l in officeLabels)
                  Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: ChoiceChip(
                      key: Key('office-tab-$l'),
                      avatar: Icon(_icons[l], size: 18),
                      label: Text(l),
                      selected: current == l,
                      showCheckmark: false,
                      onSelected: (_) {
                        if (current == l) return;
                        final path = routes.firstWhere((r) => r.destination.label == l).path;
                        lastOfficeLabel = l;
                        if (onGo != null) {
                          onGo!(path);
                        } else {
                          context.go(path);
                        }
                      },
                    ),
                  ),
              ],
            ),
          ),
          Expanded(child: child),
        ],
      ),
    );
  }
}
