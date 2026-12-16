import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/components/settings/network_tile.dart';
import 'package:saber/components/settings/watchdog_tile.dart';
import 'package:saber/data/flavor_config.dart';

void main() {
  setUpAll(FlavorConfig.setupFromEnvironment);

  // Fängt „Hier ist etwas schiefgegangen“: die Kacheln müssen im echten Theme ohne Fehler zeichnen.
  testWidgets('Netzwerk- und Wächter-Kachel zeichnen ohne Fehler', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: Column(children: [NetworkSettingsTile(), WatchdogSettingsTile()]),
          ),
        ),
      ),
    );
    await tester.pump();
    expect(tester.takeException(), isNull);
    expect(find.byKey(const Key('settings-net-datasaver')), findsOneWidget);
    expect(find.byKey(const Key('settings-net-mobile')), findsOneWidget);
    expect(find.byKey(const Key('settings-net-roaming')), findsOneWidget);
    expect(find.byKey(const Key('settings-watchdog')), findsOneWidget);
  });
}
