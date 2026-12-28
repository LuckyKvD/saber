import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:saber/data/mail/mail_account.dart';
import 'package:saber/data/mail/mail_db.dart';
import 'package:saber/data/mail/mail_sync.dart';
import 'package:saber/data/net_errors.dart';
import 'package:saber/data/offline/offline_queue.dart';

final _acc = MailAccount(id: 'a1', name: 'Max', email: 'max@example.org', imapHost: 'imap.example.org', smtpHost: 'smtp.example.org', user: 'max@example.org', password: 'x');

MailHeader _h(int uid) => MailHeader(
  acc: 'a1',
  path: 'INBOX',
  uid: uid,
  date: DateTime(2026, 12, uid),
  fromName: 'Erika',
  fromAddr: 'erika@example.org',
  to: 'ich@example.org',
  subject: 'Betreff $uid',
  seen: false,
  flagged: false,
  answered: false,
  size: 100,
);

void main() {
  late Directory tmp;
  late MailDb db;
  late MailSync sync;
  setUp(() {
    tmp = Directory.systemTemp.createTempSync('mailq');
    db = MailDb.open('${tmp.path}/m.db', List<int>.generate(32, (i) => i + 1));
    db.replaceFolders('a1', const [MailFolder(acc: 'a1', path: 'INBOX', name: 'INBOX', flags: 'inbox')]);
    db.upsertHeaders([_h(1), _h(2), _h(3)]);
    OfflineQueue.instance = OfflineQueue(MemoryOfflineStore());
    NetErrors.markOffline(); // Netz gilt als weg: es wird sofort vorgemerkt, nichts geht ins Netz
    sync = MailSync(_acc, db);
  });
  tearDown(() {
    NetErrors.markOnline();
    db.close();
    tmp.deleteSync(recursive: true);
  });

  test('Gelesen ohne Netz: sofort in der Liste, als Änderung vorgemerkt', () async {
    await sync.setFlags(_h(1), seen: true);
    expect(db.headerAt('a1', 'INBOX', 1)!.seen, isTrue);
    final ops = await OfflineQueue.instance.ops(prefix: 'mail.');
    expect(ops.single.kind, 'mail.flags');
    expect(ops.single.data['seen'], 1);
    expect(ops.single.data['uids'], [1]);
    expect(ops.single.data['label'], 'Betreff 1');
  });

  test('Mehrere Markierungen derselben Mail werden zusammengefasst, neuere Werte gelten', () async {
    await sync.setFlags(_h(1), seen: true);
    await sync.setFlags(_h(1), flagged: true);
    await sync.setFlags(_h(1), seen: false);
    final ops = await OfflineQueue.instance.ops(prefix: 'mail.');
    expect(ops.length, 1);
    expect(ops.single.data['seen'], 0);
    expect(ops.single.data['flagged'], 1);
  });

  test('Alle gelesen ohne Netz: geladene Mails gelesen und vorgemerkt', () async {
    await sync.markAllRead('INBOX');
    expect(db.headers('a1', 'INBOX').every((x) => x.seen), isTrue);
    expect(db.unseenUids('a1', 'INBOX'), isEmpty);
    final op = (await OfflineQueue.instance.ops(prefix: 'mail.')).single;
    expect(op.kind, 'mail.flags');
    expect(op.data['seen'], 1);
    expect((op.data['uids']! as List).length, 3);
    // Nichts Ungelesenes mehr: es kommt nichts dazu.
    await sync.markAllRead('INBOX');
    expect((await OfflineQueue.instance.ops(prefix: 'mail.')).length, 1);
  });

  test('Verschieben und Löschen ohne Netz: Mail verschwindet sofort, Reihenfolge bleibt', () async {
    await sync.setFlags(_h(2), seen: true);
    await sync.move('INBOX', [2], 'Archiv');
    await sync.deleteForever('INBOX', [3]);
    expect(db.headers('a1', 'INBOX').map((x) => x.uid), [1]);
    final ops = await OfflineQueue.instance.ops(prefix: 'mail.');
    expect(ops.map((o) => o.kind), ['mail.flags', 'mail.move', 'mail.delete']);
    expect(ops[1].data['to'], 'Archiv');
  });

  test('Mehrere Mails zusammen bekommen eine Sammelzeile', () async {
    await sync.setFlagsBulk('INBOX', [1, 2, 3], seen: true);
    final op = (await OfflineQueue.instance.ops(prefix: 'mail.')).single;
    expect(op.data['label'], '3 Mails');
    expect(db.headers('a1', 'INBOX').every((x) => x.seen), isTrue);
  });

  test('Kontakt- und Aufgaben-Änderungen werden von der Mail-Übertragung nicht berührt', () async {
    await OfflineQueue.instance.enqueue('task.delete', {'href': 'x'});
    await sync.setFlags(_h(1), seen: true);
    expect(await OfflineQueue.instance.waiting(prefix: 'task.'), 1);
    expect(await OfflineQueue.instance.waiting(prefix: 'mail.'), 1);
  });
}
