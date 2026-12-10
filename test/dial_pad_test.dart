import 'dart:typed_data';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:saber/components/tasks/contact_photo.dart';
import 'package:saber/data/phone_state.dart';
import 'package:saber/data/tasks/contact_duplicates.dart';
import 'package:saber/data/tasks/dav_contacts.dart';
import 'package:saber/pages/home/contact_cleanup_page.dart';
import 'package:saber/pages/home/duplicate_contacts_page.dart';
import 'package:saber/data/tasks/nextcloud_dav.dart';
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

  testWidgets('Wähltastatur: öffnet ohne Kontakte und zeigt sie, sobald sie nachgeladen sind', (tester) async {
    final live = ValueNotifier<List<DavContact>>(const []);
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () => showDialPad(
                context,
                contacts: const [],
                liveContacts: live,
                onCallNumber: (n) async {},
                onCallContact: (c) async {},
              ),
              child: const Text('auf'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('auf'));
    await tester.pumpAndSettle();
    for (final k in ['0', '1', '7', '1']) {
      await tester.tap(find.byKey(Key('dial-$k')));
    }
    await tester.pump();
    expect(find.text('Anna Beispiel'), findsNothing);

    live.value = [_anna, _bert];
    await tester.pump();
    expect(find.text('Anna Beispiel'), findsOneWidget);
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

  testWidgets('Wähltastatur auf schmalem Smartphone: kein Überlauf, Beschriftungen einzeilig', (tester) async {
    tester.view.physicalSize = const Size(1080, 2340);
    tester.view.devicePixelRatio = 3; // 360 x 780 dp
    addTearDown(tester.view.reset);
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
              ),
              child: const Text('auf'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('auf'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    final favs = tester.getSize(find.text('Favoriten'));
    final contacts = tester.getSize(find.text('Kontakte'));
    expect(favs.height, lessThan(24), reason: 'Favoriten darf nicht umbrechen');
    expect(contacts.height, lessThan(24), reason: 'Kontakte darf nicht umbrechen');
    expect(tester.getSize(find.byKey(const Key('dial-5'))).height, lessThan(60));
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

  const card = 'BEGIN:VCARD\r\nVERSION:3.0\r\nUID:abc\r\nFN:Anna Alt\r\nN:Alt;Anna;;;\r\nORG:Firma\\, GmbH\r\n'
      'TEL;TYPE=CELL:0171 1\r\nTEL;TYPE=WORK:0221 2\r\nTEL;TYPE=FAX:0221 99\r\nEMAIL;TYPE=INTERNET:a@b.de\r\n'
      'NOTE:Hallo\r\nCATEGORIES:starred\r\nADR;TYPE=HOME:;;Weg 1;Ort;;12345;DE\r\nREV:20200101T000000Z\r\nEND:VCARD\r\n';

  test('vCard lesen: Name, Firma, E-Mail, Notiz, Nummern', () {
    final d = DavContacts.detail(card);
    expect(d.first, 'Anna');
    expect(d.last, 'Alt');
    expect(d.org, 'Firma, GmbH');
    expect(d.email, 'a@b.de');
    expect(d.note, 'Hallo');
    expect(d.phones.map((p) => '${p.label}:${p.number}'), ['Mobil:0171 1', 'Arbeit:0221 2']);
  });

  test('vCard ändern: Felder ersetzt, Adresse/Kategorie/Fax bleiben, Nummern ersetzt', () {
    final out = DavContacts.rewrite(
      card,
      first: 'Anna',
      last: 'Neu',
      org: 'Neue; Firma',
      phones: const [DavPhone('Mobil', '0172 5'), DavPhone('Telefon', '030 1')],
      email: '',
      note: '',
      now: DateTime.utc(2026, 12, 4, 10, 30, 5),
    );
    expect(out, contains('UID:abc'));
    expect(out, contains('ADR;TYPE=HOME:;;Weg 1;Ort;;12345;DE'));
    expect(out, contains('CATEGORIES:starred'));
    expect(out, contains('TEL;TYPE=FAX:0221 99'));
    expect(out, contains('FN:Anna Neu'));
    expect(out, contains('N:Neu;Anna;;;'));
    expect(out, contains(r'ORG:Neue\; Firma'));
    expect(out, contains('TEL;TYPE=CELL:0172 5'));
    expect(out, contains('TEL;TYPE=VOICE:030 1'));
    expect(out, isNot(contains('0171 1')));
    expect(out, isNot(contains('EMAIL')));
    expect(out, isNot(contains('NOTE')));
    expect(out, isNot(contains('Anna Alt')));
    expect(out, contains('REV:20261204T103005Z'));
    expect(out.endsWith('END:VCARD\r\n'), isTrue);
    expect('FN:'.allMatches(out).length, 1);
    expect(() => DavContacts.rewrite('kaputt', first: 'a', last: 'b'), throwsFormatException);
  });

  test('Kontakt: href überlebt JSON, copyWith ändert Name und Nummern', () {
    const c = DavContact(uid: 'u', name: 'A', href: '/remote.php/dav/addressbooks/users/k/c/u.vcf');
    final back = DavContact.fromJson(c.toJson())!;
    expect(back.href, c.href);
    final n = back.copyWith(name: 'B', phones: const [DavPhone('Mobil', '1')]);
    expect(n.name, 'B');
    expect(n.phones.single.number, '1');
    expect(n.href, c.href);
  });

  test('Anrufstatus: Zustände, Dauer', () {
    expect(PhoneState.fromNative(0), CallState.idle);
    expect(PhoneState.fromNative(1), CallState.ringing);
    expect(PhoneState.fromNative(2), CallState.active);
    expect(PhoneState.fromNative(null), CallState.idle);
    final p = PhoneState.instance;
    var n = 0;
    p.addListener(() => n++);
    p.apply(CallState.active);
    expect(p.since, isNotNull);
    p.apply(CallState.active);
    expect(n, 1);
    p.apply(CallState.idle);
    expect(p.since, isNull);
    expect(PhoneState.duration(const Duration(seconds: 75)), '01:15');
    expect(PhoneState.duration(const Duration(hours: 1, minutes: 2, seconds: 3)), '1:02:03');
  });

  test('Kontaktfoto: PHOTO-Zeile gefaltet, ersetzt, entfernt, bleibt', () {
    final jpeg = Uint8List.fromList(List.generate(300, (i) => i % 256));
    final line = DavContacts.photoLine(jpeg);
    expect(line, startsWith('PHOTO;ENCODING=b;TYPE=JPEG:'));
    for (final l in line.split('\r\n')) {
      expect(l.length, lessThanOrEqualTo(75));
    }
    expect(DavContacts.photoLine(jpeg, v4: true), startsWith('PHOTO:data:image/jpeg;base64,'));
    final withPhoto = DavContacts.rewrite(card, first: 'Anna', last: 'Alt', photo: jpeg);
    final back = DavContacts.parse(withPhoto).single;
    expect(back.photo, jpeg);
    expect('PHOTO'.allMatches(withPhoto).length, 1);
    // ohne Angabe bleibt ein vorhandenes Foto
    final kept = DavContacts.rewrite(withPhoto, first: 'Anna', last: 'Neu');
    expect(DavContacts.parse(kept).single.photo, jpeg);
    // anderes Foto ersetzt, Entfernen löscht
    final other = Uint8List.fromList([1, 2, 3, 4]);
    expect(DavContacts.parse(DavContacts.rewrite(withPhoto, first: 'A', last: 'B', photo: other)).single.photo, other);
    expect(DavContacts.parse(DavContacts.rewrite(withPhoto, first: 'A', last: 'B', removePhoto: true)).single.photo, isNull);
    final c = DavContacts.parse(withPhoto).single;
    expect(c.copyWith(clearPhoto: true).photo, isNull);
    expect(c.copyWith(name: 'X').photo, jpeg);
  });

  test('Kontaktfoto: beliebiges Bild wird quadratisch und klein', () async {
    final wide = img.Image(width: 1000, height: 600)..clear(img.ColorRgb8(10, 120, 200));
    final out = await prepareContactPhoto(Uint8List.fromList(img.encodePng(wide)));
    expect(out, isNotNull);
    final back = img.decodeJpg(out!)!;
    expect(back.width, 400);
    expect(back.height, 400);
    expect(out.length, lessThan(DavContacts.maxPhotoBytes));
    expect(await prepareContactPhoto(Uint8List.fromList([1, 2, 3])), isNull);
  });

  test('ETag für If-Match: W/ und -gzip entfernt', () {
    expect(NextcloudDav.normalizeEtag('"abc123"'), '"abc123"');
    expect(NextcloudDav.normalizeEtag('W/"abc123"'), '"abc123"');
    expect(NextcloudDav.normalizeEtag('"abc123-gzip"'), '"abc123"');
    expect(NextcloudDav.normalizeEtag('W/"abc-br"'), '"abc"');
    expect(NextcloudDav.normalizeEtag(null), isNull);
    expect(NextcloudDav.normalizeEtag('  '), isNull);
  });

  test('Doppelte: Namen, Nummern, E-Mails normalisiert', () {
    expect(ContactDuplicates.nameKey('Müller, Hans'), ContactDuplicates.nameKey('hans mueller'));
    expect(ContactDuplicates.nameKey('0171 1234567'), isNull);
    expect(ContactDuplicates.nameKey('  '), isNull);
    expect(ContactDuplicates.phoneKey('+49 171 1234567'), ContactDuplicates.phoneKey('0171/1234567'));
    expect(ContactDuplicates.phoneKey('0049 171 1234567'), '01711234567');
    expect(ContactDuplicates.phoneKey('+49 (0) 6701 1234'), ContactDuplicates.phoneKey('06701 1234'));
    expect(ContactDuplicates.phoneKey('0044 20 7946 0958'), '+442079460958');
    expect(ContactDuplicates.phoneKey('112'), isNull);
    expect(ContactDuplicates.emailKey(' A@B.de '), 'a@b.de');
    expect(ContactDuplicates.emailKey('kein-at'), isNull);
  });

  test('Doppelte: nur der Name gruppiert, Nummern/E-Mails nur Vergleich', () {
    const a = DavContact(uid: 'a', name: 'Hans Müller', phones: [DavPhone('Mobil', '0171 1234567')], emails: ['h@x.de']);
    const b = DavContact(uid: 'b', name: 'Müller, Hans', phones: [DavPhone('Privat', '+49 171 1234567')], emails: ['H@X.de']);
    const c = DavContact(uid: 'c', name: 'Hans Müller', phones: [DavPhone('Arbeit', '06701 9999')]);
    // gleiche Firmennummer, andere Namen: dürfen NICHT zusammenfallen
    const p = DavContact(uid: 'p', name: 'Peter Meyer', phones: [DavPhone('Arbeit', '06701 100')]);
    const g = DavContact(uid: 'g', name: 'Günther Philipp', phones: [DavPhone('Arbeit', '06701 100')], emails: ['info@firma.de']);
    const q = DavContact(uid: 'q', name: 'Günther Philipp', phones: [DavPhone('Arbeit', '06701 200')], emails: ['info@firma.de']);
    const f = DavContact(uid: 'f', name: 'Einzeln');
    final groups = ContactDuplicates.find([a, b, c, p, g, q, f]);
    expect(groups.length, 2);
    final hans = groups.firstWhere((x) => x.contacts.any((k) => k.uid == 'a'));
    expect(hans.contacts.map((k) => k.uid).toSet(), {'a', 'b', 'c'});
    expect(hans.phonesSame, isFalse);
    final gp = groups.firstWhere((x) => x.contacts.any((k) => k.uid == 'g'));
    expect(gp.contacts.map((k) => k.uid).toSet(), {'g', 'q'});
    expect(gp.phonesSame, isFalse);
    expect(gp.emailsSame, isTrue);
    expect(ContactDuplicates.find([a, b]).single.identical, isTrue);
    expect(ContactDuplicates.find([p, f]), isEmpty);
    expect(ContactDuplicates.suggestKeeper(hans.contacts).uid, 'a');
    expect(ContactDuplicates.extraPhones(c, [a, b]).map((x) => x.number), ['0171 1234567']);
  });

  test('Kontakt: E-Mail wird gelesen und überlebt JSON', () {
    final c = DavContacts.parse(card).single;
    expect(c.emails, ['a@b.de']);
    expect(DavContact.fromJson(c.toJson())!.emails, ['a@b.de']);
  });

  testWidgets('Seite „Doppelte Kontakte“ zeigt Gruppen und Gründe', (tester) async {
    const a = DavContact(uid: 'a', name: 'Hans Müller', phones: [DavPhone('Mobil', '0171 1234567')]);
    const b = DavContact(uid: 'b', name: 'Hans Müller', phones: [DavPhone('Mobil', '0171 1234567')]);
    await tester.pumpWidget(MaterialApp(home: DuplicateContactsPage(initial: const [a, b], reload: () async => const [a, b])));
    expect(find.byKey(const Key('dup-group-0')), findsOneWidget);
    expect(find.text('Komplett identisch'), findsOneWidget);
    expect(find.byKey(const Key('dup-check-0')), findsOneWidget);
    expect(find.text('Hans Müller'), findsNWidgets(2));
    await tester.pumpWidget(MaterialApp(home: DuplicateContactsPage(key: UniqueKey(), initial: const [a], reload: () async => const [a])));
    expect(find.textContaining('Keine doppelten Kontakte'), findsOneWidget);
  });

  test('Bereinigen: doppelte Nummern und E-Mails in einer vCard', () {
    const v = 'BEGIN:VCARD\r\nVERSION:3.0\r\nFN:Hans\r\nN:;Hans;;;\r\nTEL:0171 1234567\r\n'
        'TEL;TYPE=CELL:+49 171 1234567\r\nTEL;TYPE=WORK:06701 555\r\nEMAIL:A@B.de\r\nEMAIL;TYPE=WORK:a@b.de\r\nEMAIL:c@d.de\r\n'
        'PHOTO;ENCODING=b;TYPE=JPEG:AAAA\r\n BBBB\r\nEND:VCARD\r\n';
    final r = ContactDuplicates.dedupCard(v);
    expect(r.phones, 1);
    expect(r.emails, 1);
    expect(r.text, contains('TEL;TYPE=CELL:+49 171 1234567'));
    expect(r.text, isNot(contains('TEL:0171 1234567')));
    expect(r.text, contains('TEL;TYPE=WORK:06701 555'));
    expect(r.text, contains('EMAIL:A@B.de'));
    expect(r.text, isNot(contains('EMAIL;TYPE=WORK')));
    expect(r.text, contains('EMAIL:c@d.de'));
    expect(r.text, contains('PHOTO;ENCODING=b;TYPE=JPEG:AAAA\r\n BBBB'));
    // nichts zu tun → Text bleibt gleich
    expect(ContactDuplicates.dedupCard(r.text).text, r.text);
    const c = DavContact(uid: 'x', name: 'X', phones: [DavPhone('Mobil', '0171 1'), DavPhone('Mobil', '0171 1')], emails: ['a@b.de', 'A@B.DE']);
    expect(ContactDuplicates.repeatsIn(c), (phones: 1, emails: 1));
  });

  test('Bearbeiten behält weitere E-Mails und ersetzt nur die erste', () {
    const v = 'BEGIN:VCARD\r\nVERSION:3.0\r\nFN:Hans\r\nN:;Hans;;;\r\nEMAIL:a@b.de\r\nEMAIL:c@d.de\r\nEMAIL:NEU@x.de\r\nEND:VCARD\r\n';
    final out = DavContacts.rewrite(v, first: 'Hans', last: '', email: 'neu@x.de');
    expect(out, isNot(contains('a@b.de')));
    expect(out, contains('c@d.de'));
    expect('neu@x.de'.allMatches(out.toLowerCase()).length, 1);
  });

  testWidgets('Bereinigen-Seite listet Kontakte mit Wiederholungen', (tester) async {
    const a = DavContact(uid: 'a', name: 'Doppelt', phones: [DavPhone('Mobil', '0171 1234567'), DavPhone('Privat', '+49 171 1234567')]);
    const b = DavContact(uid: 'b', name: 'Sauber', phones: [DavPhone('Mobil', '0171 1234567')]);
    await tester.pumpWidget(MaterialApp(home: ContactCleanupPage(initial: const [a, b], reload: () async => const [a, b])));
    expect(find.byKey(const Key('cleanup-item-0')), findsOneWidget);
    expect(find.byKey(const Key('cleanup-item-1')), findsNothing);
    expect(find.byKey(const Key('cleanup-apply')), findsOneWidget);
  });
}
