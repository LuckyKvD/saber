import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/components/scroll_actions.dart';

void main() {
  testWidgets('Viele Knöpfe auf schmalem Gerät: letzter Knopf bleibt sichtbar, Rest ist schiebbar', (t) async {
    t.view.physicalSize = const Size(400, 800);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(
      MaterialApp(
        home: Scaffold(
          appBar: AppBar(
            title: const Text('Titel'),
            actions: [
              ScrollActions(children: [
                for (var i = 0; i < 12; i++) IconButton(key: Key('b$i'), icon: const Icon(Icons.star), onPressed: () {}),
                IconButton(key: const Key('last'), icon: const Icon(Icons.more_vert), onPressed: () {}),
              ]),
            ],
          ),
        ),
      ),
    );
    final last = t.getRect(find.byKey(const Key('last')));
    expect(last.right <= 400, isTrue, reason: 'Das ⋮-Menü muss im Bild stehen');
    expect(t.getRect(find.byKey(const Key('b0'))).left < 0, isTrue, reason: 'Der Anfang liegt links außerhalb');
    await t.drag(find.byKey(const Key('scroll-actions')), const Offset(600, 0));
    await t.pump();
    expect(t.getRect(find.byKey(const Key('b0'))).left >= 0, isTrue);
    expect(t.takeException(), isNull);
  });
}
