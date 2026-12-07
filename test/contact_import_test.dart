import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/data/android_contacts.dart';
import 'package:saber/data/tasks/contact_import.dart';
import 'package:saber/data/tasks/dav_contacts.dart';
import 'package:saber/data/tasks/nextcloud_dav.dart';
import 'package:saber/pages/home/contact_import_page.dart';

const _g = 'com.google|a@example.org';
const _s = 'com.samsung.android.coreapps|';

DavContact _nc(String name, {List<String> phones = const [], List<String> mails = const [], List<String> cats = const [], Uint8List? photo}) =>
    DavContact(uid: name, name: name, phones: [for (final p in phones) DavPhone('Mobil', p)], emails: mails, categories: cats, photo: photo);

AndroidContact _an(int id, String type, String acc, String name, {List<String> phones = const [], List<String> mails = const [], bool photo = false, List<String> groups = const [], String note = '', String birthday = ''}) =>
    AndroidContact(id: id, account: acc, type: type, name: name, phones: [for (final p in phones) DavPhone('Mobil', p)], emails: mails, hasPhoto: photo, groups: groups, note: note, birthday: birthday);

class _Fake implements ImportBackend {
  final cards = <String>[];
  final updates = <String>[];
  var n = 0;
  bool failCreate = false;
  @override
  String newUid() => 'uid-${n++}';
  @override
  Future<Uint8List?> photoOf(List<AndroidContact> from) async => null;
  @override
  Future<void> create(String card) async {
    if (failCreate) throw StateError('Server nicht erreichbar');
    cards.add(card);
  }

  @override
  Future<bool> update(DavContact c, String Function(String) transform) async {
    final out = transform('BEGIN:VCARD\r\nVERSION:3.0\r\nUID:${c.uid}\r\nFN:${c.name}\r\nTEL:0611 1\r\nEND:VCARD\r\n');
    updates.add(out);
    return true;
  }
}

void main() {
  test('Plan: neu, ergänzen, nichts tun, Konten zusammengeführt', () {
    final nc = [
      _nc('Anna Beispiel', phones: ['0611 111111'], mails: ['anna@example.org']),
      _nc('Berta Muster', phones: ['0611 222222'], cats: ['Familie']),
      _nc('Cäsar Test', phones: ['0611 333333']),
    ];
    final an = [
      _an(1, 'com.google', 'a@example.org', 'Anna Beispiel', phones: ['0611 111111'], mails: ['ANNA@example.org']), // gleich
      _an(2, 'com.google', 'a@example.org', 'Berta Muster', phones: ['0611 222222', '0171 5555555'], groups: ['Familie', 'Freunde', 'My Contacts'], photo: true),
      _an(3, 'com.samsung.android.coreapps', '', 'Dora Neu', phones: ['0611 444444'], groups: ['Starred in Android']),
      _an(4, 'com.google', 'a@example.org', 'Dora Neu', phones: ['0611 444444'], mails: ['dora@example.org'], note: 'Notiz', birthday: '1990-05-17'),
      _an(5, '', '', '', phones: []), // ohne Namen und Nummer
      _an(6, 'com.google', 'a@example.org', 'Cäsar Test', phones: ['0611 333333']),
    ];
    final p = ContactImport.plan(nc, an, sources: {_g, _s, '|'});
    final names = {for (final i in p.items) i.name: i};
    expect(names.keys.toSet(), {'Berta Muster', 'Dora Neu'});
    expect(p.skipped, 1);
    final berta = names['Berta Muster']!;
    expect(berta.kind, ImportKind.enrich);
    expect(berta.phones.map((e) => e.number), ['0171 5555555']);
    expect(berta.groups, ['Freunde']);
    expect(berta.hasPhoto, isTrue);
    final dora = names['Dora Neu']!;
    expect(dora.kind, ImportKind.create);
    expect(dora.from.length, 2, reason: 'Google und Samsung werden zu einer Person');
    expect(dora.phones.length, 1);
    expect(dora.emails, ['dora@example.org']);
    expect(dora.groups, isEmpty, reason: 'Systemgruppen zählen nicht');
    expect(dora.birthday, '1990-05-17');
    expect(p.items.first.kind, ImportKind.create, reason: 'Neue stehen oben');
  });

  test('Plan: abgewählte Quelle liefert nichts', () {
    final an = [_an(1, 'com.google', 'a@example.org', 'Dora Neu', phones: ['0611 444444'])];
    expect(ContactImport.plan(const [], an, sources: {_s}).items, isEmpty);
    expect(ContactImport.plan(const [], an, sources: {_g}).items.length, 1);
  });

  test('Übertragen: Karte neu angelegt, vorhandene ergänzt, Fehler gesammelt', () async {
    final an = [
      _an(1, 'com.google', 'a@example.org', 'Dora Neu', phones: ['0611 444444'], mails: ['dora@example.org'], groups: ['Freunde'], note: 'Hallo', birthday: '1990-05-17'),
      _an(2, 'com.google', 'a@example.org', 'Berta Muster', phones: ['0611 222222', '0171 5555555'], groups: ['Freunde']),
    ];
    final plan = ContactImport.plan([_nc('Berta Muster', phones: ['0611 222222'])], an, sources: {_g});
    final fake = _Fake();
    final r = await ContactImport.run(plan.items, fake);
    expect((r.created, r.enriched), (1, 1));
    expect(r.failed, isEmpty);
    final card = fake.cards.single;
    expect(card, contains('FN:Dora Neu'));
    expect(card, contains('N:Neu;Dora;;;'));
    expect(card, contains('CATEGORIES:Freunde'));
    expect(card, contains('EMAIL;TYPE=INTERNET:dora@example.org'));
    expect(card, contains('BDAY:1990-05-17'));
    expect(card, contains('NOTE:Hallo'));
    final upd = fake.updates.single;
    expect(upd, contains('0171 5555555'));
    expect(upd, contains('CATEGORIES:Freunde'));
    expect(upd, contains('TEL:0611 1'), reason: 'Vorhandenes bleibt');

    fake.failCreate = true;
    final r2 = await ContactImport.run(plan.items.where((e) => e.kind == ImportKind.create).toList(), fake);
    expect(r2.created, 0);
    expect(r2.failed.single, contains('Dora Neu'));
  });

  test('Name teilen', () {
    expect(ContactImport.splitName('Max Peter Muster'), ('Max Peter', 'Muster'));
    expect(ContactImport.splitName('Muster'), ('', 'Muster'));
  });

  test('augment ergänzt nur Fehlendes, ohne Änderung bleibt Text gleich', () {
    const base = 'BEGIN:VCARD\r\nVERSION:3.0\r\nUID:x\r\nFN:A\r\nNOTE:alt\r\nEND:VCARD\r\n';
    expect(DavContacts.augment(base, note: 'neu'), base);
    final out = DavContacts.augment(base, note: 'neu', birthday: '2000-01-02', urls: ['https://example.org']);
    expect(out, contains('NOTE:alt'));
    expect(out, isNot(contains('NOTE:neu')));
    expect(out, contains('BDAY:2000-01-02'));
    expect(out, contains('URL:https'));
  });

  testWidgets('Seite: Vorschau, Bestätigung, Ergebnis', (t) async {
    final an = [
      _an(1, 'com.google', 'a@example.org', 'Dora Neu', phones: ['0611 444444']),
      _an(2, 'bitfire.at.davdroid', 'nc', 'Eva Cloud', phones: ['0611 555555']),
    ];
    final fake = _Fake();
    await t.pumpWidget(MaterialApp(
      home: ContactImportPage(
        nextcloud: const [],
        loadAndroid: () async => an,
        askPermission: () async => true,
        loadBooks: () async => [DavCollection(name: 'Kontakte', url: Uri.parse('https://nc.example.org/cards/'))],
        backendFor: (_) => fake,
      ),
    ));
    await t.pumpAndSettle();
    expect(find.text('Dora Neu'), findsOneWidget);
    expect(find.text('Eva Cloud'), findsNothing, reason: 'DAVx5-Konto vorab abgewählt');
    expect(find.byKey(const Key('import-summary')), findsOneWidget);
    await t.tap(find.byKey(const Key('import-start')));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('import-confirm')));
    await t.pumpAndSettle();
    expect(find.byKey(const Key('import-result')), findsOneWidget);
    expect(fake.cards.length, 1);
  });

  testWidgets('Seite: ohne Erlaubnis Hinweis statt Absturz', (t) async {
    await t.pumpWidget(MaterialApp(home: ContactImportPage(nextcloud: const [], loadAndroid: () async => [], askPermission: () async => false, loadBooks: () async => [])));
    await t.pumpAndSettle();
    expect(find.byKey(const Key('import-error')), findsOneWidget);
  });
}
