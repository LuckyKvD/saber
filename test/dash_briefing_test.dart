import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:saber/pages/home/dash/dash_briefing.dart';

import 'dash_test_support.dart';

void main() {
  testWidgets('Tagesbriefing: läuft erst nach Tipp, schickt Termine und Aufgaben, zeigt die Antwort', (tester) async {
    final host = FakeHost();
    final seen = <String>[];
    var calls = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () => showDayBriefing(context, host, complete: ({required system, required user, maxTokens = 0}) async {
                calls++;
                seen.add(user);
                return 'Ruhiger Tag.\nTermine: Besprechung';
              }),
              child: const Text('Briefing'),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    expect(calls, 0, reason: 'nichts läuft von selbst');
    await tester.tap(find.text('Briefing'));
    await tester.pumpAndSettle();
    expect(calls, 1);
    expect(seen.single, contains('Besprechung Vorstand'));
    expect(seen.single, contains('Protokoll schreiben'));
    expect(seen.single, isNot(contains('Irgendwann')), reason: 'Aufgaben ohne Fälligkeit nicht');
    expect(find.byKey(const Key('dash-briefing-result')), findsOneWidget);
    expect(find.textContaining('Ruhiger Tag.'), findsOneWidget);
  });

  testWidgets('Tagesbriefing: Fehler der KI wird gemeldet, kein Ergebnisfenster', (tester) async {
    final host = FakeHost();
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () => showDayBriefing(context, host, complete: ({required system, required user, maxTokens = 0}) async => throw Exception('Netz weg')),
              child: const Text('Briefing'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Briefing'));
    await tester.pumpAndSettle();
    expect(find.textContaining('KI-Fehler'), findsOneWidget);
    expect(find.byKey(const Key('dash-briefing-result')), findsNothing);
  });
}
