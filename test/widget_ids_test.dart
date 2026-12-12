import 'package:flutter_test/flutter_test.dart';
import 'package:saber/data/dash/dash_defaults.dart';
import 'package:saber/data/dash/dash_layout.dart';
import 'package:saber/data/dash/widget_ids.dart';

void main() {
  DashItem item(String type, [Map<String, dynamic> s = const {}]) => DashItem(id: '$type-1', type: type, x: 0, y: 0, w: 4, h: 3, settings: s);

  test('Verwendete IDs: eigene Kachel und Seiten im Wechsel-Widget, über alle Layouts', () {
    final a = DashLayout(cols: 8, items: [
      item(DashTypes.androidWidget, {'appWidgetId': 5}),
      item(DashTypes.mail),
    ]);
    final b = DashLayout(cols: 4, items: [
      item(DashTypes.wechsel, {
        'android': [
          {'id': 7, 'label': 'X'},
          {'id': 'kaputt'},
          'nix',
        ],
      }),
      item(DashTypes.androidWidget),
    ]);
    expect(WidgetIds.referenced([a, b]), {5, 7});
    expect(WidgetIds.referenced(const []), isEmpty);
  });

  test('Freizugebende IDs: vergeben, aber nirgends mehr verwendet', () {
    expect(WidgetIds.stale([3, 5, 7, 7], {5}), [3, 7]);
    expect(WidgetIds.stale(const [], {5}), isEmpty);
    expect(WidgetIds.stale([5], {5}), isEmpty);
  });

  test('Speichern und Lesen; kaputte Daten sind leer', () {
    expect(WidgetIds.parse(WidgetIds.encode([9, 3, 3])), [3, 9]);
    expect(WidgetIds.parse(''), isEmpty);
    expect(WidgetIds.parse('{kaputt'), isEmpty);
    expect(WidgetIds.parse('{"a":1}'), isEmpty);
  });
}
