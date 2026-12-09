import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/data/android_contacts.dart';
import 'package:saber/data/tasks/contact_cleanup.dart';
import 'package:saber/data/tasks/dav_contacts.dart';
import 'package:saber/pages/home/contact_dissolve_page.dart';

DavContact _nc(String name, {List<String> phones = const [], List<String> mails = const [], Uint8List? photo}) =>
    DavContact(uid: name, name: name, phones: [for (final p in phones) DavPhone('Mobil', p)], emails: mails, photo: photo);

AndroidContact _an(int id, String type, String acc, String name, {List<String> phones = const [], List<String> mails = const [], bool photo = false}) =>
    AndroidContact(id: id, account: acc, type: type, name: name, phones: [for (final p in phones) DavPhone('Mobil', p)], emails: mails, hasPhoto: photo);

void main() {
  final nc = [
    _nc('Anna Beispiel', phones: ['0171 1111111'], mails: ['anna@example.org']),
    _nc('Bernd Test', phones: ['0171 2222222']),
  ];
  final android = [
    _an(1, 'com.google', 'k@example.org', 'Anna Beispiel', phones: ['0171 1111111'], mails: ['anna@example.org']),
    _an(2, 'com.google', 'k@example.org', 'Bernd Test', phones: ['0171 2222222', '0171 9999999']),
    _an(3, 'com.google', 'k@example.org', 'Clara Neu', phones: ['0171 3333333']),
    _an(4, 'bitfire.at.davdroid', 'nextcloud', 'Anna Beispiel', phones: ['0171 1111111']),
    _an(5, '', '', 'Nur Gerät Person', phones: ['0171 4444444']),
    _an(6, 'com.samsung.android.mobileservice', 'sam', 'Anna Beispiel', phones: ['0171 1111111'], mails: ['anna@example.org']),
  ];

  test('Plan: nur Google/Samsung, nach Deckung in Nextcloud eingeteilt', () {
    final g = ContactCleanup.plan(android, nc);
    expect(g.length, 2);
    final google = g.firstWhere((x) => x.type == 'com.google');
    expect(google.covered.map((c) => c.id), [1]);
    expect(google.partial.map((c) => c.id), [2]); // zweite Nummer fehlt in Nextcloud
    expect(google.missing.map((c) => c.id), [3]);
    final sam = g.firstWhere((x) => x.type.contains('samsung'));
    expect(sam.covered.map((c) => c.id), [6]);
    // Nextcloud (DAVx5) und „nur Gerät“ sind nie dabei.
    expect(g.expand((x) => x.all).map((c) => c.id), isNot(containsAll([4])));
    expect(g.expand((x) => x.all).map((c) => c.id), isNot(contains(5)));
  });

  test('Foto nur im Google-Konto: unvollständig', () {
    final g = ContactCleanup.plan([_an(1, 'com.google', 'k', 'Anna Beispiel', phones: ['0171 1111111'], mails: ['anna@example.org'], photo: true)], nc);
    expect(g.single.partial.single.id, 1);
  });

  test('Löschen von Nextcloud-Konten wird schon in Dart abgelehnt', () async {
    expect(AndroidContacts.deletable('bitfire.at.davdroid'), isFalse);
    expect(AndroidContacts.deletable(''), isFalse);
    expect(AndroidContacts.deletable('com.google'), isTrue);
    await expectLater(AndroidContacts.delete([1], type: 'bitfire.at.davdroid', account: 'x'), throwsStateError);
  });

  testWidgets('Seite: ohne Sicherung kein Löschen, mit Sicherung erst nach LÖSCHEN', (tester) async {
    final deleted = <(List<int>, String, String)>[];
    await tester.pumpWidget(MaterialApp(
      home: ContactDissolvePage(
        nextcloud: nc,
        android: android,
        backup: (_) async => true,
        deleteContacts: (ids, t, a) async {
          deleted.add((ids, t, a));
          return ids.length;
        },
      ),
    ));
    const safe = Key('cleanup-safe-com.google|k@example.org');
    expect(tester.widget<FilledButton>(find.byKey(safe)).onPressed, isNull);

    await tester.tap(find.byKey(const Key('cleanup-backup')));
    await tester.pumpAndSettle();
    expect(tester.widget<FilledButton>(find.byKey(safe)).onPressed, isNotNull);

    await tester.tap(find.byKey(safe));
    await tester.pumpAndSettle();
    expect(tester.widget<FilledButton>(find.byKey(const Key('cleanup-do'))).onPressed, isNull);
    await tester.enterText(find.byKey(const Key('cleanup-confirm')), 'LÖSCHEN');
    await tester.pump();
    await tester.tap(find.byKey(const Key('cleanup-do')));
    await tester.pumpAndSettle();

    expect(deleted.single.$1, [1]);
    expect(deleted.single.$2, 'com.google');
    expect(deleted.single.$3, 'k@example.org');
  });
}
