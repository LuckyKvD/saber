import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/components/navbar/global_nav.dart';
import 'package:saber/components/navbar/top_adwaita_navbar.dart';
import 'package:saber/data/flavor_config.dart';
import 'package:saber/data/prefs.dart';
import 'package:saber/data/routes.dart';
import 'package:saber/pages/home/home.dart';

/// Ohne pumpAndSettle: die Sync-Wolke in der Leiste kann dauerhaft animieren.
Future<void> settle(WidgetTester t) async {
  await t.pump();
  await t.pump(const Duration(milliseconds: 400));
}

void main() {
  setUpAll(FlavorConfig.setupFromEnvironment);

  test('Adresse -> Reiter', () {
    final routes = HomeRoutes.routes;
    String? sub(String path) {
      final i = navIndexFor(path, routes);
      return i == null || i < 0 ? null : routes[i].path;
    }

    expect(sub(RoutePaths.edit), '/home/${HomePage.browseSubpage}');
    expect(sub(RoutePaths.split), '/home/${HomePage.browseSubpage}');
    expect(sub(RoutePaths.doc), '/home/${HomePage.documentsSubpage}');
    expect(sub(RoutePaths.sheet), '/home/${HomePage.sheetsSubpage}');
    expect(sub(RoutePaths.pdfRead), '/home/${HomePage.pdfSubpage}');
    expect(sub(RoutePaths.calc), '/home/${HomePage.calcSubpage}');
    // Startseiten haben ihre eigene Leiste, Login/Protokoll keine
    expect(navIndexFor('/home/start', routes), isNull);
    expect(navIndexFor(RoutePaths.login, routes), isNull);
    expect(navIndexFor(RoutePaths.logs, routes), isNull);
  });

  testWidgets('Leiste auf Unterseiten, Aus/Ausblenden, Wechsel mit Absicherung', (tester) async {
    tester.view.physicalSize = const Size(412 * 3, 2400);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    stows.navBarMode.value = NavBarMode.on;
    stows.navBarCollapsed.value = false;
    NavSuppress.count.value = 0;

    final router = GoRouter(
      initialLocation: RoutePaths.doc,
      routes: [
        GoRoute(path: RoutePaths.doc, builder: (_, _) => const Scaffold(body: Text('DOKUMENT'))),
        GoRoute(path: RoutePaths.home, builder: (_, _) => const Scaffold(body: Text('START'))),
      ],
    );
    await tester.pumpWidget(
      MaterialApp.router(
        routerConfig: router,
        builder: (_, child) => GlobalNav(router: router, child: child!),
      ),
    );
    await settle(tester);
    expect(find.byType(TopAdwaitaNavbar), findsOneWidget);
    expect(find.text('DOKUMENT'), findsOneWidget);

    // Einklappen (bei „An“) und wieder ausklappen
    stows.navBarCollapsed.value = true;
    await settle(tester);
    expect(find.byType(TopAdwaitaNavbar), findsNothing);
    expect(find.text('DOKUMENT'), findsOneWidget);
    stows.navBarCollapsed.value = false;
    await settle(tester);
    expect(find.byType(TopAdwaitaNavbar), findsOneWidget);

    // Dauerhaft: Einklappen wirkt nicht
    stows.navBarMode.value = NavBarMode.always;
    stows.navBarCollapsed.value = true;
    await settle(tester);
    expect(find.byType(TopAdwaitaNavbar), findsOneWidget);
    stows.navBarCollapsed.value = false;

    // Vollbild-Seiten schalten die Leiste aus
    NavSuppress.enter();
    await settle(tester);
    expect(find.byType(TopAdwaitaNavbar), findsNothing);
    NavSuppress.exit();
    await settle(tester);
    expect(find.byType(TopAdwaitaNavbar), findsOneWidget);

    // Wechsel gesperrt, wenn Speichern misslingt
    Future<bool> blocked() async => false;
    NavGuard.add(blocked);
    await tester.tap(find.byType(FilledButton).first);
    await settle(tester);
    expect(find.text('DOKUMENT'), findsOneWidget);
    NavGuard.remove(blocked);

    // Wechsel erlaubt: Startseite hat ihre eigene Leiste, die globale verschwindet
    await tester.tap(find.byType(FilledButton).first);
    await settle(tester);
    expect(find.text('START'), findsOneWidget);
    expect(find.byType(TopAdwaitaNavbar), findsNothing);

    // Aus: auch auf Unterseiten keine Leiste
    stows.navBarMode.value = NavBarMode.off;
    router.go(RoutePaths.doc);
    await settle(tester);
    expect(find.text('DOKUMENT'), findsOneWidget);
    expect(find.byType(TopAdwaitaNavbar), findsNothing);
  });
}
