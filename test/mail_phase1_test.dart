import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:saber/data/mail/mail_account.dart';
import 'package:saber/data/mail/mail_db.dart';
import 'package:saber/data/mail/mail_sync.dart';
import 'package:saber/data/mail/server_check.dart';

void main() {
  late Directory tmp;
  setUp(() => tmp = Directory.systemTemp.createTempSync('post'));
  tearDown(() => tmp.deleteSync(recursive: true));

  final key = List<int>.generate(32, (i) => i * 3);

  MailHeader h(int uid, {bool seen = false, int day = 1}) => MailHeader(
    acc: 'a1', path: 'INBOX', uid: uid, date: DateTime(2026, 12, day), fromName: 'Erika', fromAddr: 'erika@example.org',
    to: 'ich@example.org', subject: 'Betreff $uid', seen: seen, flagged: false, answered: false, size: 100,
  );

  test('Datenbank ist verschlüsselt und nur mit dem richtigen Schlüssel lesbar', () {
    final path = '${tmp.path}/post.db';
    final db = MailDb.open(path, key);
    db.replaceFolders('a1', const [MailFolder(acc: 'a1', path: 'INBOX', name: 'INBOX', flags: 'inbox')]);
    db.upsertHeaders([h(1), h(2, seen: true, day: 3)]);
    db.close();

    final head = File(path).readAsBytesSync().sublist(0, 16);
    expect(String.fromCharCodes(head), isNot(startsWith('SQLite format 3')));
    final raw = File(path).readAsStringSync(encoding: const Latin1Codec());
    expect(raw, isNot(contains('erika@example.org')));

    expect(() => MailDb.open(path, List<int>.filled(32, 7)), throwsA(anything));

    final again = MailDb.open(path, key);
    final list = again.headers('a1', 'INBOX');
    expect(list.map((x) => x.uid), [2, 1], reason: 'neueste zuerst');
    expect(list.first.seen, isTrue);
    again.close();
  });

  test('Abgleich-Bausteine: Flags, Entfernen, Konto löschen, Ordnerreihenfolge', () {
    final db = MailDb.open('${tmp.path}/p.db', key);
    db.replaceFolders('a1', const [
      MailFolder(acc: 'a1', path: 'Zeug', name: 'Zeug', flags: ''),
      MailFolder(acc: 'a1', path: 'Sent', name: 'Sent', flags: 'sent'),
      MailFolder(acc: 'a1', path: 'INBOX', name: 'INBOX', flags: 'inbox'),
    ]);
    expect(db.folders('a1').map((f) => f.path), ['INBOX', 'Sent', 'Zeug']);
    db.upsertHeaders([h(1), h(2), h(3)]);
    db.setFlags('a1', 'INBOX', {1: (seen: true, flagged: true, answered: false)});
    db.removeUids('a1', 'INBOX', [3]);
    expect(db.uids('a1', 'INBOX'), {1, 2});
    expect(db.headers('a1', 'INBOX').firstWhere((x) => x.uid == 1).flagged, isTrue);
    db.resetFolder('a1', 'INBOX', 42);
    expect(db.count('a1', 'INBOX'), 0);
    expect(db.uidValidity('a1', 'INBOX'), 42);
    db.replaceFolders('a1', const [MailFolder(acc: 'a1', path: 'INBOX', name: 'INBOX', flags: 'inbox')]);
    expect(db.folders('a1').length, 1);
    db.removeAccount('a1');
    expect(db.folders('a1'), isEmpty);
    db.close();
  });

  test('IMAP-Datum und HTML zu Text', () {
    expect(MailSync.imapDate(DateTime(2026, 6, 9)), '9-Jun-2026');
    final t = htmlToText('<html><head><style>p{}</style></head><body><p>Hallo&nbsp;Kay</p><ul><li>eins</li></ul><script>x()</script>Gr&uuml;&szlig;e &#8364;</body></html>');
    expect(t, contains('Hallo Kay'));
    expect(t, contains('• eins'));
    expect(t, contains('Grüße €'));
    expect(t, isNot(contains('x()')));
    expect(t, isNot(contains('p{}')));
  });

  test('Konto: JSON hin und zurück, kaputte Daten ergeben leere Liste', () {
    final a = MailAccount(id: 'x', name: 'Privat', email: 'a@example.org', imapHost: 'imap.example.org', smtpHost: 'smtp.example.org', user: 'a@example.org', password: 'pw', smtpSecurity: MailSecurity.startTls, smtpPort: 587, archivePath: 'Archiv');
    final b = MailAccounts.decode(r'[{"id":"x","imapHost":"imap.example.org","user":"u"}]');
    expect(b.single.imapPort, 993);
    expect(b.single.months, 6);
    final back = MailAccount.fromJson(a.toJson());
    expect(back.smtpSecurity, MailSecurity.startTls);
    expect(back.archivePath, 'Archiv');
    expect(MailAccounts.decode('kaputt'), isEmpty);
  });

  test('Phase 2: Monate rückwärts, Suchkriterien, lokale Suche und Ordner-Zeitraum', () {
    expect(MailSync.monthsAgo(DateTime(2026, 3, 31), 1), DateTime(2026, 2, 28));
    expect(MailSync.monthsAgo(DateTime(2026, 1, 15), 6), DateTime(2025, 7, 15));
    expect(MailSync.serverCriteria('Rechnung'), 'OR OR FROM "Rechnung" TO "Rechnung" SUBJECT "Rechnung"');
    expect(MailSync.serverCriteria('Müller', fullText: true), 'CHARSET UTF-8 TEXT "Müller"');
    expect(MailSync.imapQuote('a"b\\c'), '"a\\"b\\\\c"');

    final db = MailDb.open('${tmp.path}/s.db', key);
    db.replaceFolders('a1', const [MailFolder(acc: 'a1', path: 'INBOX', name: 'INBOX', flags: 'inbox')]);
    db.upsertHeaders([h(1), h(2)]);
    expect(db.search('a1', 'betreff 2').map((x) => x.uid), [2]);
    expect(db.search('a1', 'erika').length, 2);
    expect(db.search('a1', '100%'), isEmpty, reason: 'Platzhalter werden maskiert');
    expect(db.folderMonths('a1', 'INBOX'), isNull);
    db.setFolderMonths('a1', 'INBOX', 9);
    expect(db.folderMonths('a1', 'INBOX'), 9);
    db.close();
  });

  test('Konto: alte Angabe in Tagen wird zu Monaten', () {
    final b = MailAccounts.decode(r'[{"id":"x","imapHost":"i","user":"u","days":180}]');
    expect(b.single.months, 6);
  });
}
