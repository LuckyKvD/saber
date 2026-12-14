import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/pages/games/die3d.dart';

void main() {
  testWidgets('3D-Würfel zeichnet in Ruhe und beim Wurf ohne Fehler', (t) async {
    for (final rolling in [true, false]) {
      await t.pumpWidget(MaterialApp(home: Center(child: Die3D(value: 5, size: 80, rolling: rolling, color: Colors.red, ring: true))));
      await t.pump(const Duration(milliseconds: 300));
      expect(find.byKey(const Key('die3d')), findsOneWidget);
    }
    await t.pumpWidget(MaterialApp(home: Center(child: Die3D(value: 2, size: 80, rolling: false, color: Colors.red))));
    await t.pump(const Duration(milliseconds: 700));
    expect(t.takeException(), isNull);
  });
}
