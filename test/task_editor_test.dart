import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/components/tasks/task_editor.dart';
import 'package:saber/data/flavor_config.dart';
import 'package:saber/data/tasks/nextcloud_dav.dart';

Future<void> _pump(WidgetTester t) async {
  await t.pump();
  await t.pump(const Duration(milliseconds: 400));
}

Widget _app(String? text) => MaterialApp(
  home: Scaffold(
    body: TaskEditor(lists: [DavCollection(name: 'Liste', url: Uri.parse('https://example.org/l/'))], initialText: text),
  ),
);

void main() {
  setUpAll(FlavorConfig.setupFromEnvironment);

  testWidgets('Datum, Uhrzeit, Dringlichkeit und Tag aus dem Satz landen in den Feldern', (tester) async {
    tester.view.physicalSize = const Size(1200, 2400);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(_app('Bank anrufen morgen 14 Uhr dringend #Geld'));
    await _pump(tester);

    expect(find.byKey(const Key('task-recognized')), findsOneWidget);
    expect(find.textContaining('hohe Priorität'), findsOneWidget);
    expect(find.text('#Geld'), findsOneWidget);
    expect(find.text('14:00'), findsOneWidget);
    final field = tester.widget<TextField>(find.byKey(const Key('task-title')));
    expect(field.controller!.text, 'Bank anrufen');
  });

  testWidgets('Erinnerung hinzufügen, Unteraufgabe vormerken, Titel ist Pflicht', (tester) async {
    tester.view.physicalSize = const Size(1200, 2400);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(_app(null));
    await _pump(tester);

    await tester.ensureVisible(find.byKey(const Key('task-add-alarm')));
    await tester.tap(find.byKey(const Key('task-add-alarm')));
    await _pump(tester);
    await tester.tap(find.text('15 Min. vorher'));
    await _pump(tester);
    expect(find.widgetWithText(InputChip, '15 Min. vorher'), findsOneWidget);

    await tester.ensureVisible(find.byKey(const Key('task-sub-input')));
    await tester.enterText(find.byKey(const Key('task-sub-input')), 'Unterpunkt');
    await _pump(tester);
    await tester.ensureVisible(find.byKey(const Key('task-sub-add')));
    await _pump(tester);
    await tester.tap(find.byKey(const Key('task-sub-add')), warnIfMissed: false);
    await _pump(tester);
    // Eingabefeld ist leer, die Unteraufgabe steht als vorgemerkte Zeile darunter
    expect(tester.widget<TextField>(find.byKey(const Key('task-sub-input'))).controller!.text, '');
    expect(find.widgetWithText(ListTile, 'Unterpunkt'), findsOneWidget);

    await tester.ensureVisible(find.byKey(const Key('task-save')));
    await tester.tap(find.byKey(const Key('task-save')));
    await _pump(tester);
    expect(find.text('Bitte einen Titel eingeben.'), findsOneWidget);
  });
}
