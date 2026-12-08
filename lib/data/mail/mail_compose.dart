import 'dart:async';
import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:enough_mail/enough_mail.dart' hide MailAccount;
import 'package:saber/data/mail/mail_account.dart';
import 'package:saber/data/mail/mail_db.dart';
import 'package:saber/data/mail/mail_html.dart';
import 'package:saber/data/mail/mail_sync.dart';
import 'package:saber/data/mail/server_check.dart';

/// Anhang beim Schreiben (liegt nur im Speicher).
class ComposeAttachment {
  ComposeAttachment(this.name, this.bytes, {String? mime}) : mime = mime ?? MediaType.guessFromFileName(name).text;
  final String name;
  final Uint8List bytes;
  final String mime;
}

/// Art der neuen Mail.
enum ComposeKind { neu, antwort, alleAntworten, weiterleiten }

/// Alles, was eine Mail beim Schreiben ausmacht. Lässt sich als Entwurf speichern
/// (ohne Anhänge, die bleiben nur im Speicher).
class ComposeDraft {
  ComposeDraft({
    String? id,
    required this.accountId,
    this.to = '',
    this.cc = '',
    this.bcc = '',
    this.subject = '',
    this.deltaJson,
    this.quoteHtml = '',
    this.inReplyTo,
    this.references,
    this.replyPath,
    this.replyUid,
    this.kind = ComposeKind.neu,
    this.withSignature = true,
    List<ComposeAttachment>? attachments,
  }) : id = id ?? DateTime.now().microsecondsSinceEpoch.toRadixString(36),
       attachments = attachments ?? [];

  final String id;
  String accountId;
  String to, cc, bcc, subject;

  /// Inhalt des Editors (Quill-Delta als JSON).
  String? deltaJson;

  /// Zitat bzw. weitergeleitete Mail (bereits bereinigtes HTML), wird unter den Text gesetzt.
  String quoteHtml;
  String? inReplyTo, references, replyPath;
  int? replyUid;
  ComposeKind kind;
  bool withSignature;
  final List<ComposeAttachment> attachments;

  Map<String, dynamic> toJson() => {
    'id': id,
    'acc': accountId,
    'to': to,
    'cc': cc,
    'bcc': bcc,
    'subject': subject,
    'delta': deltaJson,
    'quote': quoteHtml,
    'irt': inReplyTo,
    'refs': references,
    'rpath': replyPath,
    'ruid': replyUid,
    'kind': kind.name,
    'sig': withSignature,
    'saved': DateTime.now().millisecondsSinceEpoch,
  };

  factory ComposeDraft.fromJson(Map<String, dynamic> j) => ComposeDraft(
    id: j['id'] as String?,
    accountId: j['acc'] as String? ?? '',
    to: j['to'] as String? ?? '',
    cc: j['cc'] as String? ?? '',
    bcc: j['bcc'] as String? ?? '',
    subject: j['subject'] as String? ?? '',
    deltaJson: j['delta'] as String?,
    quoteHtml: j['quote'] as String? ?? '',
    inReplyTo: j['irt'] as String?,
    references: j['refs'] as String?,
    replyPath: j['rpath'] as String?,
    replyUid: (j['ruid'] as num?)?.toInt(),
    kind: ComposeKind.values.firstWhere((k) => k.name == j['kind'], orElse: () => ComposeKind.neu),
    withSignature: j['sig'] as bool? ?? true,
  );
}

/// Entwürfe (in der verschlüsselten Mail-Datenbank) und Signaturen.
extension MailDbCompose on MailDb {
  String signature(String acc) => getValue('sig:$acc') ?? '';
  void setSignature(String acc, String html) => setValue('sig:$acc', html);

  void saveDraft(ComposeDraft d) => setValue('draft:${d.id}', jsonEncode(d.toJson()));
  void deleteDraft(String id) => db.execute('DELETE FROM kv WHERE k = ?', ['draft:$id']);

  List<ComposeDraft> drafts() {
    final rows = db.select("SELECT v FROM kv WHERE k LIKE 'draft:%'");
    final list = <({ComposeDraft d, int saved})>[];
    for (final r in rows) {
      try {
        final j = jsonDecode(r['v'] as String) as Map<String, dynamic>;
        list.add((d: ComposeDraft.fromJson(j), saved: (j['saved'] as num?)?.toInt() ?? 0));
      } catch (_) {}
    }
    list.sort((a, b) => b.saved.compareTo(a.saved));
    return [for (final e in list) e.d];
  }
}

String htmlEscape(String s) => s.replaceAll('&', '&amp;').replaceAll('<', '&lt;').replaceAll('>', '&gt;').replaceAll('"', '&quot;');

/// Quill-Delta (Liste von Operationen) in mailtaugliches HTML mit Inline-Stilen.
String deltaToHtml(List<dynamic> ops) {
  final out = StringBuffer();
  var line = StringBuffer();
  String? openList;

  String inline(String text, Map<String, dynamic>? a) {
    var t = htmlEscape(text);
    if (a == null) return t;
    final styles = <String>[];
    if (a['color'] is String) styles.add('color:${a['color']}');
    if (a['background'] is String) styles.add('background-color:${a['background']}');
    final size = a['size'];
    if (size != null) {
      final px = switch (size) {
        'small' => '12px',
        'large' => '20px',
        'huge' => '28px',
        _ => double.tryParse('$size') != null ? '${size}px' : null,
      };
      if (px != null) styles.add('font-size:$px');
    }
    if (a['font'] is String) styles.add('font-family:${a['font']}');
    if (styles.isNotEmpty) t = '<span style="${styles.join(';')}">$t</span>';
    if (a['bold'] == true) t = '<b>$t</b>';
    if (a['italic'] == true) t = '<i>$t</i>';
    if (a['underline'] == true) t = '<u>$t</u>';
    if (a['strike'] == true) t = '<s>$t</s>';
    if (a['link'] is String) t = '<a href="${htmlEscape(a['link'] as String)}">$t</a>';
    return t;
  }

  void closeList() {
    if (openList != null) out.write('</$openList>');
    openList = null;
  }

  void endLine(Map<String, dynamic>? a) {
    final content = line.isEmpty ? '<br>' : line.toString();
    line = StringBuffer();
    final align = a?['align'] is String ? ' style="text-align:${a!['align']}"' : '';
    final list = a?['list'];
    if (list == 'bullet' || list == 'ordered' || list == 'checked' || list == 'unchecked') {
      final tag = list == 'ordered' ? 'ol' : 'ul';
      if (openList != tag) {
        closeList();
        out.write('<$tag>');
        openList = tag;
      }
      final box = list == 'checked' ? '☑ ' : (list == 'unchecked' ? '☐ ' : '');
      out.write('<li$align>$box$content</li>');
      return;
    }
    closeList();
    final header = a?['header'];
    if (header is int && header >= 1 && header <= 6) {
      out.write('<h$header$align>$content</h$header>');
    } else if (a?['blockquote'] == true) {
      out.write('<blockquote style="margin:0 0 0 .8ex;border-left:2px solid #ccc;padding-left:1ex">$content</blockquote>');
    } else if (a?['code-block'] != null) {
      out.write('<pre>$content</pre>');
    } else {
      out.write('<div$align>$content</div>');
    }
  }

  for (final op in ops) {
    if (op is! Map) continue;
    final ins = op['insert'];
    final attrs = (op['attributes'] as Map?)?.cast<String, dynamic>();
    if (ins is String) {
      final parts = ins.split('\n');
      for (var i = 0; i < parts.length; i++) {
        if (parts[i].isNotEmpty) line.write(inline(parts[i], attrs));
        if (i < parts.length - 1) endLine(attrs);
      }
    } else if (ins is Map && ins['image'] is String) {
      line.write('<img src="${htmlEscape(ins['image'] as String)}" style="max-width:100%">');
    }
  }
  if (line.isNotEmpty) endLine(null);
  closeList();
  return out.toString();
}

/// Zitat für Antworten.
String replyQuoteHtml(MailContent c) {
  final h = c.header;
  String two(int n) => n.toString().padLeft(2, '0');
  final d = h.date;
  final when = '${two(d.day)}.${two(d.month)}.${d.year} um ${two(d.hour)}:${two(d.minute)}';
  final body = c.html != null
      ? sanitizeMailHtml(c.html!, allowRemote: true, cidImages: c.cidImages).html
      : htmlEscape(c.text).replaceAll('\n', '<br>');
  return '<div>Am $when schrieb ${htmlEscape(c.from)}:</div>'
      '<blockquote style="margin:0 0 0 .8ex;border-left:2px solid #ccc;padding-left:1ex">$body</blockquote>';
}

/// Kopf und Inhalt einer weitergeleiteten Mail.
String forwardHtml(MailContent c) {
  final h = c.header;
  String two(int n) => n.toString().padLeft(2, '0');
  final d = h.date;
  final body = c.html != null
      ? sanitizeMailHtml(c.html!, allowRemote: true, cidImages: c.cidImages).html
      : htmlEscape(c.text).replaceAll('\n', '<br>');
  return '<div>---------- Weitergeleitete Nachricht ----------<br>'
      'Von: ${htmlEscape(c.from)}<br>'
      'Datum: ${two(d.day)}.${two(d.month)}.${d.year} ${two(d.hour)}:${two(d.minute)}<br>'
      'Betreff: ${htmlEscape(h.subject)}<br>'
      '${c.to.isEmpty ? '' : 'An: ${htmlEscape(c.to)}<br>'}'
      '${c.cc.isEmpty ? '' : 'Kopie: ${htmlEscape(c.cc)}<br>'}</div><br>$body';
}

/// Betreff mit „AW:“ bzw. „WG:“, ohne Verdopplung.
String prefixedSubject(String subject, ComposeKind kind) {
  final s = subject.trim();
  final p = kind == ComposeKind.weiterleiten ? 'WG' : 'AW';
  final already = RegExp(r'^\s*(re|aw|fw|fwd|wg)\s*:', caseSensitive: false);
  if (kind == ComposeKind.weiterleiten) return 'WG: ${s.replaceFirst(RegExp(r'^\s*(fw|fwd|wg)\s*:\s*', caseSensitive: false), '')}';
  return already.hasMatch(s) && RegExp(r'^\s*(re|aw)\s*:', caseSensitive: false).hasMatch(s) ? s : '$p: $s';
}

/// Adressliste „Name <a@b>, c@d“ zerlegen.
List<MailAddress> parseAddresses(String text) {
  final out = <MailAddress>[];
  for (final raw in text.split(RegExp(r'[,;\n]'))) {
    final t = raw.trim();
    if (t.isEmpty) continue;
    final m = RegExp(r'^(.*)<([^>]+)>$').firstMatch(t);
    if (m != null) {
      out.add(MailAddress(m[1]!.trim().replaceAll('"', ''), m[2]!.trim()));
    } else {
      out.add(MailAddress(null, t));
    }
  }
  return out;
}

bool isValidEmail(String e) => RegExp(r'^[^@\s<>]+@[^@\s<>]+\.[^@\s<>]+$').hasMatch(e.trim());

/// Ersetzt eingebettete data:-Bilder durch cid:-Verweise und liefert die Bildteile.
({String html, List<({String cid, Uint8List bytes, String mime})> images}) extractInlineImages(String html) {
  final images = <({String cid, Uint8List bytes, String mime})>[];
  final rnd = Random.secure();
  final out = html.replaceAllMapped(RegExp(r'''src=["'](data:(image/[a-z0-9.+-]+);base64,([A-Za-z0-9+/=\s]+))["']''', caseSensitive: false), (m) {
    try {
      final bytes = base64.decode(m[3]!.replaceAll(RegExp(r'\s'), ''));
      final cid = 'feder${rnd.nextInt(1 << 32).toRadixString(16)}@feder';
      images.add((cid: cid, bytes: bytes, mime: m[2]!.toLowerCase()));
      return 'src="cid:$cid"';
    } catch (_) {
      return m[0]!;
    }
  });
  return (html: out, images: images);
}

/// Baut die fertige Mail (HTML und Text, eingebettete Bilder, Anhänge).
MimeMessage buildMailMessage({
  required MailAccount account,
  required List<MailAddress> to,
  required List<MailAddress> cc,
  required String subject,
  required String bodyHtml,
  required String bodyText,
  String? inReplyTo,
  String? references,
  List<ComposeAttachment> attachments = const [],
}) {
  final html = extractInlineImages(
    '<!DOCTYPE html><html><head><meta charset="utf-8"></head><body style="font-family:sans-serif">$bodyHtml</body></html>',
  );
  final b = MessageBuilder()
    ..from = [MailAddress(account.name.isEmpty ? null : account.name, account.email)]
    ..to = to
    ..cc = cc.isEmpty ? null : cc
    ..subject = subject;
  if (inReplyTo != null && inReplyTo.isNotEmpty) b.setHeader('In-Reply-To', inReplyTo);
  if (references != null && references.isNotEmpty) b.setHeader('References', references);
  b.addMultipartAlternative(plainText: bodyText, htmlText: html.html);
  for (final img in html.images) {
    b.addBinary(
      img.bytes,
      MediaType.fromText(img.mime),
      disposition: ContentDispositionHeader.from(ContentDisposition.inline, filename: '${img.cid.split('@').first}.${img.mime.split('/').last}', size: img.bytes.length),
      filename: '${img.cid.split('@').first}.${img.mime.split('/').last}',
    ).setHeader('Content-ID', '<${img.cid}>');
  }
  for (final a in attachments) {
    b.addBinary(a.bytes, MediaType.fromText(a.mime), filename: a.name);
  }
  return b.buildMimeMessage();
}

/// Versand per SMTP, danach Kopie in „Gesendet“ und Markierung des Originals.
class MailSender {
  MailSender(this.account, this.db);
  final MailAccount account;
  final MailDb db;

  static const _timeout = Duration(seconds: 60);

  Future<SmtpClient>? _warm;

  Future<SmtpClient> _openSmtp() async {
    final smtp = SmtpClient('localhost');
    final secure = account.smtpSecurity == MailSecurity.sslTls;
    try {
      await smtp.connectToServer(account.smtpHost, account.smtpPort, isSecure: secure, timeout: _timeout);
      await smtp.ehlo();
      if (!secure) await smtp.startTls();
      final mech = smtp.serverInfo.supportsAuth(AuthMechanism.plain) ? AuthMechanism.plain : AuthMechanism.login;
      await smtp.authenticate(account.user, account.password, mech);
      return smtp;
    } catch (_) {
      try {
        await smtp.disconnect();
      } catch (_) {}
      rethrow;
    }
  }

  /// Verbindet und meldet sich schon an, während die „Rückgängig“-Zeit läuft.
  void warmUp() {
    _warm ??= _openSmtp();
    _warm!.then((_) {}, onError: (_) {});
  }

  /// Verwirft die vorgewärmte Verbindung (z. B. nach „Rückgängig“).
  Future<void> cancelWarm() async {
    final w = _warm;
    _warm = null;
    if (w == null) return;
    try {
      final c = await w;
      await c.disconnect();
    } catch (_) {}
  }

  /// Sendet per SMTP und kehrt dann sofort zurück. Kopie in „Gesendet“ und
  /// Markierung des Originals laufen danach im Hintergrund (Fehler dort verhindern nichts).
  Future<void> send(MimeMessage message, {required List<MailAddress> recipients, String? replyPath, int? replyUid, ComposeKind kind = ComposeKind.neu}) async {
    SmtpClient smtp;
    final w = _warm;
    _warm = null;
    try {
      smtp = w != null ? await w : await _openSmtp();
    } catch (_) {
      smtp = await _openSmtp(); // Vorwärmen fehlgeschlagen oder Verbindung alt: frisch verbinden.
    }
    try {
      try {
        await smtp.sendMessage(message, from: MailAddress(null, account.email), recipients: recipients);
      } on SmtpException {
        rethrow;
      } catch (_) {
        // Vorgewärmte Verbindung evtl. vom Server beendet: einmal frisch versuchen.
        try {
          await smtp.disconnect();
        } catch (_) {}
        smtp = await _openSmtp();
        await smtp.sendMessage(message, from: MailAddress(null, account.email), recipients: recipients);
      }
    } finally {
      final s = smtp;
      unawaited(() async {
        try {
          await s.quit();
        } catch (_) {}
        try {
          await s.disconnect();
        } catch (_) {}
      }());
    }
    unawaited(_afterSend(message, replyPath, replyUid, kind).catchError((Object _) {}));
  }

  Future<void> _afterSend(MimeMessage message, String? replyPath, int? replyUid, ComposeKind kind) async {
    // Kopie in „Gesendet“ (Gmail legt sie selbst ab) und Original markieren. Fehler hier
    // verhindern den Versand nicht mehr; sie werden nur protokolliert.
    final sent = db.folders(account.id).where((f) => f.flags == 'sent').firstOrNull;
    final gmail = account.imapHost.toLowerCase().contains('gmail');
    if ((sent != null && !gmail) || (replyPath != null && replyUid != null)) {
      final c = await MailSync(account, db).connectImap();
      try {
        if (sent != null && !gmail) {
          await c.appendMessage(message, flags: [r'\Seen'], targetMailboxPath: sent.path);
        }
        if (replyPath != null && replyUid != null) {
          await c.selectMailboxByPath(replyPath);
          final seq = MessageSequence.fromId(replyUid, isUid: true);
          if (kind == ComposeKind.weiterleiten) {
            await c.uidMarkForwarded(seq);
          } else {
            await c.uidMarkAnswered(seq);
            db.setAnswered(account.id, replyPath, replyUid);
          }
        }
      } finally {
        try {
          await c.logout();
        } catch (_) {}
        try {
          await c.disconnect();
        } catch (_) {}
      }
    }
  }
}
