import 'dart:convert';
import 'dart:io';

import 'package:enough_mail/enough_mail.dart' hide MailAccount;
import 'package:flutter_test/flutter_test.dart';
import 'package:saber/data/mail/mail_account.dart';
import 'package:saber/data/mail/mail_compose.dart';
import 'package:saber/data/mail/mail_db.dart';
import 'package:saber/data/mail/mail_sync.dart';
import 'package:saber/pages/mail/mail_compose_page.dart';

final _acc = MailAccount(id: 'a1', name: 'Max Muster', email: 'max@example.org', imapHost: 'imap.example.org', smtpHost: 'smtp.example.org', user: 'max@example.org', password: 'x');

void main() {
  test('Delta zu HTML: Fett, Link, Liste, Überschrift, Escaping', () {
    final html = deltaToHtml([
      {'insert': 'Hallo '},
      {'insert': 'Welt', 'attributes': {'bold': true}},
      {'insert': ' <&>\n'},
      {'insert': 'Punkt eins'},
      {'insert': '\n', 'attributes': {'list': 'bullet'}},
      {'insert': 'Punkt zwei'},
      {'insert': '\n', 'attributes': {'list': 'bullet'}},
      {'insert': 'Seite', 'attributes': {'link': 'https://example.org'}},
      {'insert': '\n'},
    ]);
    expect(html, contains('<b>Welt</b>'));
    expect(html, contains('&lt;&amp;&gt;'));
    expect(html, contains('<ul><li>Punkt eins</li><li>Punkt zwei</li></ul>'));
    expect(html, contains('<a href="https://example.org">Seite</a>'));
  });

  test('Betreff, Adressen, E-Mail-Prüfung', () {
    expect(prefixedSubject('Termin', ComposeKind.antwort), 'AW: Termin');
    expect(prefixedSubject('Re: Termin', ComposeKind.antwort), 'Re: Termin');
    expect(prefixedSubject('Fwd: Termin', ComposeKind.weiterleiten), 'WG: Termin');
    final a = parseAddresses('Erika Muster <erika@example.org>, bob@example.org; ');
    expect(a.map((x) => x.email), ['erika@example.org', 'bob@example.org']);
    expect(a.first.personalName, 'Erika Muster');
    expect(isValidEmail('kein-at.example.org'), isFalse);
  });

  test('Eingebettete Bilder werden zu cid-Teilen, Mail enthält HTML, Text und Anhang', () {
    final png = base64.encode([137, 80, 78, 71, 13, 10, 26, 10]);
    final msg = buildMailMessage(
      account: _acc,
      to: [MailAddress('Erika', 'erika@example.org')],
      cc: const [],
      subject: 'Grüße',
      bodyHtml: '<div>Hallo</div><img src="data:image/png;base64,$png">',
      bodyText: 'Hallo',
      inReplyTo: '<abc@example.org>',
      references: '<abc@example.org>',
      attachments: [ComposeAttachment('Plan.pdf', utf8.encode('%PDF-1.4'), mime: 'application/pdf')],
    );
    final raw = msg.renderMessage();
    final back = MimeMessage.parseFromText(raw);
    expect(back.decodeSubject(), 'Grüße');
    expect(back.decodeTextHtmlPart(), contains('cid:'));
    expect(back.decodeTextHtmlPart(), isNot(contains('data:image')));
    expect(back.decodeTextPlainPart(), contains('Hallo'));
    expect(back.findContentInfo().map((i) => i.fileName), contains('Plan.pdf'));
    expect(raw, contains('In-Reply-To: <abc@example.org>'));
    expect(raw.toLowerCase(), isNot(contains('bcc:')));
  });

  test('Antwort an alle: eigene Adresse fällt raus, Zitat und Referenzen gesetzt', () {
    const raw = 'From: Erika <erika@example.org>\r\nTo: max@example.org, bob@example.org\r\nCc: carl@example.org\r\n'
        'Subject: Planung\r\nMessage-ID: <m1@example.org>\r\nContent-Type: text/plain; charset=utf-8\r\n\r\nHallo zusammen\r\n';
    final m = MimeMessage.parseFromText(raw);
    final h = MailHeader(acc: 'a1', path: 'INBOX', uid: 7, date: DateTime(2026, 12, 8, 9, 30), fromName: 'Erika', fromAddr: 'erika@example.org', to: '', subject: 'Planung', seen: true, flagged: false, answered: false, size: 1);
    final c = MailSync.contentOf(h, m);
    final d = draftFromMail(c, _acc, ComposeKind.alleAntworten);
    expect(d.to, contains('erika@example.org'));
    expect(d.cc, contains('bob@example.org'));
    expect(d.cc, contains('carl@example.org'));
    expect(d.cc, isNot(contains('max@example.org')));
    expect(d.subject, 'AW: Planung');
    expect(d.inReplyTo, '<m1@example.org>');
    expect(d.quoteHtml, contains('Hallo zusammen'));
    final f = draftFromMail(c, _acc, ComposeKind.weiterleiten);
    expect(f.to, isEmpty);
    expect(f.quoteHtml, contains('Weitergeleitete Nachricht'));
  });

  test('Entwürfe und Signatur in der verschlüsselten Datenbank', () {
    final tmp = Directory.systemTemp.createTempSync('post4');
    final db = MailDb.open('${tmp.path}/c.db', List<int>.generate(32, (i) => 3 * i));
    db.setSignature('a1', '<b>Max</b>');
    expect(db.signature('a1'), '<b>Max</b>');
    final d = ComposeDraft(accountId: 'a1', to: 'erika@example.org', subject: 'Test', deltaJson: '[{"insert":"x\\n"}]');
    db.saveDraft(d);
    expect(db.drafts().single.subject, 'Test');
    db.deleteDraft(d.id);
    expect(db.drafts(), isEmpty);
    db.close();
    tmp.deleteSync(recursive: true);
  });
}
