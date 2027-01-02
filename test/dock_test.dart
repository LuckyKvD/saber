import 'dart:math' as math;
import 'dart:convert';

import 'package:saber/components/theming/feder_palette.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/components/dock/button_scale.dart';
import 'package:saber/components/dock/feder_dock.dart';
import 'package:saber/components/pip_windows.dart';
import 'package:saber/components/weather/weather_detail.dart';
import 'package:saber/data/flavor_config.dart';
import 'package:saber/data/kino/kino_player_service.dart';
import 'package:saber/data/launcher/launcher_api.dart';
import 'package:saber/data/prefs.dart';
import 'package:saber/data/weather/weather_service.dart';
import 'package:saber/pages/home/dash/dash_extra.dart';
import 'package:saber/pages/home/dash/dash_host.dart';

String _forecastJson() {
  final start = DateTime.now();
  final first = DateTime(start.year, start.month, start.day);
  String iso(DateTime d) => '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}T${d.hour.toString().padLeft(2, '0')}:00';
  final times = [for (var i = 0; i < 24 * 15; i++) iso(first.add(Duration(hours: i)))];
  return jsonEncode({
    'current': {'weather_code': 2, 'temperature_2m': 7.4},
    'hourly': {
      'time': times,
      'temperature_2m': [for (var i = 0; i < times.length; i++) 5.0 + (i % 24) / 4],
      'weather_code': [for (var i = 0; i < times.length; i++) i % 24 < 12 ? 3 : 61],
      'precipitation_probability': [for (var i = 0; i < times.length; i++) i % 24 < 12 ? 10 : 60],
    },
    'daily': {
      'precipitation_probability_max': [60],
    },
  });
}

/// Bildschirm, wie ihn auch MediaQuery sieht (die Oberflächengröße allein ändert ihn nicht).
void screen(WidgetTester tester, Size size) {
  tester.view
    ..devicePixelRatio = 1
    ..physicalSize = size;
  addTearDown(tester.view.reset);
}

void main() {
  captureTests();
  setUpAll(FlavorConfig.setupFromEnvironment);
  // Die bisherigen Tests gelten der Seitenleiste.
  setUp(() => stows.dockBottom.value = false);

  tearDown(() {
    FederDock.uninstall();
    FederPip.closeAll();
    stows.dockBubbles.value = false;
    stows.dockPinOther.value = false;
    stows.dockPinDash.value = true;
    stows.dockBubblePos.value = '';
    stows.dockBubbleGroup.value = false;
    stows.dockLeft.value = false;
    stows.dockApps.value = '';
    FederDock.page.value = 0;
    stows.dockPhoneWindows.value = false;
    stows.dockWindowOrder.value = '';
    stows.dockWindowsOff.value = '';
    LauncherApi.apps.value = const [];
    stows.dockBottom.value = false;
    stows.dragon.value = true;
    Weather.instance.home = null;
  });

  Future<void> pumpApp(WidgetTester tester, [Size size = const Size(900, 800)]) async {
    await tester.binding.setSurfaceSize(size);
    addTearDown(() => tester.binding.setSurfaceSize(null));
    FederPip.testBuilders = {for (final k in PipKind.values) k: (_) => Center(child: Text('Inhalt ${k.name}'))};
    addTearDown(() => FederPip.testBuilders = null);
    await tester.pumpWidget(MaterialApp(navigatorKey: kinoNavigatorKey, builder: (_, child) => DockSpace(child: child!), home: const Scaffold(body: Text('Seite darunter'))));
    expect(FederDock.install(), isTrue);
    await tester.pump();
  }

  testWidgets('Knopfleiste: Figuren-Knopf schaltet die laufenden Figuren ein und aus', (tester) async {
    await pumpApp(tester);
    await tester.tap(find.byKey(const Key('dock-handle')));
    await tester.pumpAndSettle();
    expect(stows.dragon.value, isTrue);
    await tester.tap(find.byKey(const Key('dock-figures')));
    await tester.pump();
    expect(stows.dragon.value, isFalse);
    await tester.tap(find.byKey(const Key('dock-figures')));
    await tester.pump();
    expect(stows.dragon.value, isTrue);
  });

  testWidgets('Einzeln abgeschaltete Fenster verlieren ihren Knopf und werden geschlossen', (tester) async {
    await pumpApp(tester);
    stows.dockBubbles.value = true;
    await tester.pump();
    FederPip.open(PipKind.weather);
    await tester.pump(const Duration(milliseconds: 50));

    FederDock.setWindowShown(PipKind.weather, false);
    await tester.pump();
    expect(FederPip.isOpen(PipKind.weather), isFalse);
    expect(find.byKey(const Key('dock-bubble-weather')), findsNothing);
    expect(find.byKey(const Key('dock-bubble-mail')), findsOneWidget);
    expect(FederDock.shownWindows.length, PipKind.values.length - 1);

    FederDock.setWindowShown(PipKind.weather, true);
    await tester.pump();
    expect(find.byKey(const Key('dock-bubble-weather')), findsOneWidget);
    expect(stows.dockWindowsOff.value, isEmpty);
  });

  testWidgets('Schwebende Taste „Schnellnotiz“ öffnet das Notiz-Fenster', (tester) async {
    await pumpApp(tester);
    expect(PipKind.note.prefix, 'notepip');
    expect(PipKind.note.title, 'Schnellnotiz');
    stows.dockBubbles.value = true;
    await tester.pump();
    await tester.tap(find.byKey(const Key('dock-bubble-note')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    expect(find.byKey(const Key('notepip-window')), findsOneWidget);
    expect(find.text('Inhalt note'), findsOneWidget);
    await tester.tap(find.byKey(const Key('notepip-close')));
    await tester.pump();
    expect(FederPip.isOpen(PipKind.note), isFalse);
  });

  testWidgets('Knopfleiste: Griff lang drücken und über die Mitte ziehen legt sie an den linken Rand', (tester) async {
    await pumpApp(tester);
    final g = await tester.startGesture(tester.getCenter(find.byKey(const Key('dock-handle'))));
    await tester.pump(const Duration(milliseconds: 700));
    await g.moveTo(const Offset(450, 300));
    await g.moveTo(const Offset(40, 300));
    await g.up();
    await tester.pumpAndSettle();
    expect(stows.dockLeft.value, isTrue);
    // Eingefahren: Leiste liegt links außerhalb, der Griff am linken Rand.
    expect(tester.getTopLeft(find.byKey(const Key('dock-handle'))).dx, lessThan(60));
    await tester.tap(find.byKey(const Key('dock-handle')));
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(find.byKey(const Key('dock-panel'))).dx, lessThan(5));
  });

  testWidgets('Knopfleiste: Griff fährt aus und ein, Nadel hält sie, Startseite hält Platz frei', (tester) async {
    await pumpApp(tester);
    // Eingefahren: Knöpfe außerhalb des Bildschirms, nur der Griff ist da.
    expect(find.byKey(const Key('dock-handle')), findsOneWidget);
    expect(tester.getTopLeft(find.byKey(const Key('dock-panel'))).dx, greaterThanOrEqualTo(900));

    await tester.tap(find.byKey(const Key('dock-handle')));
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(find.byKey(const Key('dock-panel'))).dx, lessThan(900));

    // Knöpfe sind halb so groß wie vorher (32).
    final apps = tester.getSize(find.descendant(of: find.byKey(const Key('dock-apps')), matching: find.byType(Container)).first);
    expect(apps.width, lessThanOrEqualTo(38.4 + 0.1));

    await tester.tap(find.byKey(const Key('dock-handle')));
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(find.byKey(const Key('dock-panel'))).dx, greaterThanOrEqualTo(900));

    // Wischen nach links zieht sie heraus.
    await tester.fling(find.byKey(const Key('dock-handle')), const Offset(-120, 0), 800);
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(find.byKey(const Key('dock-panel'))).dx, lessThan(900));

    // Anheften (außerhalb der Startseite): bleibt ausgefahren, auch nach Druck auf den Griff.
    await tester.tap(find.byKey(const Key('dock-pin')));
    await tester.pump();
    expect(FederDock.pinned, isTrue);
    await tester.tap(find.byKey(const Key('dock-handle')));
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(find.byKey(const Key('dock-panel'))).dx, lessThan(900));

    // Auf der Startseite gilt eine eigene Nadel (Standard: angeheftet); die Widgets rücken dafür nicht ein.
    FederDock.dashboard(true);
    expect(FederDock.pinned, isTrue);
    FederDock.dashboard(false);
    expect(FederDock.pinned, isTrue);
  });

  testWidgets('Dock: Ecke holt es hoch, Nadel gibt ihm eigenen Platz, bei Video nur die Ecke', (tester) async {
    stows.dockBottom.value = true;
    await pumpApp(tester);
    final page = find.byType(Scaffold).first;
    expect(find.byKey(const Key('dock-panel')), findsNothing);
    expect(tester.getBottomRight(find.byKey(const Key('dock-handle'))).dx, greaterThan(850));

    await tester.tap(find.byKey(const Key('dock-handle')));
    await tester.pumpAndSettle();
    expect(tester.getBottomLeft(find.byKey(const Key('dock-panel'))).dy, moreOrLessEquals(800));
    // Darübergelegt: die Seite behält ihre Höhe.
    expect(tester.getSize(page).height, 800);

    await tester.tap(find.byKey(const Key('dock-pin')));
    await tester.pumpAndSettle();
    expect(FederDock.pinned, isTrue);
    expect(find.byKey(const Key('dock-handle')), findsNothing);
    final bar = tester.getSize(find.byKey(const Key('dock-panel')));
    expect(tester.getSize(page).height, moreOrLessEquals(800 - bar.height));

    // Video oder Spiel: Platz zurück, Ecke bleibt und holt das Dock trotzdem.
    FederDock.suppress();
    await tester.pumpAndSettle();
    expect(tester.getSize(page).height, 800);
    expect(find.byKey(const Key('dock-panel')), findsNothing);
    await tester.tap(find.byKey(const Key('dock-handle')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('dock-panel')), findsOneWidget);
    FederDock.release();
    await tester.pumpAndSettle();
    expect(tester.getSize(page).height, lessThan(800));
  });

  testWidgets('Dock: Ecke lang drücken und über die Mitte ziehen legt sie nach links', (tester) async {
    stows.dockBottom.value = true;
    await pumpApp(tester);
    final g = await tester.startGesture(tester.getCenter(find.byKey(const Key('dock-handle'))));
    await tester.pump(const Duration(milliseconds: 700));
    await g.moveTo(const Offset(40, 780));
    await g.up();
    await tester.pumpAndSettle();
    expect(stows.dockLeft.value, isTrue);
    expect(tester.getTopLeft(find.byKey(const Key('dock-handle'))).dx, lessThan(60));
  });

  testWidgets('Großes Gerät: Feders Knöpfe oben, eigene Apps unten mit Zahl', (tester) async {
    screen(tester, const Size(600, 960));
    stows.dockBottom.value = true;
    addTearDown(() => LauncherApi.badges.value = const {});
    await pumpApp(tester, const Size(600, 960));
    final apps = [for (var i = 0; i < 8; i++) LauncherApp(package: 'a.b$i', cls: 'Main', label: 'App $i', profile: 0, work: false)];
    LauncherApi.apps.value = apps;
    stows.dockApps.value = jsonEncode([for (final a in apps) a.key]);
    LauncherApi.badges.value = {'a.b7': 3};
    await tester.tap(find.byKey(const Key('dock-handle')));
    await tester.pumpAndSettle();
    final upper = tester.getCenter(find.byKey(const Key('dock-window-mail'))).dy;
    for (final a in apps) {
      expect(find.byKey(Key('dock-app-${a.key}')), findsOneWidget);
    }
    expect(tester.getCenter(find.byKey(Key('dock-app-${apps.last.key}'))).dy, greaterThan(upper));
    expect(tester.getCenter(find.byKey(const Key('dock-camera'))).dy, moreOrLessEquals(upper));
    // Am App-Symbol und als Summe am Favoriten-Knopf.
    expect(find.text('3'), findsNWidgets(2));
  });

  testWidgets('Handy: ist die erste Seite voll, holt Wischen die weiteren Apps', (tester) async {
    screen(tester, const Size(412, 900));
    stows.dockBottom.value = true;
    await pumpApp(tester, const Size(412, 900));
    final apps = [for (var i = 0; i < 12; i++) LauncherApp(package: 'a.b$i', cls: 'Main', label: 'App $i', profile: 0, work: false)];
    LauncherApi.apps.value = apps;
    stows.dockApps.value = jsonEncode([for (final a in apps) a.key]);
    await tester.tap(find.byKey(const Key('dock-handle')));
    await tester.pumpAndSettle();
    final last = find.byKey(Key('dock-app-${apps.last.key}'));
    expect(last, findsNothing);
    await tester.fling(find.byKey(const Key('dock-pages')), const Offset(-200, 0), 1000);
    await tester.pumpAndSettle();
    expect(last, findsOneWidget);
    // Die Reihe mit Feders Knöpfen bleibt beim Wischen stehen.
    expect(find.byKey(const Key('dock-camera')), findsOneWidget);
    await tester.fling(find.byKey(const Key('dock-pages')), const Offset(200, 0), 1000);
    await tester.pumpAndSettle();
    expect(last, findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Dock unten: Schalter unten links, Fenster-Knöpfe lassen sich umordnen', (tester) async {
    screen(tester, const Size(600, 960));
    stows.dockBottom.value = true;
    addTearDown(() => stows.dockOrder.value = '');
    await pumpApp(tester, const Size(600, 960));
    await tester.tap(find.byKey(const Key('dock-handle')));
    await tester.pumpAndSettle();
    final top = tester.getCenter(find.byKey(const Key('dock-window-mail'))).dy;
    // Nadel, „Nicht stören“ und Figuren: unten links nebeneinander.
    var left = 0.0;
    for (final k in ['dock-pin', 'dock-dnd', 'dock-figures']) {
      final c = tester.getCenter(find.byKey(Key(k)));
      expect(c.dy, greaterThan(top));
      expect(c.dx, greaterThan(left));
      expect(c.dx, lessThan(150));
      left = c.dx;
    }
    final g = await tester.startGesture(tester.getCenter(find.byKey(const Key('dock-camera'))));
    await tester.pump(const Duration(milliseconds: 700));
    await g.moveTo(tester.getCenter(find.byKey(const Key('dock-window-mail'))));
    await tester.pump();
    await g.up();
    await tester.pumpAndSettle();
    expect(tester.getCenter(find.byKey(const Key('dock-camera'))).dy, moreOrLessEquals(top));
    expect(stows.dockOrder.value, contains('win:mail'));
    expect(tester.takeException(), isNull);
  });

  testWidgets('Großes Gerät: die Fenster-Knöpfe stehen fest im Dock, ohne Plus', (tester) async {
    stows.dockBottom.value = true;
    await pumpApp(tester);
    await tester.tap(find.byKey(const Key('dock-handle')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('dock-plus')), findsNothing);
    for (final k in PipKind.values) {
      expect(find.byKey(Key('dock-window-${k.name}')), findsOneWidget);
      expect(find.byKey(Key('dock-bubble-${k.name}')), findsNothing);
    }
    // Der Browser steht oben in der Reihe der Fenster.
    expect(tester.getCenter(find.byKey(const Key('dock-window-browser'))).dy, tester.getCenter(find.byKey(const Key('dock-window-mail'))).dy);
    expect(tester.getCenter(find.byKey(const Key('dock-window-ai'))).dy, tester.getCenter(find.byKey(const Key('dock-window-mail'))).dy);
    await tester.tap(find.byKey(const Key('dock-window-calendar')));
    await tester.pump(const Duration(milliseconds: 50));
    expect(FederPip.isOpen(PipKind.calendar), isTrue);
  });

  testWidgets('Dock unten: eigene Apps hinzufügen und wieder herausnehmen', (tester) async {
    stows.dockBottom.value = true;
    await pumpApp(tester);
    const app = LauncherApp(package: 'a.b', cls: 'Main', label: 'Beispiel', profile: 0, work: false);
    LauncherApi.apps.value = [app];
    await tester.tap(find.byKey(const Key('dock-handle')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('dock-app-add')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(Key('dock-pick-${app.key}')));
    await tester.pumpAndSettle();
    await tester.tapAt(const Offset(10, 10));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('dock-handle')));
    await tester.pumpAndSettle();
    expect(find.byKey(Key('dock-app-${app.key}')), findsOneWidget);
    await tester.longPress(find.byKey(Key('dock-app-${app.key}')));
    await tester.pumpAndSettle();
    // Auf großen Geräten startet das Menü die App auch im Fenster.
    expect(find.byKey(const Key('app-window')), findsOneWidget);
    await tester.tap(find.byKey(const Key('app-remove')));
    await tester.pumpAndSettle();
    expect(stows.dockApps.value, '');
  });

  testWidgets('Handy: Fenster-Knöpfe nach Wahl im Dock; Apps lassen sich verschieben', (tester) async {
    screen(tester, const Size(500, 900));
    stows.dockBottom.value = true;
    stows.dockPhoneWindows.value = true;
    stows.dockBubbles.value = true;
    await pumpApp(tester, const Size(500, 900));
    const a = LauncherApp(package: 'a.b', cls: 'Main', label: 'Beispiel', profile: 0, work: false);
    const b = LauncherApp(package: 'a.c', cls: 'Main', label: 'Zweite', profile: 0, work: false);
    LauncherApi.apps.value = [a, b];
    stows.dockApps.value = jsonEncode([a.key, b.key]);
    await tester.tap(find.byKey(const Key('dock-handle')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('dock-window-mail')), findsOneWidget);
    expect(find.byKey(const Key('dock-bubble-mail')), findsNothing);
    final g = await tester.startGesture(tester.getCenter(find.byKey(Key('dock-app-${a.key}'))));
    await tester.pump(const Duration(milliseconds: 700));
    await g.moveTo(tester.getCenter(find.byKey(Key('dock-app-${b.key}'))));
    await tester.pump();
    await g.up();
    await tester.pumpAndSettle();
    expect(
      tester.getCenter(find.byKey(Key('dock-app-${a.key}'))).dx,
      greaterThan(tester.getCenter(find.byKey(Key('dock-app-${b.key}'))).dx),
    );
    expect(stows.dockOrder.value, contains('app:'));
  });

  testWidgets('Plus zeigt alle Fenster-Knöpfe; Antippen öffnet das Fenster, Ziehen verschiebt den Knopf', (tester) async {
    await pumpApp(tester);
    await tester.tap(find.byKey(const Key('dock-handle')));
    await tester.pumpAndSettle();
    for (final k in PipKind.values) {
      expect(find.byKey(Key('dock-bubble-${k.name}')), findsNothing);
    }
    await tester.tap(find.byKey(const Key('dock-plus')));
    await tester.pump();
    for (final k in PipKind.values) {
      expect(find.byKey(Key('dock-bubble-${k.name}')), findsOneWidget);
      final u = 32.0 * federButtonScale(const Size(900, 800));
      expect(tester.getSize(find.byKey(Key('dock-bubble-${k.name}'))), Size(u, u));
    }

    await tester.tap(find.byKey(const Key('dock-bubble-calendar')));
    await tester.pump(const Duration(milliseconds: 50));
    expect(FederPip.isOpen(PipKind.calendar), isTrue);
    expect(find.text('Inhalt calendar'), findsOneWidget);
    await tester.tap(find.byKey(const Key('dock-bubble-calendar')));
    await tester.pump();
    expect(FederPip.isOpen(PipKind.calendar), isFalse);

    final before = tester.getTopLeft(find.byKey(const Key('dock-bubble-tasks')));
    await tester.drag(find.byKey(const Key('dock-bubble-tasks')), const Offset(-100, 60));
    await tester.pump();
    final after = tester.getTopLeft(find.byKey(const Key('dock-bubble-tasks')));
    expect(after.dx, lessThan(before.dx - 20));
    expect(stows.dockBubblePos.value, isNotEmpty);

    // Lang drücken: alle wandern zusammen.
    await tester.longPress(find.byKey(const Key('dock-bubble-mail')));
    await tester.pump();
    expect(stows.dockBubbleGroup.value, isTrue);
    final m0 = tester.getTopLeft(find.byKey(const Key('dock-bubble-mail')));
    final c0 = tester.getTopLeft(find.byKey(const Key('dock-bubble-contacts')));
    await tester.drag(find.byKey(const Key('dock-bubble-mail')), const Offset(-60, 40));
    await tester.pump();
    final m1 = tester.getTopLeft(find.byKey(const Key('dock-bubble-mail')));
    final c1 = tester.getTopLeft(find.byKey(const Key('dock-bubble-contacts')));
    expect(m1.dx, lessThan(m0.dx - 10));
    expect(c1.dx, lessThan(c0.dx - 10));
    // Beim Loslassen rasten alle auf eigene Gitterzellen ein: keine zwei an derselben Stelle.
    final spots = {for (final k in PipKind.values) tester.getTopLeft(find.byKey(Key('dock-bubble-${k.name}')))};
    expect(spots.length, PipKind.values.length);
    stows.dockBubbleGroup.value = false;

    // Plus schaltet sie wieder aus.
    await tester.tap(find.byKey(const Key('dock-plus')));
    await tester.pump();
    expect(find.byKey(const Key('dock-bubble-mail')), findsNothing);
  });

  testWidgets('Wetter: eine Zeile hoch zeigt heute und drei Tage, Antippen öffnet das große Fenster, X schließt es', (tester) async {
    await tester.binding.setSurfaceSize(const Size(900, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    Weather.instance.home = WxForecast.parse(_forecastJson(), DateTime.now());
    expect(Weather.instance.home, isNotNull);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Center(child: SizedBox(width: 200, height: 80, child: DashWetterCard(size: const DashSize(2, 1)))),
        ),
      ),
    );
    await tester.pump();
    expect(find.byKey(const Key('dash-wetter')), findsOneWidget);
    // Heute plus drei Folgetage: je ein Regenwert.
    expect(find.textContaining('💧'), findsNWidgets(4));

    await tester.tap(find.byKey(const Key('wetter-tap')));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byKey(const Key('weather-detail')), findsOneWidget);
    expect(find.byKey(const Key('weather-hours')), findsOneWidget);
    expect(find.textContaining('Die nächsten 14 Tage'), findsOneWidget);

    await tester.tap(find.byKey(const Key('weather-close')));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byKey(const Key('weather-detail')), findsNothing);
  });

  testWidgets('Wetter-Fenster klappt einen Tag in Stunden auf', (tester) async {
    await tester.binding.setSurfaceSize(const Size(900, 1200));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final f = WxForecast.parse(_forecastJson(), DateTime.now())!;
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: WeatherDetail(forecast: f))));
    await tester.pump();
    final tomorrow = DateTime.now().add(const Duration(days: 1));
    final key = Key('weather-day-${tomorrow.month}-${tomorrow.day}');
    await tester.scrollUntilVisible(find.byKey(key), 200, scrollable: find.byType(Scrollable).first);
    await tester.tap(find.byKey(key));
    await tester.pumpAndSettle();
    // Die Stundenliste ist lazy: die ersten Stunden des Tages sind sichtbar.
    expect(find.descendant(of: find.byKey(key), matching: find.text('01:00')), findsOneWidget);
  });
}

void captureTests() {
  testWidgets('Mikrofon-Knopf: Erfassungsmenü mit Sprachnotiz, Termin, Aufgabe, Kontakt', (tester) async {
    await tester.binding.setSurfaceSize(const Size(900, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(MaterialApp(navigatorKey: kinoNavigatorKey, home: const Scaffold(body: Text('Seite darunter'))));
    expect(FederDock.install(), isTrue);
    await tester.pump();
    await tester.tap(find.byKey(const Key('dock-handle')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('dock-voice')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('cap-note')), findsOneWidget);
    expect(find.byKey(const Key('cap-event')), findsOneWidget);
    expect(find.byKey(const Key('cap-task')), findsOneWidget);
    expect(find.byKey(const Key('cap-contact')), findsOneWidget);
    FederDock.uninstall();
  });

  test('Farbmischungen: eindeutig, erkennbar und lesbar', () {
    double contrast(Color a, Color b) {
      final x = a.computeLuminance(), y = b.computeLuminance();
      return (math.max(x, y) + 0.05) / (math.min(x, y) + 0.05);
    }

    expect({for (final p in FederPalette.all) p.id}.length, FederPalette.all.length);
    final fixed = FederPalette.all.where((p) => p.fixed).toList();
    expect(fixed.length, 9);
    for (final p in fixed) {
      final s = p.light;
      expect(FederPalette.of(s)?.id, p.id);
      for (final (a, b) in [(s.onSurface, s.surface), (s.onSurfaceVariant, s.surface), (s.onPrimary, s.primary), (p.accent, p.bar), (const Color(0xFFD9DFEA), p.bar)]) {
        expect(contrast(a, b), greaterThan(4.4), reason: p.id);
      }
    }
  });

  test('Feder-Stil der Symbole folgt der Farbmischung', () {
    final before = stows.federPalette.value;
    addTearDown(() => stows.federPalette.value = before);
    stows.federPalette.value = 'bernstein';
    expect(LauncherApi.iconStyle('feder'), {'pack': 'feder', 'ground': 0xFF1E1E1E, 'ink': 0xFFFBBF24});
    expect(LauncherApi.iconStyle(''), {'pack': ''});
  });
}
