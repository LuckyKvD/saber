import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/components/navbar/global_nav.dart';
import 'package:saber/components/navbar/top_adwaita_navbar.dart';
import 'package:saber/data/flavor_config.dart';
import 'package:saber/data/prefs.dart';
import 'package:saber/data/routes.dart';
import 'package:saber/pages/browser/feder_browser.dart';
import 'package:saber/pages/home/home.dart';

/// Ohne pumpAndSettle: die Sync-Wolke in der Leiste kann dauerhaft animieren.
Future<void> settle(WidgetTester t) async {
  await t.pump();
  await t.pump(const Duration(milliseconds: 400));
  await t.pump(const Duration(milliseconds: 400));
}

void main() {
  setUpAll(FlavorConfig.setupFromEnvironment);
  navBrowserTest();

  test('Adresse -> Reiter', () {
    final routes = HomeRoutes.routes;
    String? sub(String path) {
      final i = navIndexFor(path, routes);
      return i < 0 ? null : routes[i].path;
    }

    expect(sub(RoutePaths.edit), '/home/${HomePage.browseSubpage}');
    expect(sub(RoutePaths.split), '/home/${HomePage.browseSubpage}');
    expect(sub(RoutePaths.doc), '/home/${HomePage.documentsSubpage}');
    expect(sub(RoutePaths.sheet), '/home/${HomePage.sheetsSubpage}');
    expect(sub(RoutePaths.pdfRead), '/home/${HomePage.pdfSubpage}');
    expect(sub(RoutePaths.calc), '/home/${HomePage.calcSubpage}');
    expect(sub('/home/${HomePage.documentsSubpage}'), '/home/${HomePage.documentsSubpage}');
    expect(sub(RoutePaths.login), isNull);
  });

  testWidgets('Leiste auch bei push und eigenen Seiten, nicht bei Dialogen und Startseiten', (tester) async {
    tester.view.physicalSize = const Size(412 * 3, 2400);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    stows.navBarMode.value = NavBarMode.on;
    stows.navBarCollapsed.value = false;
    NavSuppress.count.value = 0;

    final observer = NavTopObserver();
    final router = GoRouter(
      observers: [observer],
      initialLocation: '/home/start',
      routes: [
        GoRoute(path: RoutePaths.doc, builder: (_, _) => const Scaffold(body: Text('DOKUMENT'))),
        GoRoute(path: RoutePaths.home, builder: (_, _) => const Scaffold(body: Text('START'))),
      ],
    );
    await tester.pumpWidget(
      MaterialApp.router(
        routerConfig: router,
        builder: (_, child) => GlobalNav(router: router, observer: observer, child: child!),
      ),
    );
    await settle(tester);
    // Startseite: eigene Leiste, keine globale
    expect(find.text('START'), findsOneWidget);
    expect(find.byType(TopAdwaitaNavbar), findsNothing);

    // Dokument per push geöffnet (wie in der App): Leiste ist da
    unawaited_(router.push(RoutePaths.doc));
    await settle(tester);
    expect(find.text('DOKUMENT'), findsOneWidget);
    expect(find.byType(TopAdwaitaNavbar), findsOneWidget);

    // „Office“ ist kein Pull-down mehr: Tippen öffnet den zuletzt benutzten Bereich, die Auswahl
    // steht als einzelne Schaltflächen unter der Leiste (siehe office_tabs_test).
    await tester.tap(find.text('Office'));
    await settle(tester);
    expect(find.byKey(const Key('office-menu')), findsNothing);
    expect(router.routerDelegate.currentConfiguration.uri.path, '/home/${HomePage.documentsSubpage}');
    router.go('/home/start');
    await settle(tester);
    expect(find.byType(TopAdwaitaNavbar), findsNothing);

    // Dialog über dem Dokument ändert nichts, Dialog über der Startseite zeigt keine Leiste
    router.pop();
    await settle(tester);
    expect(find.byType(TopAdwaitaNavbar), findsNothing);
    final nav = router.routerDelegate.navigatorKey.currentState!;
    unawaited_(showDialog<void>(context: nav.context, builder: (_) => const AlertDialog(content: Text('DIALOG'))));
    await settle(tester);
    expect(find.text('DIALOG'), findsOneWidget);
    expect(find.byType(TopAdwaitaNavbar), findsNothing);
    nav.pop();
    await settle(tester);

    // Eigene Seite über der Startseite (wie Film-Details): Leiste ist da
    unawaited_(nav.push(MaterialPageRoute<void>(builder: (_) => const Scaffold(body: Text('DETAILS')))));
    await settle(tester);
    expect(find.text('DETAILS'), findsOneWidget);
    expect(find.byType(TopAdwaitaNavbar), findsOneWidget);

    // Einklappen (bei „An"), dauerhaft ignoriert es
    stows.navBarCollapsed.value = true;
    await settle(tester);
    expect(find.byType(TopAdwaitaNavbar), findsNothing);
    expect(find.text('DETAILS'), findsOneWidget);
    stows.navBarMode.value = NavBarMode.always;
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

    // Wechsel gesperrt, wenn Speichern misslingt; sonst zur Startseite des Reiters
    nav.pop();
    await settle(tester);
    unawaited_(router.push(RoutePaths.doc));
    await settle(tester);
    expect(find.text('DOKUMENT'), findsOneWidget);
    Future<bool> blocked() async => false;
    NavGuard.add(blocked);
    await tester.tap(find.byType(FilledButton).at(1));
    await settle(tester);
    expect(find.text('DOKUMENT'), findsOneWidget);
    NavGuard.remove(blocked);
    await tester.tap(find.byType(FilledButton).at(1));
    await settle(tester);
    expect(find.text('START'), findsOneWidget);
    expect(find.byType(TopAdwaitaNavbar), findsNothing);

    // Eigene Seite (Kino-Details) über der Startseite: ein Reiter der Leiste führt wirklich dorthin
    final nav2 = router.routerDelegate.navigatorKey.currentState!;
    unawaited_(nav2.push(MaterialPageRoute<void>(builder: (_) => const Scaffold(body: Text('DETAILS')))));
    await settle(tester);
    expect(find.text('DETAILS'), findsOneWidget);
    await tester.tap(find.byType(FilledButton).at(1));
    await settle(tester);
    expect(find.text('DETAILS'), findsNothing);
    expect(find.text('START'), findsOneWidget);

    // Aus: auch auf Unterseiten keine Leiste
    stows.navBarMode.value = NavBarMode.off;
    unawaited_(router.push(RoutePaths.doc));
    await settle(tester);
    expect(find.text('DOKUMENT'), findsOneWidget);
    expect(find.byType(TopAdwaitaNavbar), findsNothing);
  });
}

void unawaited_(Future<void> f) {}

void navBrowserTest() {
  testWidgets('Reiter „Browser“ öffnet den Browser und wird markiert', (tester) async {
    tester.view.physicalSize = const Size(412 * 3, 2400);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    stows.navBarMode.value = NavBarMode.on;
    stows.navBarCollapsed.value = false;
    NavSuppress.count.value = 0;
    federBrowserBuilder = (_) => const Scaffold(body: Text('BROWSER'));

    final observer = NavTopObserver();
    final router = GoRouter(
      observers: [observer],
      initialLocation: '/home/start',
      routes: [
        GoRoute(path: RoutePaths.doc, builder: (_, _) => const Scaffold(body: Text('DOKUMENT'))),
        GoRoute(path: RoutePaths.home, builder: (_, _) => const Scaffold(body: Text('START'))),
      ],
    );
    await tester.pumpWidget(
      MaterialApp.router(
        routerConfig: router,
        builder: (_, child) => GlobalNav(router: router, observer: observer, child: child!),
      ),
    );
    await settle(tester);
    // Leiste kommt über eine eigene Seite über der Startseite
    final nav = router.routerDelegate.navigatorKey.currentState!;
    unawaited_(nav.push(MaterialPageRoute<void>(builder: (_) => const Scaffold(body: Text('DETAILS')))));
    await settle(tester);
    expect(find.byType(TopAdwaitaNavbar), findsOneWidget);

    final buttons = find.byType(FilledButton);
    final browser = buttons.at(buttons.evaluate().length - 2); // vor „Einstellungen“
    await tester.tap(browser);
    await settle(tester);
    expect(find.text('BROWSER'), findsOneWidget);
    expect(observer.topPage?.settings.name, federBrowserRouteName);
  });
}
