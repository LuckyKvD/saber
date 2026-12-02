import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:saber/data/tasks/dav_contacts.dart';

void main() {
  test('vCard: Name, Nummern mit Bezeichnung, Kategorie, Foto', () {
    final photo = base64Encode([1, 2, 3, 4]);
    final vcf = 'BEGIN:VCARD\r\nVERSION:3.0\r\nUID:abc-1\r\nFN:Max Muster\r\nN:Muster;Max;;;\r\n'
        'TEL;TYPE=CELL:+49 171 1234567\r\nTEL;TYPE="WORK,VOICE":06131 99\r\nTEL;TYPE=FAX:06131 98\r\n'
        'CATEGORIES:Familie,starred\r\nPHOTO;ENCODING=b;TYPE=JPEG:$photo\r\nEND:VCARD\r\n'
        'BEGIN:VCARD\r\nVERSION:4.0\r\nUID:abc-2\r\nFN:Erika\\, Beispiel\r\nTEL;TYPE=home:0611 5\r\nPHOTO:data:image/jpeg;base64,$photo\r\nEND:VCARD';
    final l = DavContacts.parse(vcf);
    expect(l.length, 2);
    expect(l[0].name, 'Max Muster');
    expect(l[0].phones.length, 2);
    expect(l[0].phones[0].label, 'Mobil');
    expect(l[0].phones[1].label, 'Arbeit');
    expect(l[0].markedFavorite, isTrue);
    expect(l[0].photo, [1, 2, 3, 4]);
    expect(l[1].name, 'Erika, Beispiel');
    expect(l[1].markedFavorite, isFalse);
    expect(l[1].phones.single.label, 'Privat');
    expect(l[1].photo, [1, 2, 3, 4]);
  });

  test('Rundlauf als JSON, Initialen', () {
    const c = DavContact(uid: 'u', name: 'Max Muster', phones: [DavPhone('Mobil', '1')], categories: ['x']);
    final back = DavContact.fromJson(jsonDecode(jsonEncode(c.toJson())))!;
    expect(back.name, 'Max Muster');
    expect(back.phones.single.number, '1');
    expect(back.initials, 'MM');
  });
}
