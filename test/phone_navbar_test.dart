import 'package:saber/data/flavor_config.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:saber/data/routes.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/components/navbar/top_adwaita_navbar.dart';

/// Auf einem schmalen Handy (ca. 412 dp) müssen alle Reiter in der oberen
/// Leiste sichtbar und antippbar sein; nichts darf überlaufen.
void main() {
  setUpAll(() => FlavorConfig.setup());
  for (final width in [360.0, 412.0, 450.0]) {
    testWidgets('obere Leiste passt auf ${width.toInt()} dp', (tester) async {
      tester.view.physicalSize = Size(width * 3, 2400);
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);
      var tapped = -1;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Column(
              children: [
                TopAdwaitaNavbar(selectedIndex: 1, onDestinationSelected: (i) => tapped = i),
                const Expanded(child: SizedBox()),
              ],
            ),
          ),
        ),
      );
      expect(tester.takeException(), isNull);
      final buttons = find.byType(FilledButton);
      expect(buttons, findsNWidgets(10));
      for (var i = 0; i < 10; i++) {
        final r = tester.getRect(buttons.at(i));
        expect(r.left, greaterThanOrEqualTo(0), reason: 'Reiter $i links sichtbar');
        expect(r.right, lessThanOrEqualTo(width), reason: 'Reiter $i rechts sichtbar');
        expect(r.width, greaterThanOrEqualTo(22), reason: 'Reiter $i breit genug zum Tippen');
      }
      await tester.tap(buttons.at(9));
      expect(tapped, HomeRoutes.routes.length - 1); // Einstellungen (Office öffnet direkt die Ablage)
    });
  }
}
