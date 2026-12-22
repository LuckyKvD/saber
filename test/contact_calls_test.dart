import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/components/tasks/contact_calls_section.dart';
import 'package:saber/data/call_log.dart';
import 'package:saber/data/call_notes.dart';
import 'package:saber/data/contact_calls.dart';

void main() {
  final t = DateTime(2026, 3, 10, 9, 30);
  CallEntry call(String number, DateTime date, {int type = 1}) => CallEntry(number: number, type: type, date: date, duration: 75);
  CallNoteLink link(String tail, DateTime date, int page) =>
      CallNoteLink(tail: tail, start: date.millisecondsSinceEpoch, page: page, bookmark: 'x$page');

  test('Anrufe und Notizen werden über Nummer und Zeit verbunden', () {
    final old = t.subtract(const Duration(days: 90));
    final out = ContactCalls.merge(
      ['+49 171 0000001'],
      [call('01710000001', t), call('01710000002', t), call('0049 171 0000001', t.subtract(const Duration(days: 1)), type: 2)],
      [link('710000001', t.add(const Duration(minutes: 1)), 4), link('710000001', old, 1), link('710000002', t, 9)],
    );
    expect(out.length, 3);
    expect(out[0].note?.page, 4);
    expect(out[1].note, isNull);
    expect(out[2].entry, isNull, reason: 'Notiz ohne Eintrag in der Anrufliste bleibt sichtbar');
    expect(out[2].note?.page, 1);
  });

  test('Zu kurze Nummern ordnen nichts zu', () {
    expect(ContactCalls.tailsOf(['110', '']), isEmpty);
    expect(ContactCalls.merge(['110'], [call('110', t)], const []), isEmpty);
  });

  testWidgets('Abschnitt zeigt drei Telefonate und klappt auf', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: ContactCallsSection(
              numbers: const ['01710000001'],
              load: (_) async => (
                allowed: true,
                log: [for (var i = 0; i < 5; i++) call('01710000001', t.subtract(Duration(days: i)))],
                links: [link('710000001', t, 2)],
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Telefonate (5) · 1 mit Notiz'), findsOneWidget);
    expect(find.byType(ListTile), findsNWidgets(3));
    expect(find.byIcon(Icons.edit_note), findsOneWidget);
    await tester.tap(find.byKey(const Key('contact-calls-more')));
    await tester.pumpAndSettle();
    expect(find.byType(ListTile), findsNWidgets(5));
    expect(tester.takeException(), isNull);
  });

  testWidgets('Löschen erst nach Eingabe von LÖSCHEN', (tester) async {
    List<String>? deleted;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: ContactCallsSection(
              numbers: const ['01710000001'],
              load: (_) async => (allowed: true, log: deleted == null ? [call('01710000001', t)] : <CallEntry>[], links: <CallNoteLink>[]),
              delete: (tails) async => deleted = tails,
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('contact-calls-delete')));
    await tester.pumpAndSettle();
    expect(tester.widget<FilledButton>(find.byKey(const Key('contact-calls-delete-ok'))).onPressed, isNull);
    await tester.enterText(find.byKey(const Key('contact-calls-delete-word')), 'LÖSCHEN');
    await tester.pump();
    await tester.tap(find.byKey(const Key('contact-calls-delete-ok')));
    await tester.pumpAndSettle();
    expect(deleted, ['710000001']);
    expect(find.text('Noch keine Telefonate festgehalten.'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  test('Die Notiz hängt am zeitlich nächsten Gespräch', () {
    final out = ContactCalls.merge(
      ['01710000001'],
      [call('01710000001', t), call('01710000001', t.add(const Duration(minutes: 3)))],
      [link('710000001', t.add(const Duration(minutes: 3)), 1)],
    );
    expect(out.first.note?.page, 1);
    expect(out.last.note, isNull);
  });

  testWidgets('Notiz nachträglich anbieten', (tester) async {
    CallInfo? asked;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: ContactCallsSection(
              name: 'Muster',
              numbers: const ['01710000001'],
              load: (_) async => (allowed: true, log: [call('01710000001', t)], links: <CallNoteLink>[]),
              addNote: (c) async => asked = c,
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byType(ListTile));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('contact-call-note-new')));
    await tester.pumpAndSettle();
    expect(asked?.start, t);
    expect(asked?.name, 'Muster');
    expect(tester.takeException(), isNull);
  });

  testWidgets('Im Fenster bleiben die Abfragen im Fenster', (tester) async {
    const window = Key('window');
    await tester.pumpWidget(
      MaterialApp(
        home: Center(
          child: SizedBox(
            width: 380,
            height: 520,
            child: Navigator(
              key: GlobalKey<NavigatorState>(),
              onGenerateRoute: (_) => MaterialPageRoute<void>(
                builder: (_) => Scaffold(
                  key: window,
                  body: SingleChildScrollView(
                    child: ContactCallsSection(
                      numbers: const ['01710000001'],
                      load: (_) async => (allowed: true, log: [call('01710000001', t)], links: <CallNoteLink>[]),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byType(ListTile));
    await tester.pumpAndSettle();
    expect(tester.getSize(find.byType(AlertDialog)).width, lessThanOrEqualTo(380));
    expect(find.ancestor(of: find.byType(AlertDialog), matching: find.byType(SizedBox)).evaluate().any((e) => (e.widget as SizedBox).width == 380), isTrue);
    expect(tester.takeException(), isNull);
  });

  test('Zwei Verbindungen auf dieselbe Seite ergeben nur eine Notiz', () {
    final ms = t.millisecondsSinceEpoch;
    CallNoteLink link(int start) => CallNoteLink(tail: '710000001', start: start, page: 0, bookmark: 'Anruf A');
    final out = ContactCalls.merge(['01710000001'], [call('01710000001', t)], [link(ms + 3000), link(ms)]);
    expect(out, hasLength(1));
    expect(out.single.note!.start, ms);
    // Ohne Eintrag in der Anrufliste ebenfalls nur eine Zeile.
    expect(ContactCalls.merge(['01710000001'], [], [link(ms + 3000), link(ms)]), hasLength(1));
  });
}
