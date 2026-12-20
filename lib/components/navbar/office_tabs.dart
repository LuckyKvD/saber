import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/data/routes.dart';

/// Unterpunkte von „Office“: genauso als einzelne Schaltflächen unter der Leiste wie beim Organizer.
const officeLabels = ['Dokumente', 'Tabellen', 'Ablage', 'Rechner'];

/// Zuletzt geöffneter Office-Bereich dieser Sitzung (der Reiter „Office“ springt dorthin).
String lastOfficeLabel = officeLabels.first;

/// Zeile mit Dokumente, Tabellen, Ablage, Rechner über dem jeweiligen Bereich.
class OfficeTabs extends StatelessWidget {
  const OfficeTabs({super.key, required this.current, required this.child, this.onGo});

  /// Name des gerade offenen Bereichs.
  final String current;
  final Widget child;

  /// Für Tests: statt zur Route zu wechseln.
  final void Function(String path)? onGo;

  static const _icons = {
    'Dokumente': Icons.description_outlined,
    'Tabellen': Icons.table_chart_outlined,
    'Ablage': Icons.folder_copy_outlined,
    'Rechner': Icons.calculate_outlined,
  };

  @override
  Widget build(BuildContext context) {
    lastOfficeLabel = current;
    final routes = HomeRoutes.routes;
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
