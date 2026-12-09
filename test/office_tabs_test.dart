import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/components/navbar/office_tabs.dart';

void main() {
  testWidgets('Office: drei einzelne Schaltflächen, Wechsel per Tipp, Auswahl wird gemerkt', (tester) async {
    final went = <String>[];
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: OfficeTabs(current: 'Tabellen', onGo: went.add, child: const Text('INHALT')),
      ),
    ));
    expect(find.text('INHALT'), findsOneWidget);
    for (final l in officeLabels) {
      expect(find.byKey(Key('office-tab-$l')), findsOneWidget);
    }
    expect(lastOfficeLabel, 'Tabellen');
    expect(tester.widget<ChoiceChip>(find.byKey(const Key('office-tab-Tabellen'))).selected, isTrue);
    expect(tester.widget<ChoiceChip>(find.byKey(const Key('office-tab-Rechner'))).selected, isFalse);

    // Der gewählte Bereich ist schon offen: kein Wechsel.
    await tester.tap(find.byKey(const Key('office-tab-Tabellen')));
    expect(went, isEmpty);

    await tester.tap(find.byKey(const Key('office-tab-Rechner')));
    await tester.pump();
    expect(went.single, endsWith('calc'));
    expect(lastOfficeLabel, 'Rechner');
  });
}
