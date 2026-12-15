import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/components/dock/feder_dock.dart';
import 'package:saber/components/pip_windows.dart';
import 'package:saber/components/weather/weather_detail.dart';
import 'package:saber/data/flavor_config.dart';
import 'package:saber/data/kino/kino_player_service.dart';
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

void main() {
  setUpAll(FlavorConfig.setupFromEnvironment);

  tearDown(() {
    FederDock.uninstall();
    FederPip.closeAll();
    stows.dockBubbles.value = false;
    stows.dockPinOther.value = false;
    stows.dockPinDash.value = true;
    stows.dockBubblePos.value = '';
    Weather.instance.home = null;
  });

  Future<void> pumpApp(WidgetTester tester) async {
    await tester.binding.setSurfaceSize(const Size(900, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    FederPip.testBuilders = {for (final k in PipKind.values) k: (_) => Center(child: Text('Inhalt ${k.name}'))};
    addTearDown(() => FederPip.testBuilders = null);
    await tester.pumpWidget(MaterialApp(navigatorKey: kinoNavigatorKey, home: const Scaffold(body: Text('Seite darunter'))));
    expect(FederDock.install(), isTrue);
    await tester.pump();
  }

  testWidgets('Knopfleiste: Griff fährt aus und ein, Nadel hält sie, Startseite hält Platz frei', (tester) async {
    await pumpApp(tester);
    // Eingefahren: Knöpfe außerhalb des Bildschirms, nur der Griff ist da.
    expect(find.byKey(const Key('dock-handle')), findsOneWidget);
    expect(tester.getTopLeft(find.byKey(const Key('dock-panel'))).dx, greaterThanOrEqualTo(900));

    await tester.tap(find.byKey(const Key('dock-handle')));
    await tester.pump(const Duration(milliseconds: 400));
    expect(tester.getTopLeft(find.byKey(const Key('dock-panel'))).dx, lessThan(900));

    // Knöpfe sind halb so groß wie vorher (32).
    final apps = tester.getSize(find.descendant(of: find.byKey(const Key('dock-apps')), matching: find.byType(Container)).first);
    expect(apps.width, lessThanOrEqualTo(38));

    await tester.tap(find.byKey(const Key('dock-handle')));
    await tester.pump(const Duration(milliseconds: 400));
    expect(tester.getTopLeft(find.byKey(const Key('dock-panel'))).dx, greaterThanOrEqualTo(900));

    // Wischen nach links zieht sie heraus.
    await tester.fling(find.byKey(const Key('dock-handle')), const Offset(-120, 0), 800);
    await tester.pump(const Duration(milliseconds: 400));
    expect(tester.getTopLeft(find.byKey(const Key('dock-panel'))).dx, lessThan(900));

    // Anheften (außerhalb der Startseite): bleibt ausgefahren, auch nach Druck auf den Griff.
    await tester.tap(find.byKey(const Key('dock-pin')));
    await tester.pump();
    expect(FederDock.pinned, isTrue);
    expect(FederDock.reserve.value, 0);
    await tester.tap(find.byKey(const Key('dock-handle')));
    await tester.pump(const Duration(milliseconds: 400));
    expect(tester.getTopLeft(find.byKey(const Key('dock-panel'))).dx, lessThan(900));

    // Auf der Startseite gilt eine eigene Nadel (Standard: angeheftet) und der Platz rechts wird freigehalten.
    FederDock.dashboard(true);
    expect(FederDock.pinned, isTrue);
    expect(FederDock.reserve.value, greaterThan(40));
    FederDock.dashboard(false);
    expect(FederDock.reserve.value, 0);
  });

  testWidgets('Plus zeigt vier Fenster-Knöpfe; Antippen öffnet das Fenster, Ziehen verschiebt den Knopf', (tester) async {
    await pumpApp(tester);
    await tester.tap(find.byKey(const Key('dock-handle')));
    await tester.pump(const Duration(milliseconds: 400));
    for (final k in PipKind.values) {
      expect(find.byKey(Key('dock-bubble-${k.name}')), findsNothing);
    }
    await tester.tap(find.byKey(const Key('dock-plus')));
    await tester.pump();
    for (final k in PipKind.values) {
      expect(find.byKey(Key('dock-bubble-${k.name}')), findsOneWidget);
      expect(tester.getSize(find.byKey(Key('dock-bubble-${k.name}'))), const Size(32, 32));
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
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('13:00'), findsWidgets);
  });
}
