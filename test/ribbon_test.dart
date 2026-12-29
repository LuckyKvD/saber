import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/components/open_docs_bar.dart';
import 'package:saber/components/ribbon.dart';
import 'package:saber/data/ablage/edit_sessions.dart';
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
    OpenDocs.clear();
    for (var i = 0; i < 10; i++) {
      OpenDocs.add('/x/$i', sheet: false);
    }
    OpenDocs.add('/x/9', sheet: false);
    expect(OpenDocs.files.length, OpenDocs.max);
    expect(OpenDocs.remove('/x/5', sheet: false)?.path, '/x/6');
    expect(OpenDocs.remove('/x/9', sheet: false)?.path, '/x/8');
    OpenDocs.clear();
  });

  test('Ablage-Reiter: eine neue Arbeitskopie derselben Datei bleibt ein Reiter', () {
    OpenDocs.clear();
    Future<void> reopen(BuildContext c) async {}
    OpenDocs.bind('/w/1/Plan', id: 'a', reopen: reopen);
    OpenDocs.add('/w/1/Plan', sheet: false);
    OpenDocs.bind('/w/2/Plan', id: 'a', reopen: reopen);
    OpenDocs.add('/w/2/Plan', sheet: false);
    expect(OpenDocs.files.single.path, '/w/2/Plan');
    OpenDocs.clear();
  });

  test('Editor zu: wird auch gemeldet, wenn das Öffnen nie zurückkehrt', () async {
    EditSessions.open('/w/x'); // Auftraggeber
    final gone = EditSessions.editorGone('/w/x');
    EditSessions.open('/w/x'); // Editor
    EditSessions.close('/w/x');
    await gone.timeout(const Duration(seconds: 1));
    EditSessions.close('/w/x');
    expect(EditSessions.isOpen('/w/x'), isFalse);
  });

  testWidgets('Reiter bleiben, höchstens 200 breit', (tester) async {
    OpenDocs.clear();
    OpenDocs.add('/x/Ein sehr langer Name, der sonst die ganze Zeile belegen würde und noch mehr', sheet: false);
    await tester.pumpWidget(const MaterialApp(home: Scaffold(body: Column(children: [OpenDocsBar(path: '/x/Kurz', sheet: false)]))));
    expect(find.byKey(const Key('open-docs')), findsOneWidget);
    final long = find.byKey(const Key('open-doc-Ein sehr langer Name, der sonst die ganze Zeile belegen würde und noch mehr'));
    expect(tester.getSize(long).width, lessThanOrEqualTo(200));
    OpenDocs.clear();
  });
}
