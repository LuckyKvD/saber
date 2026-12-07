import 'dart:typed_data';

import 'package:saber/data/android_contacts.dart';
import 'package:saber/data/tasks/dav_contacts.dart';

/// Sicherung des Android-Telefonbuchs als eine vCard-Datei (.vcf, vCard 3.0).
/// Die Datei lässt sich in jede Kontakte-App importieren. Sie enthält je Kontakt Name, Firma,
/// Nummern, E-Mails, Adressen, Webseiten, Geburtstag, Gruppen, Notiz und (wenn vorhanden) das Foto;
/// als Kontoangabe steht `X-FEDER-KONTO` darin, damit sich die Herkunft später nachvollziehen lässt.
abstract class ContactBackup {
  /// Baut die Datei. [photoOf] liefert das Foto eines Einzelkontakts (null = keins).
  static Future<String> build(
    List<AndroidContact> contacts, {
    Future<Uint8List?> Function(AndroidContact c)? photoOf,
    void Function(int done, int total)? onProgress,
    DateTime? now,
  }) async {
    final out = StringBuffer();
    var done = 0;
    for (final c in contacts) {
      Uint8List? photo;
      if (c.hasPhoto && photoOf != null) {
        try {
          photo = await photoOf(c);
        } on Object {
          photo = null;
        }
      }
      final card = DavContacts.buildCard(
        uid: 'android-${c.sourceKey.hashCode.toUnsigned(32).toRadixString(16)}-${c.id}',
        first: c.first,
        last: c.last,
        org: c.org,
        displayName: c.shownName,
        phones: c.phones,
        emails: c.emails,
        groups: c.groups,
        note: c.note,
        birthday: c.birthday,
        addresses: [for (final a in c.addresses) ['${a.type}', a.street, a.city, a.region, a.zip, a.country]],
        urls: c.urls,
        photo: photo,
        now: now,
      );
      final konto = AndroidContacts.label(c.type, c.account).replaceAll(RegExp(r'[\r\n]'), ' ');
      out.write(card.replaceFirst('END:VCARD', 'X-FEDER-KONTO:${DavContacts.escape(konto)}\r\nEND:VCARD'));
      onProgress?.call(++done, contacts.length);
    }
    return out.toString();
  }

  /// Dateiname mit Datum.
  static String fileName(DateTime now) {
    String two(int n) => n.toString().padLeft(2, '0');
    return 'Kontakte-Sicherung-${now.year}-${two(now.month)}-${two(now.day)}.vcf';
  }
}
