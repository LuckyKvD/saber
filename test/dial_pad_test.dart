import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:saber/data/tasks/dav_contacts.dart';
import 'package:saber/pages/home/dial_pad.dart';

const _anna = DavContact(uid: '1', name: 'Anna Beispiel', phones: [DavPhone('Handy', '0171 234-5678')]);
const _bert = DavContact(uid: '2', name: 'Bert Muster', phones: [DavPhone('Büro', '+49 6701 1234'), DavPhone('Handy', '0160 99887766')]);
const _ohne = DavContact(uid: '3', name: 'Carla ohne Nummer');

void main() {
  test('Ziffern werden von Leerzeichen und Strichen befreit', () {
    expect(dialDigits('0171 234-5678'), '01712345678');
    expect(dialDigits('+49 (6701) 12*3#'), '+49670112*3#');
  });

  test('Treffer nach Ziffern, Namen und ohne Eingabe', () {
    final all = [_anna, _bert, _ohne];
    expect(matchContacts(all, digits: '2345').map((c) => c.uid), ['1']);
    expect(matchContacts(all, digits: '6701').map((c) => c.uid), ['2']);
    expect(matchContacts(all, digits: '99887766').map((c) => c.uid), ['2']);
    expect(matchContacts(all, name: 'carla').map((c) => c.uid), ['3']);
    expect(matchContacts(all).map((c) => c.uid), ['1', '2', '3']);
    expect(matchContacts(all, digits: '000'), isEmpty);
    expect(matchContacts(all, limit: 2), hasLength(2));
  });

  testWidgets('Wähltastatur: Ziffern eintippen, löschen, anrufen', (tester) async {
    String? called;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () => showDialPad(
                context,
                contacts: [_anna, _bert],
                onCallNumber: (n) async => called = n,
                onCallContact: (c) async => called = c.name,
              ),
              child: const Text('auf'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('auf'));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('dial-call')), findsOneWidget);
    for (final k in ['0', '1', '7', '1']) {
      await tester.tap(find.byKey(Key('dial-$k')));
    }
    await tester.pump();
    expect(tester.widget<Text>(find.byKey(const Key('dial-display'))).data, '0171');
    expect(find.text('Anna Beispiel'), findsOneWidget);
    expect(find.text('Bert Muster'), findsNothing);

    await tester.tap(find.byTooltip('Letzte Stelle löschen'));
    await tester.pump();
    expect(tester.widget<Text>(find.byKey(const Key('dial-display'))).data, '017');

    await tester.tap(find.byKey(const Key('dial-call')));
    await tester.pump();
    expect(called, '017');

    await tester.tap(find.text('Anna Beispiel'));
    await tester.pump();
    expect(called, 'Anna Beispiel');
  });

  testWidgets('Wähltastatur: Favoriten-Ansicht zeigt nur Favoriten und wählt per Tipp', (tester) async {
    String? called;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () => showDialPad(
                context,
                contacts: [_anna, _bert],
                favorites: [_bert],
                onCallNumber: (n) async => called = n,
                onCallContact: (c) async => called = c.name,
              ),
              child: const Text('auf'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('auf'));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('dial-favs')));
    await tester.pumpAndSettle();
    expect(find.text('Bert Muster'), findsOneWidget);
    expect(find.text('Anna Beispiel'), findsNothing);

    await tester.tap(find.text('Bert Muster'));
    await tester.pump();
    expect(called, 'Bert Muster');

    await tester.tap(find.byKey(const Key('dial-favs-back')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('dial-call')), findsOneWidget);
  });

  testWidgets('Wähltastatur: eingetippte Nummer als neuen Kontakt speichern', (tester) async {
    String? saved;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () => showDialPad(
                context,
                contacts: [_anna],
                onCallNumber: (n) async {},
                onCallContact: (c) async {},
                onSaveNumber: (n) async => saved = n,
              ),
              child: const Text('auf'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('auf'));
    await tester.pumpAndSettle();
    // ohne Eingabe kein Speichern-Knopf
    expect(find.byKey(const Key('dial-save')), findsNothing);
    for (final k in ['0', '1', '5']) {
      await tester.tap(find.byKey(Key('dial-$k')));
    }
    await tester.pump();
    await tester.tap(find.byKey(const Key('dial-save')));
    await tester.pump();
    expect(saved, '015');
  });
}
