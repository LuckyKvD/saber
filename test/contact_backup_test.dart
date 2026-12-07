import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:saber/data/android_contacts.dart';
import 'package:saber/data/tasks/contact_backup.dart';
import 'package:saber/data/tasks/dav_contacts.dart';

void main() {
  test('Sicherung enthält alle Kontakte mit Konto, Feldern und Foto', () async {
    final list = [
      const AndroidContact(id: 1, account: 'a@example.org', type: 'com.google', name: 'Anna Beispiel', first: 'Anna', last: 'Beispiel', phones: [DavPhone('Mobil', '0171 1')], emails: ['a@x.de'], hasPhoto: true, birthday: '2001-05-17'),
      const AndroidContact(id: 2, account: '', type: '', name: 'Firma GmbH', org: 'Firma GmbH'),
    ];
    var progress = 0;
    final text = await ContactBackup.build(list, photoOf: (c) async => Uint8List.fromList([1, 2, 3]), onProgress: (d, t) => progress = d, now: DateTime.utc(2026, 12, 7));
    expect('BEGIN:VCARD'.allMatches(text).length, 2);
    expect('END:VCARD'.allMatches(text).length, 2);
    expect(text, contains('FN:Anna Beispiel'));
    expect(text, contains('TEL;TYPE=CELL:0171 1'));
    expect(text, contains('BDAY:2001-05-17'));
    expect(text, contains('PHOTO'));
    expect(text, contains('X-FEDER-KONTO:Google · a@example.org'));
    expect(text, contains('X-FEDER-KONTO:Nur Gerät'));
    expect(progress, 2);
  });

  test('Dateiname trägt das Datum', () {
    expect(ContactBackup.fileName(DateTime(2026, 12, 7)), 'Kontakte-Sicherung-2026-12-07.vcf');
  });
}
