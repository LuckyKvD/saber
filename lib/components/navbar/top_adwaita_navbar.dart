import 'dart:convert';
import 'dart:async';

import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/components/theming/feder_palette.dart';
import 'package:saber/components/drag_reorder.dart';
import 'package:saber/data/prefs.dart';
import 'package:saber/components/navbar/nav_sync_cloud.dart';
import 'package:saber/components/navbar/office_tabs.dart';
import 'package:saber/components/theming/feder_context_menu.dart';
import 'package:saber/data/routes.dart';
import 'package:saber/pages/browser/feder_browser.dart';
import 'package:saber/pages/search/global_search_page.dart';

Color get _navy => FederPalette.current.bar;
Color get _gold => FederPalette.current.accent;

class const TopAdwaitaNavbar({
  super.key,
  final int selectedIndex = 0,
  final ValueChanged<int>? onDestinationSelected,
  /// Feder-Browser öffnen.
  final VoidCallback? onOpenBrowser,
  /// Der Feder-Browser ist gerade offen: Reiter „Browser“ markieren.
  final bool browserActive = false,
  /// Gesamtsuche öffnen (ohne Vorgabe über den Navigator des Kontexts).
  final VoidCallback? onOpenSearch,
}) extends StatelessWidget implements PreferredSizeWidget {
  @override
  Widget build(BuildContext context) {
    final routes = HomeRoutes.routes;
    final screenSize = MediaQuery.sizeOf(context);
    final topInset = MediaQuery.paddingOf(context).top;
    // Genug Platz für alle Namen? Sonst nur beim gewählten Reiter.
    // Dokumente, Tabellen, Ablage und Rechner stehen gemeinsam unter „Office“, dazu kommt „Lesezeichen“.
    final officeIdx = [for (var i = 0; i < routes.length; i++) if (officeLabels.contains(routes[i].destination.label)) i];
    final settingsIdx = routes.length - 1;
    final items = <_Item>[];
    for (var i = 0; i < routes.length; i++) {
      if (officeIdx.contains(i)) {
        if (i == officeIdx.first) items.add(_Item.office(officeIdx));
        continue;
      }
      if (i == settingsIdx) items.add(const _Item.browser());
      items.add(_Item.route(i));
    }
    String idOf(_Item it) => switch (it.kind) {
      _Kind.office => 'office',
      _Kind.browser => 'browser',
      _Kind.route => routes[it.index].path,
    };
    final byId = {for (final it in items) idOf(it): it};
    final ids = byId.keys.toList();
    // Selbst geschobene Reihenfolge; die Seiten dahinter bleiben dieselben.
    return ListenableBuilder(
      listenable: stows.navOrder,
      builder: (context, _) => _bar(context, routes, screenSize, topInset, [
        for (final k in applyOrder(ids, stows.navOrder.value)) byId[k]!,
      ], idOf),
    );
  }

  Widget _bar(BuildContext context, List<HomeRoute> routes, Size screenSize, double topInset, List<_Item> items, String Function(_Item) idOf) {
    final selectedItem = browserActive
        ? items.indexWhere((e) => e.kind == _Kind.browser)
        : items.indexWhere((e) => e.kind == _Kind.office ? e.group.contains(selectedIndex) : e.index == selectedIndex);
    final labelsForAll = screenSize.width / items.length >= 150;
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light,
      child: FederHeaderReporter(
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
                              child: DragReorder(
                                key: ValueKey('nav-slot-${idOf(items[i])}'),
                                group: 'nav',
                                id: idOf(items[i]),
                                onMove: (from, to) => stows.navOrder.value = jsonEncode(moveId([for (final it in items) idOf(it)], from, to)),
                                child: _buildItem(context, items[i], routes, i == selectedItem, labelsForAll || i == selectedItem),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                  // Immer sichtbar: Stand des Nextcloud-Abgleichs (Tippen = jetzt abgleichen).
                  const SizedBox(width: 3),
                  // Auf ganz schmalen Handys (unter 380 dp) fehlt der Platz für die Lupe; die Reiter gehen vor.
                  if (screenSize.width >= 380)
                  Builder(
                    builder: (ctx) => IconButton(
                      key: const Key('nav-global-search'),
                      tooltip: 'Suchen',
                      visualDensity: VisualDensity.compact,
                      padding: EdgeInsets.zero,
                      constraints: const BoxConstraints(minWidth: 34, minHeight: 34),
                      icon: const Icon(Icons.search, size: 20, color: Color(0xFFD9DFEA)),
                      onPressed: () => onOpenSearch != null ? onOpenSearch!() : unawaited(Navigator.maybeOf(ctx)?.push(globalSearchRoute()) ?? Future<void>.value()),
                    ),
                  ),
                  const NavSyncCloud(),
                ],
              ),
            ),
          ),
        ),
       ),
      ),
    );
  }

  /// Das Menü-Widget sitzt zwischen Leiste und Reiter: die Rolle „Reiter“ muss außen stehen.
  Widget _tabRole(bool selected, Widget child) => MergeSemantics(
    child: Semantics(role: SemanticsRole.tab, selected: selected, child: child),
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
        return _tabRole(selected, _Tab(
          route: null,
          label: 'Office',
          icon: const Icon(Icons.business_center_outlined),
          selected: selected,
          showLabel: showLabel,
          bare: true,
          onTap: () {
            final want = it.group.firstWhere((i) => routes[i].destination.label == lastOfficeLabel, orElse: () => it.group.first);
            onDestinationSelected?.call(want);
          },
        ));
      case _Kind.browser:
        return _Tab(
          route: null,
          label: 'Browser',
          icon: const Icon(Icons.public),
          selected: selected,
          showLabel: showLabel,
          // Ohne Vorgabe (Ubuntu-/Adwaita-Ansicht, responsive_navbar) über den Navigator des Kontexts.
          onTap: () => onOpenBrowser != null ? onOpenBrowser!() : unawaited(Navigator.maybeOf(context)?.push(federBrowserRoute()) ?? Future<void>.value()),
        );
    }
  }

  @override
  Size get preferredSize => const Size(double.infinity, 40);
}

enum _Kind { route, office, browser }

class _Item {
  const _Item.route(this.index) : kind = _Kind.route, group = const [];
  const _Item.office(this.group) : kind = _Kind.office, index = -1;
  const _Item.browser() : kind = _Kind.browser, index = -1, group = const [];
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
      // Halten gehört dem Verschieben; der Name erscheint mit der Maus weiter.
      return Tooltip(message: label, triggerMode: TooltipTriggerMode.manual, child: icon);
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
