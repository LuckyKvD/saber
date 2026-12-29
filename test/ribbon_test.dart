import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/components/ribbon.dart';
import 'package:saber/data/open_docs.dart';

void main() {
  testWidgets('Menüband: Reiter wechseln, Gruppe und ganzes Band einklappen', (tester) async {
    var taps = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Ribbon(
            id: 'test',
            tabs: [
              RibbonTab('Start', [
                RibbonGroup('Zeichen', [
                  [ribbonAction(Icons.format_bold, 'Fett', () => taps++)],
                ]),
              ]),
              RibbonTab('Ansicht', [
                RibbonGroup('Zoom', [
                  [ribbonAction(Icons.zoom_in, 'Größer', () {})],
                ]),
              ]),
            ],
          ),
        ),
      ),
    );
    await tester.tap(find.text('Fett'));
    expect(taps, 1);
    await tester.tap(find.text('Zeichen'));
    await tester.pump();
    expect(find.text('Fett'), findsNothing);
    await tester.tap(find.text('Zeichen ▸'));
    await tester.pump();
    await tester.tap(find.byKey(const Key('ribbon-tab-Ansicht')));
    await tester.pump();
    expect(find.text('Größer'), findsOneWidget);
    await tester.tap(find.byKey(const Key('ribbon-collapse')));
    await tester.pump();
    expect(find.text('Größer'), findsNothing);
    await tester.tap(find.byKey(const Key('ribbon-tab-Start')));
    await tester.pump();
    expect(find.text('Fett'), findsOneWidget);
  });

  test('Offene Dateien: ohne Doppelte, höchstens acht, Schließen liefert den Nachbarn', () {
    OpenDocs.files.clear();
    for (var i = 0; i < 10; i++) {
      OpenDocs.add('/x/$i', sheet: false);
    }
    OpenDocs.add('/x/9', sheet: false);
    expect(OpenDocs.files.length, OpenDocs.max);
    expect(OpenDocs.remove('/x/5', sheet: false)?.path, '/x/6');
    expect(OpenDocs.remove('/x/9', sheet: false)?.path, '/x/8');
    OpenDocs.files.clear();
  });
}
