import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/components/nav_bar_space.dart';

void main() {
  Future<(double, double)> pump(WidgetTester t, double bottom) async {
    var inner = -1.0;
    await t.pumpWidget(
      MaterialApp(
        home: MediaQuery(
          data: MediaQueryData(padding: EdgeInsets.only(bottom: bottom), viewPadding: EdgeInsets.only(bottom: bottom)),
          child: NavBarSpace(
            child: Builder(
              builder: (c) {
                inner = MediaQuery.paddingOf(c).bottom;
                return const SizedBox.expand();
              },
            ),
          ),
        ),
      ),
    );
    return (t.getSize(find.byKey(const Key('nav-bar-space'))).height, inner);
  }

  testWidgets('Tastenleiste bekommt eigenen Platz, Gestenlinie und echte Tasten nicht', (t) async {
    expect(await pump(t, 48), (48.0, 0.0));
    expect(await pump(t, 20), (0.0, 20.0));
    expect(await pump(t, 0), (0.0, 0.0));
  });
}
