import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/components/navbar/nav_sync_cloud.dart';
import 'package:saber/data/routes.dart';

const _navy = Color(0xFF0B1A33);
const _gold = Color(0xFFE3B84B);

class const TopAdwaitaNavbar({
  super.key,
  final int selectedIndex = 0,
  final ValueChanged<int>? onDestinationSelected,
}) extends StatelessWidget implements PreferredSizeWidget {
  @override
  Widget build(BuildContext context) {
    final routes = HomeRoutes.routes;
    final screenSize = MediaQuery.sizeOf(context);
    final topInset = MediaQuery.paddingOf(context).top;
    // Genug Platz für alle Namen? Sonst nur beim gewählten Reiter.
    final labelsForAll = screenSize.width / routes.length >= 150;
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light,
      child: ColoredBox(
        color: _navy,
        child: Padding(
          padding: EdgeInsets.fromLTRB(14, topInset + 10, 14, 10),
          child: Center(
            child: SizedBox(
              width: screenSize.width < 340 * routes.length
                  ? double.infinity
                  : 280.0 * routes.length,
              child: Row(
                children: [
                  Expanded(
                    child: Semantics(
                      role: SemanticsRole.tabBar,
                      explicitChildNodes: true,
                      container: true,
                      child: Row(
                        mainAxisAlignment: .center,
                        spacing: 3,
                        children: [
                          // Eng: nur der gewählte Reiter zeigt Symbol und Namen, die anderen nur das Symbol.
                          for (int i = 0; i < routes.length; ++i)
                            Expanded(
                              flex: !labelsForAll && i == selectedIndex ? 3 : 1,
                              child: _Tab(
                                route: routes[i],
                                selected: i == selectedIndex,
                                showLabel: labelsForAll || i == selectedIndex,
                                onTap: () => onDestinationSelected?.call(i),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                  // Immer sichtbar: Stand des Nextcloud-Abgleichs (Tippen = jetzt abgleichen).
                  const SizedBox(width: 3),
                  const NavSyncCloud(),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  @override
  Size get preferredSize => const Size(double.infinity, 46);
}

class const _Tab({
  required final HomeRoute route,
  required final bool selected,
  required final bool showLabel,
  required final VoidCallback? onTap,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return MergeSemantics(
      child: Semantics(
        role: SemanticsRole.tab,
        selected: selected,
        child: FilledButton(
          onPressed: onTap,
          style: FilledButton.styleFrom(
            backgroundColor: selected ? _gold : Colors.transparent,
            foregroundColor: selected ? _navy : const Color(0xFFD9DFEA),
            iconColor: selected ? _navy : const Color(0xFFD9DFEA),
            iconSize: 22,
            minimumSize: const Size(0, 50),
            padding: EdgeInsets.symmetric(vertical: 10, horizontal: showLabel ? 6 : 0),
            overlayColor: selected ? Colors.transparent : null,
          ),
          child: _TabContent(route: route, showLabel: showLabel),
        ),
      ),
    );
  }
}

class const _TabContent({
  required final HomeRoute route,
  required final bool showLabel,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    if (!showLabel) {
      return Tooltip(message: route.destination.label, child: route.destination.icon);
    }
    return Row(
      mainAxisSize: .min,
      spacing: 6,
      children: [
        route.destination.icon,
        Flexible(
          child: Text(
            route.destination.label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontWeight: .w600, fontSize: 16),
          ),
        ),
      ],
    );
  }
}
