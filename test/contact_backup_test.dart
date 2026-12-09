import 'dart:io';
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

  test('Alte Sicherungsdateien werden gelöscht, neue und fremde Dateien bleiben', () async {
    final dir = await Directory.systemTemp.createTemp('feder-backup-test');
    addTearDown(() => dir.delete(recursive: true));
    final old = File('${dir.path}/Kontakte-Sicherung-2026-12-01.vcf')..writeAsStringSync('x');
    final fresh = File('${dir.path}/Kontakte-Sicherung-2026-12-09.vcf')..writeAsStringSync('x');
    final other = File('${dir.path}/anderes.vcf')..writeAsStringSync('x');
    old.setLastModifiedSync(DateTime.now().subtract(const Duration(days: 3)));
    other.setLastModifiedSync(DateTime.now().subtract(const Duration(days: 3)));
    expect(await ContactBackup.cleanOld(dir), 1);
    expect(old.existsSync(), isFalse);
    expect(fresh.existsSync(), isTrue);
    expect(other.existsSync(), isTrue);
  });
}
