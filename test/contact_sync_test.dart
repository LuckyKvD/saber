import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:material_ui/material_ui.dart';
import 'package:saber/components/tasks/contact_photo_crop.dart';
import 'package:saber/data/android_contacts.dart';
import 'package:saber/data/tasks/contact_sync_diff.dart';
import 'package:saber/data/tasks/dav_contacts.dart';
import 'package:saber/pages/home/contact_sync_page.dart';

DavContact _nc(String name, {List<String> phones = const [], List<String> mails = const [], List<String> cats = const [], Uint8List? photo}) =>
    DavContact(uid: name, name: name, phones: [for (final p in phones) DavPhone('Mobil', p)], emails: mails, categories: cats, photo: photo);

AndroidContact _an(int id, String type, String acc, String name, {List<String> phones = const [], List<String> mails = const [], bool photo = false, List<String> groups = const []}) =>
    AndroidContact(id: id, account: acc, type: type, name: name, phones: [for (final p in phones) DavPhone('Mobil', p)], emails: mails, hasPhoto: photo, groups: groups);

void main() {
  test('Android-Kontakte aus JSON, Kontonamen lesbar', () {
    final l = AndroidContacts.parse('[{"id":7,"acc":"konto@example.org","type":"com.google","name":"Max Muster","phones":[[2,"0171 123456"]],"emails":["m@x.de"],"groups":["Familie"],"photo":true,"org":""}]');
    expect(l.single.name, 'Max Muster');
    expect(l.single.phones.single.label, 'Mobil');
    expect(l.single.hasPhoto, isTrue);
    expect(l.single.sourceKey, 'com.google|konto@example.org');
    expect(AndroidContacts.label('com.google', 'a@b.de'), 'Google · a@b.de');
    expect(AndroidContacts.label('', ''), 'Nur Gerät');
    expect(AndroidContacts.label('xyz.app', ''), 'xyz.app');
  });

  test('Abgleich: gleich, fehlt, weicht ab', () {
    const g = 'com.google|a@b.de';
    final all = [
      ContactSyncDiff.fromDav(_nc('Max Muster', phones: ['+49 171 1234567'], mails: ['max@x.de'])),
      ContactSyncDiff.fromAndroid(_an(1, 'com.google', 'a@b.de', 'Max Muster', phones: ['0171 1234567'], mails: ['MAX@x.de'])),
      ContactSyncDiff.fromDav(_nc('Hans Muster', phones: ['0611 777777'])),
      ContactSyncDiff.fromAndroid(_an(3, 'com.google', 'a@b.de', 'Muster, Hans', phones: ['0611 777777'])),
      ContactSyncDiff.fromDav(_nc('Nur Nextcloud', phones: ['06131 99999'])),
      ContactSyncDiff.fromDav(_nc('Erika Beispiel', phones: ['0611 55555'])),
      ContactSyncDiff.fromAndroid(_an(2, 'com.google', 'a@b.de', 'Erika Beispiel', phones: ['0611 55555', '0171 9999999'], photo: true)),
    ];
    final rows = ContactSyncDiff.compare(all, ['nc', g], labels: {'nc': 'Nextcloud', g: 'Google'});
    final byName = {for (final r in rows) r.name: r};
    final max = byName['Max Muster']!;
    expect(byName['Hans Muster']!.diffs, ['Schreibweise des Namens weicht ab']);
    expect(max.inSync, isTrue, reason: max.diffs.join(','));
    expect(byName['Nur Nextcloud']!.diffs, ['Fehlt in Google']);
    final erika = byName['Erika Beispiel']!;
    expect(erika.diffs, containsAll(['Nummern weichen ab', 'Foto nur in Google']));
    expect(rows.first.inSync, isFalse, reason: 'Abweichende stehen oben');
  });

  test('Abgleich: nur gewählte Quellen zählen, Systemgruppen stören nicht', () {
    const g = 'com.google|a@b.de';
    final all = [
      ContactSyncDiff.fromDav(_nc('Anna', phones: ['0611 123456'], cats: ['Familie', 'starred'])),
      ContactSyncDiff.fromAndroid(_an(1, 'com.google', 'a@b.de', 'Anna', phones: ['0611 123456'], groups: ['My Contacts', 'Familie'])),
    ];
    expect(ContactSyncDiff.compare(all, ['nc', g]).single.inSync, isTrue);
    final onlyNc = ContactSyncDiff.compare(all, ['nc']);
    expect(onlyNc.single.sources, ['nc']);
    expect(onlyNc.single.inSync, isTrue);
  });

  test('Foto zuschneiden: Bild kleiner als der Rahmen = weißer Rand', () {
    final im = img.Image(width: 200, height: 100)..clear(img.ColorRgb8(220, 20, 20));
    return renderContactPhoto(Uint8List.fromList(img.encodePng(im)), left: 0, top: -50, side: 200, out: 100).then((jpg) {
      final o = img.decodeJpg(jpg!)!;
      expect(o.width, 100);
      final top = o.getPixel(50, 5), mid = o.getPixel(50, 50), bottom = o.getPixel(50, 95);
      expect(top.r > 230 && top.g > 230, isTrue, reason: 'oben weiß');
      expect(mid.r > 190 && mid.g < 70, isTrue, reason: 'Mitte rot');
      expect(bottom.r > 230 && bottom.g > 230, isTrue, reason: 'unten weiß');
    });
  });

  test('Foto zuschneiden: Ausschnitt vergrößert', () {
    final im = img.Image(width: 100, height: 100)..clear(img.ColorRgb8(255, 255, 255));
    img.fillRect(im, x1: 0, y1: 0, x2: 49, y2: 99, color: img.ColorRgb8(0, 0, 200));
    return renderContactPhoto(Uint8List.fromList(img.encodePng(im)), left: 0, top: 0, side: 50, out: 60).then((jpg) {
      final o = img.decodeJpg(jpg!)!;
      final p = o.getPixel(30, 30);
      expect(p.b > 150 && p.r < 90, isTrue, reason: 'nur die blaue Hälfte ist im Ausschnitt');
    });
  });

  testWidgets('Seite Abgleich: Quellen, Zusammenfassung, Ansicht, Fehlertext', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: ContactSyncPage(
          nextcloud: [_nc('Max Muster', phones: ['0171 1234567']), _nc('Nur Nextcloud', phones: ['06131 99999'])],
          askPermission: () async => true,
          loadAndroid: () async => [_an(1, 'com.google', 'a@b.de', 'Max Muster', phones: ['0171 1234567'])],
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('sync-src-nc')), findsOneWidget);
    expect(find.byKey(const Key('sync-src-com.google|a@b.de')), findsOneWidget);
    expect(find.textContaining('2 Personen · 1 überall gleich · 1 abweichend'), findsOneWidget);
    expect(find.text('Nur Nextcloud'), findsOneWidget);
    expect(find.text('Max Muster'), findsNothing);
    await tester.tap(find.byKey(const Key('sync-view-same')));
    await tester.pump();
    expect(find.text('Max Muster'), findsOneWidget);

    await tester.pumpWidget(
      MaterialApp(home: ContactSyncPage(key: const Key('second'), nextcloud: const [], askPermission: () async => false, loadAndroid: () async => const [])),
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('sync-error')), findsOneWidget);
  });
}
