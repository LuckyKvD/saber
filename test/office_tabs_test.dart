import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/components/navbar/office_tabs.dart';
import 'package:saber/data/routes.dart';

void main() {
  testWidgets('Office: nur noch ein Bereich, keine Schaltflächenzeile, Inhalt direkt da', (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(body: OfficeTabs(current: 'Office', child: const Text('INHALT'))),
    ));
    expect(find.text('INHALT'), findsOneWidget);
    expect(officeLabels, ['Office']);
    expect(find.byType(ChoiceChip), findsNothing);
    expect(lastOfficeLabel, 'Office');
  });

  test('Dokumente, Tabellen und Rechner stehen nicht mehr in der Leiste, Office ist da', () {
    final labels = [for (final r in HomeRoutes.routes) r.destination.label];
    expect(labels, contains('Office'));
    expect(labels, isNot(contains('Dokumente')));
    expect(labels, isNot(contains('Tabellen')));
    expect(labels, isNot(contains('Rechner')));
  });
}
