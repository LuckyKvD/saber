import 'package:saber/components/theming/feder_context_menu.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/components/navbar/bottom_navbar.dart';
import 'package:saber/components/navbar/left_navbar.dart';
import 'package:saber/components/navbar/top_adwaita_navbar.dart';
import 'package:saber/data/prefs.dart';
import 'package:saber/data/routes.dart';
import 'package:stow_codecs/stow_codecs.dart';

class ResponsiveNavbar extends HookWidget {
  const new({super.key, required this.body, this.selectedIndex = 0});

  final Widget body;
  final int selectedIndex;

  static var isLargeScreen = true;

  void onDestinationSelected(BuildContext context, int index) {
    if (index == selectedIndex) return;
    final routes = HomeRoutes.routes;

    final route = routes[index];
    context.go(route.path);
  }

  @override
  Widget build(BuildContext context) {
    useListenable(stows.locale); // update navbar text

    final theme = Theme.of(context);

    final screenSize = MediaQuery.sizeOf(context);
    isLargeScreen = useListenableSelector(
      stows.layoutSize,
      () => switch (stows.layoutSize.value) {
        .auto => screenSize.width >= 600,
        .phone => false,
        .tablet => true,
      },
    );

    // Die Ubuntu-Ansicht nutzt die obere Leiste auch auf dem Handy: Die schwebende
    // Leiste unten war dort zu breit und ließ sich nicht ganz erreichen.
    if (federUbuntu(theme)) {
      return Scaffold(
        body: Column(
          crossAxisAlignment: .stretch,
          children: [
            TopAdwaitaNavbar(
              selectedIndex: selectedIndex,
              onDestinationSelected: (i) => onDestinationSelected(context, i),
            ),
            Expanded(
              // Der obere Rand (Statusleiste) ist schon von der Leiste belegt.
              child: MediaQuery.removePadding(
                context: context,
                removeTop: true,
                child: body,
              ),
            ),
          ],
        ),
      );
    }

    if (isLargeScreen) {
      return Scaffold(
        body: Row(
          crossAxisAlignment: .stretch,
          children: [
            LeftNavbar(
              selectedIndex: selectedIndex,
              onDestinationSelected: (i) => onDestinationSelected(context, i),
            ),
            Expanded(child: body),
          ],
        ),
      );
    }

    final navbarClearance = BottomNavbar.clearanceHeightOf(context);
    final mediaQuery = MediaQuery.of(context);
    return ColoredBox(
      color: theme.scaffoldBackgroundColor,
      child: Stack(
        children: [
          MediaQuery(
            data: mediaQuery.copyWith(
              padding: mediaQuery.padding + .only(bottom: navbarClearance),
              viewPadding:
                  mediaQuery.viewPadding + .only(bottom: navbarClearance),
            ),
            child: body,
          ),
          PositionedDirectional(
            bottom: 0,
            end: 0,
            child: BottomNavbar(
              selectedIndex: selectedIndex,
              onDestinationSelected: (i) => onDestinationSelected(context, i),
            ),
          ),
        ],
      ),
    );
  }
}

enum LayoutSize {
  auto,
  phone,
  tablet;

  static const codec = EnumCodec(values);
}
