import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/data/android_contacts.dart';
import 'package:saber/data/tasks/contact_cleanup.dart';
import 'package:saber/data/tasks/contact_import.dart';
import 'package:saber/data/tasks/dav_contacts.dart';
import 'package:saber/data/tasks/nextcloud_dav.dart';
import 'package:saber/pages/home/contact_dissolve_page.dart';

DavContact _nc(String name, {List<String> phones = const [], List<String> mails = const [], String birthday = ''}) =>
    DavContact(uid: name, name: name, phones: [for (final p in phones) DavPhone('Mobil', p)], emails: mails, birthday: birthday);

AndroidContact _an(int id, String type, String acc, String name, {List<String> phones = const [], List<String> mails = const [], bool photo = false, String birthday = ''}) =>
    AndroidContact(id: id, account: acc, type: type, name: name, phones: [for (final p in phones) DavPhone('Mobil', p)], emails: mails, hasPhoto: photo, birthday: birthday);

/// Nextcloud im Speicher: legt Karten an und ändert sie.
class _FakeBackend implements ImportBackend {
  _FakeBackend(this.store);
  final Map<String, String> store; // uid -> vCard

  @override
  String newUid() => 'u${store.length + 1}';

  @override
  Future<Uint8List?> photoOf(List<AndroidContact> from) async => null;

  @override
  Future<void> create(String card) async {
    final uid = RegExp(r'^UID:(.+)$', multiLine: true).firstMatch(card)!.group(1)!.trim();
    store[uid] = card;
  }

  @override
  Future<bool> update(DavContact c, String Function(String) transform) async {
    final old = store[c.uid]!;
    final next = transform(old);
    store[c.uid] = next;
    return next != old;
  }
}

void main() {
  final nc = [
    _nc('Anna Beispiel', phones: ['0171 1111111'], mails: ['anna@example.org'], birthday: '1980-05-17'),
    _nc('Bernd Test', phones: ['0171 2222222']),
  ];
  final android = [
    _an(1, 'com.google', 'k@example.org', 'Anna Beispiel', phones: ['0171 1111111'], mails: ['anna@example.org'], birthday: '1980-05-17'),
    _an(2, 'com.google', 'k@example.org', 'Bernd Test', phones: ['0171 2222222', '0171 9999999']),
    _an(3, 'com.google', 'k@example.org', 'Clara Neu', phones: ['0171 3333333']),
    _an(4, 'bitfire.at.davdroid', 'nextcloud', 'Anna Beispiel', phones: ['0171 1111111']),
    _an(5, '', '', 'Nur Gerät Person', phones: ['0171 4444444']),
    _an(6, 'com.samsung.android.mobileservice', 'sam', 'Anna Beispiel', phones: ['0171 1111111'], mails: ['anna@example.org'], birthday: '1980-05-17'),
    _an(7, 'com.google', 'familie@example.org', 'Familie Kontakt', phones: ['0171 5555555']),
  ];

  test('Plan: nur Google/Samsung, nach Deckung in Nextcloud eingeteilt', () {
    final g = ContactCleanup.plan(android, nc);
    expect(g.length, 3);
    final google = g.firstWhere((x) => x.account == 'k@example.org');
    expect(google.covered.map((c) => c.id), [1]);
    expect(google.partial.map((c) => c.id), [2]); // zweite Nummer fehlt in Nextcloud
    expect(google.missing.map((c) => c.id), [3]);
    final sam = g.firstWhere((x) => x.type.contains('samsung'));
    expect(sam.covered.map((c) => c.id), [6]);
    expect(g.expand((x) => x.all).map((c) => c.id), isNot(contains(4)));
    expect(g.expand((x) => x.all).map((c) => c.id), isNot(contains(5)));
  });

  test('Geburtstag fehlt in Nextcloud: nicht vollständig', () {
    final g = ContactCleanup.plan([_an(1, 'com.google', 'k', 'Anna Beispiel', phones: ['0171 1111111'], mails: ['anna@example.org'], birthday: '--05-17')], [_nc('Anna Beispiel', phones: ['0171 1111111'], mails: ['anna@example.org'])]);
    expect(g.single.partial.single.id, 1);
  });

  test('Übertragung ergänzt auch einen fehlenden Geburtstag', () {
    final plan = ContactImport.plan(
      [_nc('Anna Beispiel', phones: ['0171 1111111'], mails: ['anna@example.org'])],
      [_an(1, 'com.google', 'k', 'Anna Beispiel', phones: ['0171 1111111'], mails: ['anna@example.org'], birthday: '1980-05-17')],
      sources: {'com.google|k'},
    );
    expect(plan.items.single.kind, ImportKind.enrich);
    expect(plan.items.single.birthday, '1980-05-17');
    expect(plan.items.single.summary, contains('Geburtstag'));
  });

  test('Löschen von Nextcloud-Konten wird schon in Dart abgelehnt', () async {
    expect(AndroidContacts.deletable('bitfire.at.davdroid'), isFalse);
    expect(AndroidContacts.deletable(''), isFalse);
    expect(AndroidContacts.deletable('com.google'), isTrue);
    await expectLater(AndroidContacts.delete([1], type: 'bitfire.at.davdroid', account: 'x'), throwsStateError);
  });

  testWidgets('Ablauf: nichts angekreuzt = nichts möglich; Konto ankreuzen, übertragen, bestätigen, löschen', (tester) async {
    final store = <String, String>{
      for (final c in nc) c.uid: DavContacts.buildCard(uid: c.uid, displayName: c.name, first: c.name.split(' ').first, last: c.name.split(' ').last, phones: c.phones, emails: c.emails, birthday: c.birthday),
    };
    final deleted = <(List<int>, String, String)>[];
    var backedUp = false;
    await tester.pumpWidget(MaterialApp(
      home: ContactDissolvePage(
        nextcloud: nc,
        android: android,
        backup: (_) async => backedUp = true,
        loadBooks: () async => [DavCollection(url: Uri.parse('https://nc.example/book/'), name: 'Kontakte')],
        backendFor: (_) => _FakeBackend(store),
        reload: () async => [for (final e in store.entries) ...DavContacts.parse(e.value).map((c) => c.copyWith(href: e.key))],
        deleteContacts: (ids, t, a) async {
          deleted.add((ids, t, a));
          return ids.length;
        },
      ),
    ));
    // Nichts vorab angekreuzt, der Knopf ist aus; das Familienkonto ist nur ein Eintrag.
    expect(tester.widget<FilledButton>(find.byKey(const Key('cleanup-run'))).onPressed, isNull);
    expect(find.byKey(const Key('cleanup-acc-com.google|familie@example.org')), findsOneWidget);

    await tester.tap(find.byKey(const Key('cleanup-acc-com.google|k@example.org')));
    await tester.pump();
    expect(tester.widget<FilledButton>(find.byKey(const Key('cleanup-run'))).onPressed, isNotNull);
    await tester.tap(find.byKey(const Key('cleanup-run')));
    // Der Fortschrittskreis dreht sich bis zum Schluss; deshalb nicht auf Ruhe warten.
    for (var i = 0; i < 30; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }

    expect(backedUp, isTrue);
    // Clara wurde neu angelegt, Bernd ergänzt.
    final shown = tester.widgetList<Text>(find.byType(Text)).map((t) => t.data ?? '').where((t) => t.isNotEmpty).join(' | ');
    expect(store.values.any((c) => c.contains('Clara')), isTrue, reason: shown);
    expect(store['Bernd Test'], contains('9999999'));

    expect(tester.widget<FilledButton>(find.byKey(const Key('cleanup-do'))).onPressed, isNull);
    await tester.enterText(find.byKey(const Key('cleanup-confirm')), 'LÖSCHEN');
    await tester.pump();
    await tester.tap(find.byKey(const Key('cleanup-do')));
    await tester.pumpAndSettle();

    // Gelöscht wird nur im gewählten Konto, und alle drei Kontakte, weil sie jetzt in Nextcloud liegen.
    expect(deleted.length, 1);
    expect(deleted.single.$1.toSet(), {1, 2, 3});
    expect(deleted.single.$3, 'k@example.org');
    expect(find.byKey(const Key('cleanup-result')), findsOneWidget);
  });

  testWidgets('Ohne Sicherung wird nichts übertragen und nichts gelöscht', (tester) async {
    final store = <String, String>{};
    final deleted = <int>[];
    await tester.pumpWidget(MaterialApp(
      home: ContactDissolvePage(
        nextcloud: nc,
        android: android,
        backup: (_) async => false,
        loadBooks: () async => [DavCollection(url: Uri.parse('https://nc.example/book/'), name: 'Kontakte')],
        backendFor: (_) => _FakeBackend(store),
        deleteContacts: (ids, t, a) async {
          deleted.addAll(ids);
          return ids.length;
        },
      ),
    ));
    await tester.tap(find.byKey(const Key('cleanup-acc-com.google|k@example.org')));
    await tester.pump();
    await tester.tap(find.byKey(const Key('cleanup-run')));
    await tester.pumpAndSettle();
    expect(store, isEmpty);
    expect(deleted, isEmpty);
    expect(find.textContaining('Ohne Sicherung'), findsOneWidget);
  });
}
