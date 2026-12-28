import 'dart:convert';
import 'dart:math';

import 'package:saber/data/mail/server_check.dart';
import 'package:saber/data/prefs.dart';

/// Ein privates IMAP-/SMTP-Konto. Liegt komplett (inkl. Passwort) im sicheren
/// Speicher des Geräts, nie in Dateien, nie im Sync.
class MailAccount {
  MailAccount({
    required this.id,
    required this.name,
    this.senderName = '',
    required this.email,
    required this.imapHost,
    this.imapPort = 993,
    this.imapSecurity = MailSecurity.sslTls,
    required this.smtpHost,
    this.smtpPort = 465,
    this.smtpSecurity = MailSecurity.sslTls,
    required this.user,
    required this.password,
    this.archivePath,
    this.months = 6,
    this.inUnified = true,
    this.countBadge = true,
    this.color,
  });

  /// Zufällige interne Kennung (nicht die Adresse), u. a. für Rückverweise.
  final String id;
  final String name;

  /// Name, der beim Senden im Absender steht („Vorname Nachname <adresse>“). Getrennt von der
  /// Bezeichnung [name], die nur in der Kontenliste erscheint.
  final String senderName;
  final String email;
  final String imapHost;
  final int imapPort;
  final MailSecurity imapSecurity;
  final String smtpHost;
  final int smtpPort;
  final MailSecurity smtpSecurity;
  final String user;
  final String password;

  /// Selbst gewählter Archivordner (der Server markiert keinen).
  final String? archivePath;

  /// Grundzeitraum für Kopfzeilen in Monaten (je Ordner erweiterbar).
  final int months;

  /// Erscheint im Sammeleingang „Alle Posteingänge“.
  final bool inUnified;

  /// Zählt in der roten Zahl in der obersten Leiste.
  final bool countBadge;

  /// Farbe des Randstreifens (ARGB); null = automatisch aus der Kennung.
  final int? color;

  static String newId() {
    final r = Random.secure();
    return List.generate(12, (_) => r.nextInt(256).toRadixString(16).padLeft(2, '0')).join();
  }

  MailAccount copyWith({String? archivePath, bool clearArchive = false, int? months, bool? inUnified, bool? countBadge, int? color, bool clearColor = false}) => MailAccount(
    id: id,
    name: name,
    senderName: senderName,
    email: email,
    imapHost: imapHost,
    imapPort: imapPort,
    imapSecurity: imapSecurity,
    smtpHost: smtpHost,
    smtpPort: smtpPort,
    smtpSecurity: smtpSecurity,
    user: user,
    password: password,
    archivePath: clearArchive ? null : (archivePath ?? this.archivePath),
    months: months ?? this.months,
    inUnified: inUnified ?? this.inUnified,
    countBadge: countBadge ?? this.countBadge,
    color: clearColor ? null : (color ?? this.color),
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    if (senderName.isNotEmpty) 'senderName': senderName,
    'email': email,
    'imapHost': imapHost,
    'imapPort': imapPort,
    'imapSecurity': imapSecurity.name,
    'smtpHost': smtpHost,
    'smtpPort': smtpPort,
    'smtpSecurity': smtpSecurity.name,
    'user': user,
    'password': password,
    if (archivePath != null) 'archivePath': archivePath,
    'months': months,
    'inUnified': inUnified,
    'countBadge': countBadge,
    if (color != null) 'color': color,
  };

  static MailSecurity _sec(Object? v) =>
      MailSecurity.values.firstWhere((s) => s.name == v, orElse: () => MailSecurity.sslTls);

  factory MailAccount.fromJson(Map<String, dynamic> j) => MailAccount(
    id: j['id'] as String,
    name: (j['name'] as String?) ?? '',
    senderName: (j['senderName'] as String?) ?? '',
    email: (j['email'] as String?) ?? '',
    imapHost: j['imapHost'] as String,
    imapPort: (j['imapPort'] as num?)?.toInt() ?? 993,
    imapSecurity: _sec(j['imapSecurity']),
    smtpHost: (j['smtpHost'] as String?) ?? '',
    smtpPort: (j['smtpPort'] as num?)?.toInt() ?? 465,
    smtpSecurity: _sec(j['smtpSecurity']),
    user: j['user'] as String,
    password: (j['password'] as String?) ?? '',
    archivePath: j['archivePath'] as String?,
    inUnified: (j['inUnified'] as bool?) ?? true,
    countBadge: (j['countBadge'] as bool?) ?? true,
    color: (j['color'] as num?)?.toInt(),
    months: (j['months'] as num?)?.toInt() ?? (((j['days'] as num?)?.toInt() ?? 180) / 30).round().clamp(1, 1200),
  );

  String get label => name.isNotEmpty ? name : email;
}

/// Liest und schreibt die Kontenliste im sicheren Speicher.
class MailAccounts {
  MailAccounts._();

  static Future<List<MailAccount>> load() async {
    if (!stows.mailAccounts.loaded) await stows.mailAccounts.waitUntilRead();
    return decode(stows.mailAccounts.value);
  }

  static List<MailAccount> decode(String raw) {
    try {
      final list = jsonDecode(raw.isEmpty ? '[]' : raw) as List;
      return [for (final e in list) MailAccount.fromJson((e as Map).cast<String, dynamic>())];
    } catch (_) {
      return [];
    }
  }

  static Future<void> save(List<MailAccount> accounts) async {
    stows.mailAccounts.value = jsonEncode([for (final a in accounts) a.toJson()]);
    // Sofort-Abruf: Konten neu laden (eigener Dienst).
    onChanged?.call();
  }

  /// Wird nach dem Speichern aufgerufen (vom Sofort-Abruf gesetzt).
  static void Function()? onChanged;

  static Future<void> upsert(MailAccount a) async {
    final all = await load();
    final i = all.indexWhere((x) => x.id == a.id);
    if (i >= 0) {
      all[i] = a;
    } else {
      all.add(a);
    }
    await save(all);
  }

  static Future<void> remove(String id) async {
    final all = await load()..removeWhere((x) => x.id == id);
    await save(all);
  }
}
