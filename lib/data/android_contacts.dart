import 'dart:convert';
import 'dart:io';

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
      phones: [
        for (final p in (o['phones'] as List? ?? const []))
          if (p is List && p.length == 2) DavPhone(_phoneLabel((p[0] as num?)?.toInt() ?? 0), '${p[1]}'),
      ],
      emails: [for (final e in (o['emails'] as List? ?? const [])) '$e'],
      groups: [for (final g in (o['groups'] as List? ?? const [])) '$g'],
    );
  }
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
