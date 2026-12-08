import 'dart:io';

import 'package:enough_mail/enough_mail.dart' hide MailAccount;
import 'package:flutter_test/flutter_test.dart';
import 'package:saber/data/mail/folder_tree.dart';
import 'package:saber/data/mail/mail_account.dart';
import 'package:saber/data/mail/mail_cache.dart';
import 'package:saber/data/mail/mail_db.dart';
import 'package:saber/data/mail/mail_html.dart';
import 'package:saber/data/mail/mail_sync.dart';

MailHeader _h(int uid, {bool seen = false, bool flagged = false}) => MailHeader(
  acc: 'a1', path: 'INBOX', uid: uid, date: DateTime(2026, 12, uid), fromName: 'A', fromAddr: 'a@example.org',
  to: '', subject: 's$uid', seen: seen, flagged: flagged, answered: false, size: 1,
);

void main() {
  group('HTML-Bereinigung', () {
    test('Skripte, Formulare, Ereignisse und javascript:-Links fliegen raus', () {
      final c = sanitizeMailHtml(
        '<p onclick="x()">Hallo</p><script>alert(1)</script><form><input></form>'
        '<a href="javascript:alert(1)">böse</a><a href="https://example.org/a">gut</a><iframe src="https://x"></iframe>',
      );
      expect(c.html, contains('Hallo'));
      expect(c.html, isNot(contains('onclick')));
      expect(c.html, isNot(contains('script')));
      expect(c.html, isNot(contains('<form')));
      expect(c.html, isNot(contains('iframe')));
      expect(c.html, isNot(contains('javascript:')));
      expect(c.html, contains('href="https://example.org/a"'));
    });

    test('Externe Bilder blockiert, Zählpixel entfernt, mit Freigabe geladen', () {
      const src = '<img src="https://t.example.org/p.gif" width="1" height="1"><img src="https://example.org/b.png" alt="Logo">'
          '<div style="background:url(https://example.org/bg.png)">x</div>';
      final blocked = sanitizeMailHtml(src);
      expect(blocked.blockedRemote, isTrue);
      expect(blocked.html, isNot(contains('https://')));
      expect(blocked.html, contains('[Bild: Logo]'));
      final allowed = sanitizeMailHtml(src, allowRemote: true);
      expect(allowed.blockedRemote, isFalse);
      expect(allowed.html, contains('https://example.org/b.png'));
    });

    test('cid-Bilder werden eingebettet, unbekannte entfernt', () {
      final c = sanitizeMailHtml('<img src="cid:logo@x"><img src="cid:fehlt">', cidImages: {'logo@x': 'data:image/png;base64,AAAA'});
      expect(c.html, contains('data:image/png;base64,AAAA'));
      expect(c.html, isNot(contains('cid:')));
      expect(c.blockedRemote, isFalse);
    });
  });

  test('Mail zerlegen: Text, HTML, eingebettetes Bild, Anhang', () {
    const raw = 'From: Erika <erika@example.org>\r\n'
        'To: ich@example.org\r\n'
        'Subject: Test\r\n'
        'MIME-Version: 1.0\r\n'
        'Content-Type: multipart/mixed; boundary="AAA"\r\n'
        '\r\n'
        '--AAA\r\n'
        'Content-Type: multipart/related; boundary="BBB"\r\n'
        '\r\n'
        '--BBB\r\n'
        'Content-Type: text/html; charset=utf-8\r\n'
        '\r\n'
        '<p>Grüße <img src="cid:bild1"></p>\r\n'
        '--BBB\r\n'
        'Content-Type: image/png\r\n'
        'Content-ID: <bild1>\r\n'
        'Content-Transfer-Encoding: base64\r\n'
        '\r\n'
        'iVBORw0KGgo=\r\n'
        '--BBB--\r\n'
        '--AAA\r\n'
        'Content-Type: application/pdf; name="Rechnung.pdf"\r\n'
        'Content-Disposition: attachment; filename="Rechnung.pdf"\r\n'
        'Content-Transfer-Encoding: base64\r\n'
        '\r\n'
        'JVBERi0xLjQ=\r\n'
        '--AAA--\r\n';
    final m = MimeMessage.parseFromText(raw);
    final c = MailSync.contentOf(_h(1), m);
    expect(c.html, contains('Grüße'));
    expect(c.text, contains('Grüße'), reason: 'Text aus HTML gewonnen');
    expect(c.cidImages.keys, contains('bild1'));
    expect(c.attachments.single.name, 'Rechnung.pdf');
    expect(String.fromCharCodes(c.attachmentBytes(c.attachments.single)!), startsWith('%PDF'));
    expect(c.from, contains('erika@example.org'));
  });

  test('Ordnerbaum: Eltern vor Kindern, Zwischenebenen, Aufklappen', () {
    const fs = [
      MailFolder(acc: 'a', path: 'INBOX', name: 'INBOX', flags: 'inbox', sep: '.'),
      MailFolder(acc: 'a', path: 'Einkauf.Ebay', name: 'Ebay', flags: '', sep: '.'),
      MailFolder(acc: 'a', path: 'Einkauf.Amazon', name: 'Amazon', flags: '', sep: '.'),
      MailFolder(acc: 'a', path: 'Trash', name: 'Trash', flags: 'trash', sep: '.'),
    ];
    final tree = buildFolderTree(fs);
    expect(tree.map((n) => '${n.depth}:${n.label}'), ['0:INBOX', '0:Trash', '0:Einkauf', '1:Amazon', '1:Ebay']);
    final einkauf = tree.firstWhere((n) => n.path == 'Einkauf');
    expect(einkauf.folder, isNull, reason: 'Zwischenebene ohne eigenen Ordner');
    expect(einkauf.hasChildren, isTrue);
    expect(visibleFolderNodes(tree, {}).map((n) => n.path), ['INBOX', 'Trash', 'Einkauf']);
    expect(visibleFolderNodes(tree, {'Einkauf'}).length, 5);
  });

  test('Filter in der Liste', () {
    final tmp = Directory.systemTemp.createTempSync('post3');
    final db = MailDb.open('${tmp.path}/f.db', List<int>.generate(32, (i) => i));
    db.replaceFolders('a1', const [MailFolder(acc: 'a1', path: 'INBOX', name: 'INBOX', flags: 'inbox', sep: '.')]);
    db.upsertHeaders([_h(1), _h(2, seen: true), _h(3, seen: true, flagged: true)]);
    expect(db.headers('a1', 'INBOX', filter: MailFilter.unread).map((x) => x.uid), [1]);
    expect(db.count('a1', 'INBOX', filter: MailFilter.read), 2);
    expect(db.headers('a1', 'INBOX', filter: MailFilter.flagged).map((x) => x.uid), [3]);
    expect(db.unifiedCount(['a1'], filter: MailFilter.unread), 1);
    expect(db.folders('a1').single.sep, '.');
    db.close();
    tmp.deleteSync(recursive: true);
  });

  test('Schlüssel im Zwischenspeicher hängt an UIDVALIDITY', () {
    expect(MailCache.keyFor('a', 'INBOX', 1, 5), isNot(MailCache.keyFor('a', 'INBOX', 2, 5)));
    expect(MailCache.keyFor('a', 'INBOX', 1, 5), MailCache.keyFor('a', 'INBOX', 1, 5));
  });

  test('Anhang-Kennzeichen, Markieren, Sammeleingang-Schalter', () {
    final tmp = Directory.systemTemp.createTempSync('post3b');
    final db = MailDb.open('${tmp.path}/a.db', List<int>.generate(32, (i) => i + 1));
    db.replaceFolders('a1', const [MailFolder(acc: 'a1', path: 'INBOX', name: 'INBOX', flags: 'inbox')]);
    db.upsertHeaders([_h(1), _h(2)]);
    expect(db.uidsWithoutAttachInfo('a1', 'INBOX'), [2, 1]);
    db.setAttach('a1', 'INBOX', {1: true, 2: false});
    expect(db.uidsWithoutAttachInfo('a1', 'INBOX'), isEmpty);
    expect(db.headers('a1', 'INBOX').firstWhere((x) => x.uid == 1).hasAttachment, isTrue);
    db.setFlagged('a1', 'INBOX', 2, seen: true, flagged: true);
    final h2 = db.headers('a1', 'INBOX').firstWhere((x) => x.uid == 2);
    expect(h2.seen && h2.flagged, isTrue);
    db.close();
    tmp.deleteSync(recursive: true);

    final a = MailAccounts.decode(r'[{"id":"x","imapHost":"i","user":"u"},{"id":"y","imapHost":"i","user":"u","inUnified":false}]');
    expect(a.map((x) => x.inUnified), [true, false]);
    expect(MailAccount.fromJson(a[1].toJson()).inUnified, isFalse);
  });

  test('Anhang über BODYSTRUCTURE erkennbar (vollständige Mail)', () {
    final m = MimeMessage.parseFromText('Subject: x\r\nContent-Type: multipart/mixed; boundary="Q"\r\n\r\n--Q\r\nContent-Type: text/plain\r\n\r\nhallo\r\n--Q\r\nContent-Type: application/pdf\r\nContent-Disposition: attachment; filename="a.pdf"\r\n\r\nx\r\n--Q--\r\n');
    expect(m.hasAttachments(), isTrue);
  });
}
