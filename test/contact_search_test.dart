import 'package:flutter_test/flutter_test.dart';
import 'package:saber/data/search/global_search.dart';
import 'package:saber/data/tasks/contact_groups.dart';
import 'package:saber/data/tasks/dav_contacts.dart';

void main() {
  const card =
      'BEGIN:VCARD\r\nVERSION:3.0\r\nUID:u1\r\nFN:Anna Beispiel\r\nN:Beispiel;Anna;;Dr.;\r\n'
      'ORG:Muster Werke;Einkauf\r\nTITLE:Leiterin\r\nTEL;TYPE=CELL:+49 171 0000001\r\n'
      'ADR;TYPE=HOME:;;Lindenweg 7;Neustadt;;12345;\r\nBDAY:1980-05-17\r\n'
      'NOTE:Kennt sich mit Orgeln aus\r\nX-FEDER-FELD:Kundennummer;AB-4711\r\n'
      'PHOTO;ENCODING=b;TYPE=JPEG:QUJD\r\nEND:VCARD\r\n';
  final contacts = DavContacts.parse(card);

  test('Kontaktsuche findet Angaben aus allen Feldern', () {
    for (final q in ['anna', 'muster', 'einkauf', 'leiterin', 'lindenweg', 'neustadt', '12345', '0000001', '17.05.1980', 'orgeln', '4711', 'dr', 'anna neustadt']) {
      expect(ContactGroups.filter(contacts, query: q), hasLength(1), reason: q);
      expect(GlobalSources.contacts(GlobalMatcher(q), contacts), hasLength(1), reason: q);
    }
    expect(ContactGroups.filter(contacts, query: 'anna hamburg'), isEmpty);
    expect(ContactGroups.filter(contacts, query: 'qujd'), isEmpty, reason: 'Fotodaten werden nicht durchsucht');
  });

  test('Zusatzangaben überstehen das Zwischenspeichern', () {
    final back = DavContact.fromJson(contacts.single.toJson())!;
    expect(back.extra, contacts.single.extra);
  });
}
