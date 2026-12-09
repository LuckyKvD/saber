import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:saber/data/tasks/dav_contacts.dart';

/// Ein Kontakt aus dem Android-Telefonbuch (ein „Einzelkontakt“ eines Kontos).
class AndroidContact {
  const AndroidContact({
    required this.id,
    required this.account,
    required this.type,
    required this.name,
    this.phones = const [],
    this.emails = const [],
    this.groups = const [],
    this.org = '',
    this.hasPhoto = false,
    this.first = '',
    this.last = '',
    this.note = '',
    this.birthday = '',
    this.addresses = const [],
    this.urls = const [],
  });

  final int id;
  final String account;
  final String type;
  final String name;
  final List<DavPhone> phones;
  final List<String> emails;
  final List<String> groups;
  final String org;
  final bool hasPhoto;
  final String first;
  final String last;
  final String note;

  /// Geburtstag wie Android ihn liefert: `2001-05-17` oder ohne Jahr `--05-17`.
  final String birthday;

  /// Adressen: Art (1 privat, 2 Arbeit, 3 sonstige), Straße, Ort, Region, PLZ, Land.
  final List<AndroidAddress> addresses;
  final List<String> urls;

  /// Schlüssel des Kontos (Typ und Name).
  String get sourceKey => '$type|$account';

  /// Anzeigename: der Name, sonst Firma, sonst die erste Nummer.
  String get shownName {
    if (name.trim().isNotEmpty) return name.trim();
    if (org.trim().isNotEmpty) return org.trim();
    return phones.isNotEmpty ? phones.first.number : '';
  }

  static String _phoneLabel(int t) => switch (t) {
    2 => 'Mobil',
    3 => 'Arbeit',
    1 => 'Privat',
    12 => 'Haupt',
    4 || 5 || 13 => 'Fax',
    17 => 'Arbeit',
    _ => 'Telefon',
  };

  static AndroidContact? fromJson(Object? o) {
    if (o is! Map) return null;
    final id = o['id'];
    if (id is! num) return null;
    return AndroidContact(
      id: id.toInt(),
      account: '${o['acc'] ?? ''}',
      type: '${o['type'] ?? ''}',
      name: '${o['name'] ?? ''}',
      org: '${o['org'] ?? ''}',
      hasPhoto: o['photo'] == true,
      first: '${o['first'] ?? ''}',
      last: '${o['last'] ?? ''}',
      note: '${o['note'] ?? ''}',
      birthday: '${o['bday'] ?? ''}',
      urls: [for (final u in (o['urls'] as List? ?? const [])) '$u'],
      addresses: [
        for (final a in (o['adr'] as List? ?? const []))
          if (a is List && a.length >= 6) AndroidAddress(type: (a[0] as num?)?.toInt() ?? 3, street: '${a[1]}', city: '${a[2]}', region: '${a[3]}', zip: '${a[4]}', country: '${a[5]}'),
      ],
      phones: [
        for (final p in (o['phones'] as List? ?? const []))
          if (p is List && p.length == 2) DavPhone(_phoneLabel((p[0] as num?)?.toInt() ?? 0), '${p[1]}'),
      ],
      emails: [for (final e in (o['emails'] as List? ?? const [])) '$e'],
      groups: [for (final g in (o['groups'] as List? ?? const [])) '$g'],
    );
  }
}

/// Eine Adresse eines Android-Kontakts.
class AndroidAddress {
  const AndroidAddress({required this.type, this.street = '', this.city = '', this.region = '', this.zip = '', this.country = ''});
  final int type;
  final String street, city, region, zip, country;
}

/// Lesender Zugriff auf das Android-Telefonbuch (alle Konten).
abstract class AndroidContacts {
  static const _channel = MethodChannel('de.luckykvd.feder/contacts');

  static bool get supported => !kIsWeb && Platform.isAndroid;

  static Future<bool> requestPermission() async => (await Permission.contacts.request()).isGranted;

  static Future<List<AndroidContact>> read() async {
    final json = await _channel.invokeMethod<String>('read');
    return parse(json ?? '[]');
  }

  /// Kontotypen, aus denen Feder löschen darf: Google und Samsung. Nextcloud (DAVx5) und
  /// „nur Gerät“ nie; die Sperre gilt zusätzlich auch in der Android-Brücke.
  static bool deletable(String type) => const {'com.google', 'com.osp.app.signin', 'com.samsung.android.mobileservice'}.contains(type.toLowerCase());

  /// Löscht Einzelkontakte eines Kontos. Gibt die Zahl der gelöschten zurück.
  static Future<int> delete(List<int> ids, {required String type, required String account}) async {
    if (!deletable(type)) throw StateError('Aus diesem Konto löscht Feder nicht.');
    return await _channel.invokeMethod<int>('delete', {'ids': ids, 'type': type, 'account': account}) ?? 0;
  }

  /// Das Foto eines Einzelkontakts (groß, wenn vorhanden); null ohne Foto.
  static Future<Uint8List?> photo(int rawId) => _channel.invokeMethod<Uint8List>('photo', {'id': rawId});

  @visibleForTesting
  static List<AndroidContact> parse(String json) => [
    for (final e in jsonDecode(json) as List) ?AndroidContact.fromJson(e),
  ];

  /// Lesbarer Name eines Kontotyps. Die Typen sind Android-interne Namen; was nicht bekannt ist,
  /// wird roh angezeigt.
  static String label(String type, String account) {
    final t = type.toLowerCase();
    final base = switch (t) {
      'com.google' => 'Google',
      '' || 'com.android.localphone' || 'vnd.sec.contact.phone' || 'com.samsung.android.local' => 'Nur Gerät',
      'com.osp.app.signin' || 'com.samsung.android.mobileservice' => 'Samsung',
      'bitfire.at.davdroid' => 'DAVx5 (Nextcloud)',
      _ => type,
    };
    return account.isEmpty ? base : '$base · $account';
  }
}
