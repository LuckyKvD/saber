import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/components/navbar/nav_sync_cloud.dart';
import 'package:saber/data/bookmarks/bookmarks_api.dart';
import 'package:saber/data/bookmarks/bookmarks_cache.dart';
import 'package:saber/data/routes.dart';
import 'package:saber/pages/browser/bookmark_menu.dart';

const _navy = Color(0xFF0B1A33);
const _gold = Color(0xFFE3B84B);

class const TopAdwaitaNavbar({
  super.key,
  final int selectedIndex = 0,
  final ValueChanged<int>? onDestinationSelected,
  /// Lesezeichen aus dem Menü öffnen (sonst Navigator über dem Kontext).
  final ValueChanged<Uri>? onOpenUrl,
  /// Lesezeichen-Verwaltung öffnen.
  final VoidCallback? onManageBookmarks,
}) extends StatelessWidget implements PreferredSizeWidget {
  @override
  Widget build(BuildContext context) {
    final routes = HomeRoutes.routes;
    final screenSize = MediaQuery.sizeOf(context);
    final topInset = MediaQuery.paddingOf(context).top;
    // Genug Platz für alle Namen? Sonst nur beim gewählten Reiter.
    // Dokumente, Tabellen und Rechner stehen gemeinsam unter „Office“, dazu kommt „Lesezeichen“.
    const officeLabels = {'Dokumente', 'Tabellen', 'Rechner'};
    final officeIdx = [for (var i = 0; i < routes.length; i++) if (officeLabels.contains(routes[i].destination.label)) i];
    final settingsIdx = routes.length - 1;
    final items = <_Item>[];
    for (var i = 0; i < routes.length; i++) {
      if (officeIdx.contains(i)) {
        if (i == officeIdx.first) items.add(_Item.office(officeIdx));
        continue;
      }
      if (i == settingsIdx) items.add(const _Item.bookmarks());
      items.add(_Item.route(i));
    }
    final selectedItem = items.indexWhere((e) => e.kind == _Kind.office ? e.group.contains(selectedIndex) : e.index == selectedIndex);
    final labelsForAll = screenSize.width / items.length >= 150;
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light,
      child: ColoredBox(
        color: _navy,
        child: Padding(
          padding: EdgeInsets.fromLTRB(10, topInset + 3, 10, 3),
          child: Center(
            child: SizedBox(
              width: screenSize.width < 340 * items.length
                  ? double.infinity
                  : 280.0 * items.length,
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
                          for (int i = 0; i < items.length; ++i)
                            Expanded(
                              flex: !labelsForAll && i == selectedItem ? 3 : 1,
                              child: _buildItem(context, items[i], routes, i == selectedItem, labelsForAll || i == selectedItem),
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

  /// Das Menü-Widget sitzt zwischen Leiste und Reiter: die Rolle „Reiter“ muss außen stehen.
  Widget _tabRole(bool selected, Widget child) => Semantics(
    role: SemanticsRole.tab,
    selected: selected,
    explicitChildNodes: true,
    child: child,
  );

  Widget _buildItem(BuildContext context, _Item it, List<HomeRoute> routes, bool selected, bool showLabel) {
    switch (it.kind) {
      case _Kind.route:
        return _Tab(
          route: routes[it.index],
          selected: selected,
          showLabel: showLabel,
          onTap: () => onDestinationSelected?.call(it.index),
        );
      case _Kind.office:
        return _tabRole(selected, MenuAnchor(
          menuChildren: [
            for (final i in it.group)
              MenuItemButton(
                leadingIcon: routes[i].destination.icon,
                onPressed: () => onDestinationSelected?.call(i),
                child: Text(routes[i].destination.label),
              ),
          ],
          builder: (context, ctl, _) => _Tab(
            route: null,
            label: 'Office',
            icon: const Icon(Icons.business_center_outlined),
            selected: selected,
            showLabel: showLabel,
            bare: true,
            onTap: () => ctl.isOpen ? ctl.close() : ctl.open(),
          ),
        ));
      case _Kind.bookmarks:
        return _tabRole(false, ListenableBuilder(
          listenable: BookmarksCache.instance,
          builder: (context, _) => MenuAnchor(
            onOpen: () => BookmarksCache.instance.ensure(),
            menuChildren: [
              MenuItemButton(
                leadingIcon: const Icon(Icons.bookmarks_outlined, size: 18),
                onPressed: () => onManageBookmarks?.call(),
                child: const Text('Alle Lesezeichen verwalten …'),
              ),
              if (!_configured)
                const MenuItemButton(child: Text('Nextcloud nicht eingerichtet'))
              else if (BookmarksCache.instance.loading && BookmarksCache.instance.bookmarks.isEmpty)
                const MenuItemButton(child: Text('Lade …'))
              else if (BookmarksCache.instance.error != null && BookmarksCache.instance.bookmarks.isEmpty)
                MenuItemButton(child: Text(BookmarksCache.instance.error!))
              else
                ...bookmarkMenuChildren(-1, (b) {
                  final u = Uri.tryParse(b.url);
                  if (u != null) onOpenUrl?.call(u);
                }),
            ],
            builder: (context, ctl, _) => _Tab(
              route: null,
              label: 'Lesezeichen',
              icon: const Icon(Icons.bookmarks_outlined),
              selected: false,
              showLabel: showLabel,
              bare: true,
              onTap: () => ctl.isOpen ? ctl.close() : ctl.open(),
            ),
          ),
        ));
    }
  }

  @override
  Size get preferredSize => const Size(double.infinity, 40);
}

bool get _configured {
  try {
    return BookmarksApi.configured;
  } on Object {
    return false;
  }
}

enum _Kind { route, office, bookmarks }

class _Item {
  const _Item.route(this.index) : kind = _Kind.route, group = const [];
  const _Item.office(this.group) : kind = _Kind.office, index = -1;
  const _Item.bookmarks() : kind = _Kind.bookmarks, index = -1, group = const [];
  final _Kind kind;
  final int index;
  final List<int> group;
}

class const _Tab({
  final HomeRoute? route,
  final String? label,
  final Widget? icon,
  final bool bare = false,
  required final bool selected,
  required final bool showLabel,
  required final VoidCallback? onTap,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    if (bare) return _button();
    return MergeSemantics(
      child: Semantics(
        role: SemanticsRole.tab,
        selected: selected,
        child: _button(),
      ),
    );
  }

  Widget _button() {
    return FilledButton(
          onPressed: onTap,
          style: FilledButton.styleFrom(
            backgroundColor: selected ? _gold : Colors.transparent,
            foregroundColor: selected ? _navy : const Color(0xFFD9DFEA),
            iconColor: selected ? _navy : const Color(0xFFD9DFEA),
            iconSize: 20,
            minimumSize: const Size(0, 38),
            padding: EdgeInsets.symmetric(vertical: 5, horizontal: showLabel ? 6 : 0),
            overlayColor: selected ? Colors.transparent : null,
          ),
          child: _TabContent(label: label ?? route!.destination.label, icon: icon ?? route!.destination.icon, showLabel: showLabel),
    );
  }
}

class const _TabContent({
  required final String label,
  required final Widget icon,
  required final bool showLabel,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    if (!showLabel) {
      return Tooltip(message: label, child: icon);
    }
    return Row(
      mainAxisSize: .min,
      spacing: 6,
      children: [
        icon,
        Flexible(
          child: Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontWeight: .w600, fontSize: 15),
          ),
        ),
      ],
    );
  }
}
