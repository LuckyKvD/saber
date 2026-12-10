import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:saber/components/wheel_picker.dart';

void main() {
  test('Monatslänge und Begrenzung', () {
    expect(wheelDaysIn(2024, 2), 29);
    expect(wheelDaysIn(2026, 2), 28);
    expect(wheelDaysIn(2026, 12), 31);
    final f = DateTime(2000);
    final l = DateTime(2100);
    expect(wheelClampDate(DateTime(1990, 5, 3, 14), f, l), DateTime(2000));
    expect(wheelClampDate(DateTime(2150, 5, 3), f, l), DateTime(2100));
    expect(wheelClampDate(DateTime(2026, 12, 9, 8, 30), f, l), DateTime(2026, 12, 9));
  });

  testWidgets('Datumsrad: OK liefert das Ausgangsdatum', (tester) async {
    DateTime? got;
    await tester.pumpWidget(MaterialApp(
      home: Builder(
        builder: (c) => TextButton(
          onPressed: () async => got = await wheelDate(context: c, initialDate: DateTime(2026, 12, 9), firstDate: DateTime(2000), lastDate: DateTime(2100)),
          child: const Text('auf'),
        ),
      ),
    ));
    await tester.tap(find.text('auf'));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('wheel-month')), findsOneWidget);
    expect(find.byKey(const Key('wheel-year')), findsOneWidget);
    await tester.tap(find.byKey(const Key('wheel-ok')));
    await tester.pumpAndSettle();
    expect(got, DateTime(2026, 12, 9));
  });

  testWidgets('Zeitrad: OK liefert die Ausgangszeit', (tester) async {
    TimeOfDay? got;
    await tester.pumpWidget(MaterialApp(
      home: Builder(
        builder: (c) => TextButton(
          onPressed: () async => got = await wheelTime(context: c, initialTime: const TimeOfDay(hour: 14, minute: 35)),
          child: const Text('auf'),
        ),
      ),
    ));
    await tester.tap(find.text('auf'));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('wheel-hour')), findsOneWidget);
    await tester.tap(find.byKey(const Key('wheel-ok')));
    await tester.pumpAndSettle();
    expect(got, const TimeOfDay(hour: 14, minute: 35));
  });

  testWidgets('Stundenrad läuft nach 23 wieder bei 00 weiter', (tester) async {
    TimeOfDay? got;
    await tester.pumpWidget(MaterialApp(
      home: Builder(
        builder: (c) => TextButton(
          onPressed: () async => got = await wheelTime(context: c, initialTime: const TimeOfDay(hour: 23, minute: 10)),
          child: const Text('auf'),
        ),
      ),
    ));
    await tester.tap(find.text('auf'));
    await tester.pumpAndSettle();
    await tester.drag(find.byKey(const Key('wheel-hour')), const Offset(0, -38));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('wheel-ok')));
    await tester.pumpAndSettle();
    expect(got?.hour, 0);
    expect(got?.minute, 10);
  });
}
