import 'dart:convert';
import 'dart:io';

import 'package:enough_mail/enough_mail.dart' hide MailAccount;
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:saber/pages/mail/mail_image.dart';
import 'package:saber/pages/mail/mail_folder_panel.dart';
import 'package:saber/pages/mail/mail_to_feder.dart';
import 'package:saber/data/mail/mail_extract.dart';
import 'package:saber/data/mail/mail_pins.dart';
import 'package:saber/data/mail/mail_account.dart';
import 'package:saber/data/mail/mail_compose.dart';
import 'package:saber/data/mail/mail_db.dart';
import 'package:saber/data/mail/mail_sync.dart';
import 'package:saber/data/documents.dart';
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
    // Ohne Anhänge bleiben beide Entwürfe ohne Anhang, auch mit ausdrücklicher Auswahl.
    expect(draftFromMail(c, _acc, ComposeKind.antwort, attach: {0}).attachments, isEmpty);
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

  test('Freistellen entfernt Randhintergrund, behält Innenfläche, auch weiße Fläche im Motiv', () {
    final im = img.Image(width: 40, height: 40, numChannels: 3)..clear(img.ColorRgb8(255, 255, 255));
    img.fillRect(im, x1: 10, y1: 10, x2: 29, y2: 29, color: img.ColorRgb8(200, 0, 0));
    img.fillRect(im, x1: 18, y1: 18, x2: 21, y2: 21, color: img.ColorRgb8(255, 255, 255)); // eingeschlossenes Weiß
    final out = removeBackground(im, 20);
    expect(out.getPixel(0, 0).a, 0);
    expect(out.getPixel(20, 14).a, 255);
    expect(out.getPixel(19, 19).a, 255); // Innenweiß bleibt
  });

  test('Zuschneiden, Drehen, Größe; PNG bei Transparenz, Größenlimit wird eingehalten', () {
    final im = img.Image(width: 200, height: 100, numChannels: 3)..clear(img.ColorRgb8(10, 120, 200));
    final out = applyOps(im, const MailImageOps(left: 0.25, right: 0.25, rotate: 90, width: 30));
    expect(out.width, 30);
    expect(out.height, 30); // 100x100 nach Zuschnitt, quadratisch, auf Breite 30
    final big = img.Image(width: 600, height: 600, numChannels: 4);
    for (final p in big) {
      p.setRgba((p.x * 7) % 256, (p.y * 13) % 256, (p.x + p.y) % 256, p.x < 3 ? 0 : 255);
    }
    final e = encodeEdited(big, maxBytes: 40 * 1024);
    expect(e.mime, 'image/png');
    expect(e.bytes.length <= 40 * 1024 || e.width <= 40, isTrue);
  });

  test('Quill-Farben (#AARRGGBB) werden zu CSS-Farben, Schriften zu Mail-Schriftfamilien', () {
    expect(cssColor('#FF0000FF'), '#0000ff'); // Quill: Blau
    expect(cssColor('#FF00AA00'), '#00aa00');
    expect(cssColor('#f44336'), '#f44336');
    expect(cssColor('#abc'), '#aabbcc');
    expect(cssColor('red; background:url(x)'), isNull);
    final html = deltaToHtml([
      {'insert': 'Hallo', 'attributes': {'color': '#FF1B5E20', 'size': '22', 'font': 'Neucha'}},
      {'insert': '\n'},
    ]);
    expect(html, contains('color:#1b5e20'));
    expect(html, contains('font-size:22px'));
    expect(html, contains('cursive'));
  });

  test('Entwurf behält Anhänge', () {
    final d = ComposeDraft(accountId: 'a1', attachments: [ComposeAttachment('x.txt', utf8.encode('abc'), mime: 'text/plain')]);
    final back = ComposeDraft.fromJson(jsonDecode(jsonEncode(d.toJson())) as Map<String, dynamic>);
    expect(back.attachments.single.name, 'x.txt');
    expect(utf8.decode(back.attachments.single.bytes), 'abc');
  });

  test('Favoriten-Ordner: umschalten, speichern, konto-übergreifend', () {
    final tmp = Directory.systemTemp.createTempSync('fav');
    final db = MailDb.open('${tmp.path}/c.db', List<int>.generate(32, (i) => 5 * i));
    expect(db.favoriteKeys(), isEmpty);
    db.toggleFavorite('a1', 'INBOX.Einkauf');
    db.toggleFavorite('a2', 'INBOX');
    expect(db.isFavorite('a1', 'INBOX.Einkauf'), isTrue);
    expect(db.favoriteKeys(), ['a1|INBOX.Einkauf', 'a2|INBOX']);
    db.toggleFavorite('a1', 'INBOX.Einkauf');
    expect(db.isFavorite('a1', 'INBOX.Einkauf'), isFalse);
    expect(db.favoriteKeys(), ['a2|INBOX']);
    db.close();
    tmp.deleteSync(recursive: true);
  });

  test('Mail als Text und als Dokument-Delta', () {
    const raw = 'From: Erika <erika@example.org>\r\nTo: max@example.org\r\nSubject: Planung\r\nContent-Type: text/plain; charset=utf-8\r\n\r\nHallo zusammen\r\n';
    final m = MimeMessage.parseFromText(raw);
    final h = MailHeader(acc: 'a1', path: 'INBOX', uid: 1, date: DateTime(2026, 12, 8, 9, 5), fromName: 'Erika', fromAddr: 'erika@example.org', to: '', subject: 'Planung', seen: true, flagged: false, answered: false, size: 1);
    final c = MailSync.contentOf(h, m);
    final t = mailAsText(c);
    expect(t, contains('Betreff: Planung'));
    expect(t, contains('08.12.2026 09:05'));
    expect(t, endsWith('Hallo zusammen'));
    final delta = mailToDocDelta(c);
    expect(delta.first['insert'], 'Planung');
    expect(delta.last['insert'], endsWith('\n'));
    expect(FederDoc.fromJsonString((FederDoc(delta: delta)).toJsonString()).delta.length, delta.length);
  });

  test('HTML-Tabellen, Texttabellen und CSV werden erkannt', () {
    const html = '<p>Hallo</p><table><tr><th>Artikel</th><th>Preis</th></tr><tr><td>Stift</td><td>1,50</td></tr><tr><td colspan="2">Summe</td></tr></table>'
        '<table><tr><td><table><tr><td>Layout</td></tr></table></td></tr></table>';
    final t = tablesFromHtml(html);
    expect(t.length, 1); // die Layout-Tabelle mit verschachtelter Tabelle zählt nicht
    expect(t.first[1], ['Stift', '1,50']);
    expect(t.first[2], ['Summe', '']);
    expect(tableFromText('Name;Betrag\nA;1\nB;2'), [['Name', 'Betrag'], ['A', '1'], ['B', '2']]);
    expect(tableFromText('Das ist ein normaler Satz.\nUnd noch einer.'), isNull);
    expect(parseCsv('a,b,"c,d"\n1,2,"x ""y"""\n'), [['a', 'b', 'c,d'], ['1', '2', 'x "y"']]);
    expect(safeCell('=HYPERLINK("x")'), ' =HYPERLINK("x")');
    expect(safeCell('  Text '), 'Text');
  });

  test('Angeheftete Mails stehen oben, auch außerhalb der geladenen Liste', () {
    final tmp = Directory.systemTemp.createTempSync('pins');
    final db = MailDb.open('${tmp.path}/c.db', List<int>.generate(32, (i) => 7 * i));
    MailHeader h(int uid, int day) => MailHeader(acc: 'a1', path: 'INBOX', uid: uid, date: DateTime(2026, 1, day), fromName: 'X', fromAddr: 'x@example.org', to: '', subject: 'M$uid', seen: true, flagged: false, answered: false, size: 1);
    final all = [h(1, 1), h(2, 2), h(3, 3)];
    db.upsertHeaders(all);
    db.setPinned([all[0]], true); // älteste Mail
    final shown = db.withPinsFirst([all[2], all[1]], [('a1', 'INBOX')]); // geladene Liste enthält die älteste nicht
    expect(shown.map((x) => x.uid), [1, 3, 2]);
    expect(db.isPinned(all[0]), isTrue);
    db.setPinned([all[0]], false);
    expect(db.withPinsFirst([all[2]], [('a1', 'INBOX')]).map((x) => x.uid), [3]);
    db.close();
    tmp.deleteSync(recursive: true);
  });

  test('Geplante Mails: speichern, nicht vor der Zeit senden, Fehler vermerken, Entwurf behält Anhang', () async {
    final tmp = Directory.systemTemp.createTempSync('sched');
    final db = MailDb.open('${tmp.path}/c.db', List<int>.generate(32, (i) => (9 * i) % 256));
    final d = ComposeDraft(accountId: 'a1', to: 'erika@example.org', subject: 'Später', attachments: [ComposeAttachment('x.txt', utf8.encode('abc'))]);
    final at = DateTime(2030, 1, 1, 9);
    db.schedule(d, at);
    final l = db.scheduled();
    expect(l.single.at, at);
    expect(l.single.draft.attachments.single.name, 'x.txt');
    expect(await db.sendDue([_acc], now: DateTime(2029, 12, 31)), 0); // noch nicht fällig
    expect(db.scheduled().single.error, isNull);
    expect(await db.sendDue([], now: DateTime(2030, 1, 2)), 0); // fällig, aber Konto fehlt
    expect(db.scheduled().single.error, contains('Konto'));
    db.unschedule(d.id);
    expect(db.scheduled(), isEmpty);
    db.close();
    tmp.deleteSync(recursive: true);
  });

  test('Mail aus Entwurf bauen: Signatur, Empfänger inkl. Bcc, Betreff', () {
    final tmp = Directory.systemTemp.createTempSync('bld');
    final db = MailDb.open('${tmp.path}/c.db', List<int>.generate(32, (i) => (11 * i) % 256));
    db.setSignature('a1', '<b>Max</b>');
    final d = ComposeDraft(accountId: 'a1', to: 'erika@example.org', bcc: 'bob@example.org', subject: 'Hallo', deltaJson: '[{"insert":"Guten Tag\\n"}]');
    final b = buildMessageFromDraft(d, _acc, db);
    expect(b.recipients.map((a) => a.email), ['erika@example.org', 'bob@example.org']);
    final back = MimeMessage.parseFromText(b.message.renderMessage());
    expect(back.decodeTextPlainPart(), contains('Guten Tag'));
    expect(back.decodeTextPlainPart(), contains('Max'));
    expect(back.decodeTextHtmlPart(), contains('feder-signatur'));
    db.close();
    tmp.deleteSync(recursive: true);
  });

  test('Absendername: nur der eigene Name steht im Absender, nicht die Bezeichnung', () {
    MailAccount acc({String sender = ''}) => MailAccount(id: 'a', name: 'Privat', senderName: sender, email: 'kay@example.org', imapHost: 'h', smtpHost: 'h', user: 'u', password: 'p');
    MimeMessage build(MailAccount a) => buildMailMessage(account: a, to: [MailAddress(null, 'x@example.org')], cc: const [], subject: 's', bodyHtml: '<p>x</p>', bodyText: 'x');
    final withName = MimeMessage.parseFromText(build(acc(sender: 'Max Muster')).renderMessage());
    expect(withName.from!.single.personalName, 'Max Muster');
    expect(withName.from!.single.email, 'kay@example.org');
    final without = MimeMessage.parseFromText(build(acc()).renderMessage());
    expect(without.from!.single.personalName, isNull);
    expect(MailAccount.fromJson(acc(sender: 'Kay').toJson()).senderName, 'Kay');
    expect(MailAccount.fromJson(acc().toJson()).senderName, '');
  });
}
