import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:saber/data/dash/dash_layout.dart';
import 'package:saber/data/launcher/widget_host_api.dart';
import 'package:saber/pages/home/dash/dash_android_widget.dart';

void main() {
  const w = HostWidgetInfo(package: 'com.wetter', className: 'W', label: 'Stundenwetter', app: 'Wetter App', minW: 110, minH: 40);

  test('Suche findet nach App- und Widget-Name, leer findet alles', () {
    expect(w.matches(''), isTrue);
    expect(w.matches('  '), isTrue);
    expect(w.matches('stunden'), isTrue);
    expect(w.matches('WETTER APP'), isTrue);
    expect(w.matches('musik'), isFalse);
  });

  test('Widget-Info aus der Plattform-Karte, fehlende Felder sind leer', () {
    final i = HostWidgetInfo.fromMap({'package': 'a', 'class': 'b', 'label': 'c', 'app': 'd', 'minW': 10, 'minH': 20});
    expect((i.package, i.className, i.label, i.app, i.minW, i.minH), ('a', 'b', 'c', 'd', 10, 20));
    final e = HostWidgetInfo.fromMap({});
    expect((e.package, e.minW), ('', 0));
  });

  test('Widget-ID wird aus den Einstellungen der Kachel gelesen', () {
    const ok = DashItem(id: 'x', type: 'android_widget', x: 0, y: 0, w: 4, h: 3, settings: {androidWidgetIdKey: 12});
    const none = DashItem(id: 'x', type: 'android_widget', x: 0, y: 0, w: 4, h: 3);
    expect(androidWidgetId(ok), 12);
    expect(androidWidgetId(none), isNull);
  });

  testWidgets('Ohne gewähltes Widget (oder ohne Android) zeigt die Kachel einen Hinweis statt abzustürzen', (tester) async {
    const none = DashItem(id: 'x', type: 'android_widget', x: 0, y: 0, w: 4, h: 3);
    await tester.pumpWidget(const MaterialApp(home: Scaffold(body: SizedBox(width: 300, height: 200, child: AndroidWidgetTile(item: none, editing: false)))));
    expect(find.text('Kein Widget gewählt'), findsOneWidget);
  });
}
