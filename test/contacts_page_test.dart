import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/data/flavor_config.dart';
import 'package:saber/data/offline/offline_queue.dart';
import 'package:saber/data/tasks/contact_groups.dart';
import 'package:saber/data/tasks/dav_contacts.dart';
import 'package:saber/pages/home/contacts_page.dart';

DavContact _c(String uid, String name, {List<String> cats = const [], String phone = '', List<String> mails = const []}) => DavContact(
  uid: uid,
  name: name,
  categories: cats,
  phones: [if (phone.isNotEmpty) DavPhone('Mobil', phone)],
  emails: mails,
  href: '/c/$uid.vcf',
);

final _list = [
  _c('1', 'Max Muster', cats: ['Familie', 'starred'], phone: '+49 171 1234567'),
  _c('2', 'Erika Beispiel', cats: ['Arbeit'], mails: ['erika@example.org']),
  _c('3', 'Älex Zander', cats: ['familie']),
  _c('4', 'Bob Ohnegruppe'),
];

const _vcf = 'BEGIN:VCARD\r\nVERSION:3.0\r\nUID:1\r\nFN:Max Muster\r\nN:Muster;Max;;;\r\nTEL;TYPE=CELL:+49 171 1\r\nCATEGORIES:Familie,starred\r\nPHOTO;ENCODING=b;TYPE=JPEG:AAAA\r\nEND:VCARD\r\n';

void main() {
  setUp(() => OfflineQueue.instance = OfflineQueue(MemoryOfflineStore()));
  setUpAll(FlavorConfig.setup);

  test('Gruppen: Favoriten-Markierung ist keine Gruppe, Schreibweisen werden zusammengefasst', () {
    expect(ContactGroups.all(_list), ['Arbeit', 'Familie']);
    expect(ContactGroups.counts(_list), {'Arbeit': 1, 'Familie': 2});
    expect(ContactGroups.filter(_list, group: 'Familie').map((c) => c.uid), ['1', '3']);
    expect(ContactGroups.filter(_list, group: ContactGroups.none).map((c) => c.uid), ['4']);
  });

  test('Suche: Name, Nummer (Leerzeichen egal), E-Mail, Gruppe, Umlaute', () {
    expect(ContactGroups.filter(_list, query: 'erika').map((c) => c.uid), ['2']);
    expect(ContactGroups.filter(_list, query: '1711234').map((c) => c.uid), ['1']);
    expect(ContactGroups.filter(_list, query: 'EXAMPLE.org').map((c) => c.uid), ['2']);
    expect(ContactGroups.filter(_list, query: 'arbeit').map((c) => c.uid), ['2']);
    expect(ContactGroups.filter(_list, query: 'alex').map((c) => c.uid), ['3']);
  });

  test('Sortierung: Name, Nachname, Gruppe', () {
    expect(ContactGroups.sorted(_list, ContactSort.name).map((c) => c.uid), ['3', '4', '2', '1']);
    expect(ContactGroups.sorted(_list, ContactSort.lastName).map((c) => c.uid), ['2', '1', '4', '3']);
    expect(ContactGroups.sorted(_list, ContactSort.group).map((c) => c.uid), ['2', '3', '1', '4']);
  });

  test('vCard: Gruppe hinzufügen und entfernen, Rest bleibt, Favorit bleibt', () {
    final t = ContactGroups.rewriteCategories(_vcf, add: {'Arbeit'}, remove: {'familie'}, now: DateTime.utc(2026, 1, 2, 3, 4, 5));
    expect(t, contains('CATEGORIES:starred,Arbeit'));
    expect(t, isNot(contains('Familie')));
    expect(t, contains('PHOTO;ENCODING=b;TYPE=JPEG:AAAA'));
    expect(t, contains('TEL;TYPE=CELL:+49 171 1'));
    expect(t, contains('REV:20260102T030405Z'));
    expect(t.trimRight().endsWith('END:VCARD'), isTrue);
  });

  test('vCard: keine Änderung = identischer Text; letzte Gruppe entfernen löscht die Zeile', () {
    expect(ContactGroups.rewriteCategories(_vcf, add: {'FAMILIE'}), _vcf);
    expect(ContactGroups.rewriteCategories(_vcf, remove: {'Gibt es nicht'}), _vcf);
    const one = 'BEGIN:VCARD\r\nVERSION:3.0\r\nUID:2\r\nFN:A\r\nCATEGORIES:Arbeit\r\nEND:VCARD\r\n';
    expect(ContactGroups.rewriteCategories(one, remove: {'arbeit'}), isNot(contains('CATEGORIES')));
    expect(ContactGroups.rewriteCategories('BEGIN:VCARD\r\nFN:A\r\nEND:VCARD\r\n', add: {'Neu, mit Komma'}), contains(r'CATEGORIES:Neu\, mit Komma'));
  });

  testWidgets('Seite: Liste, Gruppenfilter, Suche, Auswahlmodus', (tester) async {
    tester.view.physicalSize = const Size(1600, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        home: ContactsPage(initial: _list, reload: () async => _list, onNew: () async {}),
      ),
    );
    await tester.pump();
    expect(find.text('Kontakte (4)'), findsOneWidget);
    expect(find.byKey(const Key('contact-1')), findsOneWidget);
    expect(find.byKey(const Key('contact-4')), findsOneWidget);

    await tester.tap(find.byKey(const Key('group-chip-Familie')));
    await tester.pump();
    expect(find.byKey(const Key('contact-1')), findsOneWidget);
    expect(find.byKey(const Key('contact-3')), findsOneWidget);
    expect(find.byKey(const Key('contact-2')), findsNothing);

    await tester.tap(find.byKey(const Key('group-chip-all')));
    await tester.enterText(find.byKey(const Key('contacts-search')), 'erika');
    await tester.pump();
    expect(find.byKey(const Key('contact-2')), findsOneWidget);
    expect(find.byKey(const Key('contact-1')), findsNothing);
    await tester.enterText(find.byKey(const Key('contacts-search')), '');
    await tester.pump();

    await tester.longPress(find.byKey(const Key('contact-1')));
    await tester.pump();
    expect(find.text('1 ausgewählt'), findsOneWidget);
    expect(find.byKey(const Key('contacts-merge')), findsNothing);
    await tester.tap(find.byKey(const Key('contact-2')));
    await tester.pump();
    expect(find.text('2 ausgewählt'), findsOneWidget);
    expect(find.byKey(const Key('contacts-merge')), findsOneWidget);
    expect(find.byKey(const Key('contacts-delete')), findsOneWidget);
    await tester.tap(find.byKey(const Key('contacts-clear-sel')));
    await tester.pump();
    expect(find.text('Kontakte (4)'), findsOneWidget);
  });

  testWidgets('Favoriten: Stern, Filter, Auswahl, Rückmeldung', (tester) async {
    final calls = <String>[];
    var changed = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: ContactsPage(
          initial: _list,
          reload: () async => _list,
          onNew: () async {},
          onFavoritesChanged: () => changed++,
          setFavorites: (l, fav) async {
            calls.add('${fav ? '+' : '-'}${l.map((c) => c.uid).join(',')}');
            return const [];
          },
        ),
      ),
    );
    await tester.pump();
    // Kontakt 1 ist in Nextcloud schon markiert (starred), sonst keiner.
    expect(find.text('Favoriten (1)'), findsOneWidget);
    await tester.tap(find.byKey(const Key('fav-2')));
    await tester.pump();
    expect(calls, ['+2']);
    expect(changed, 1);
    expect(find.text('Favoriten (2)'), findsOneWidget, reason: 'Anzeige sofort, ohne auf den Server zu warten');

    await tester.tap(find.byKey(const Key('fav-chip')));
    await tester.pump();
    expect(find.byKey(const Key('contact-1')), findsOneWidget);
    expect(find.byKey(const Key('contact-2')), findsOneWidget);
    expect(find.byKey(const Key('contact-4')), findsNothing);

    // Auswahl: Kontakt 2 gewählt, alle gewählten sind Favoriten -> entfernen.
    await tester.longPress(find.byKey(const Key('contact-2')));
    await tester.pump();
    await tester.tap(find.byKey(const Key('contacts-fav')));
    await tester.pump();
    expect(calls.last, '-2');
    expect(find.byKey(const Key('contact-2')), findsNothing);

    // Mehrere Nicht-Favoriten -> alle zu Favoriten.
    await tester.tap(find.byKey(const Key('fav-chip')));
    await tester.pump();
    await tester.longPress(find.byKey(const Key('contact-3')));
    await tester.pump();
    await tester.tap(find.byKey(const Key('contact-4')));
    await tester.pump();
    await tester.tap(find.byKey(const Key('contacts-fav')));
    await tester.pump();
    expect(calls.last, '+3,4');
  });
}
