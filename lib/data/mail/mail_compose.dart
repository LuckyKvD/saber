import 'dart:async';
import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:enough_mail/enough_mail.dart' hide MailAccount;
import 'package:flutter_quill/flutter_quill.dart' show Document;
import 'package:saber/data/net/net_policy.dart';
import 'package:saber/data/mail/mail_account.dart';
import 'package:saber/data/mail/mail_db.dart';
import 'package:saber/data/net_errors.dart';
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
/// (Anhänge bis 15 MB gesamt werden mitgespeichert).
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
    if (attachments.isNotEmpty && attachments.fold<int>(0, (n, a) => n + a.bytes.length) <= 15 * 1024 * 1024)
      'att': [for (final a in attachments) {'n': a.name, 'm': a.mime, 'b': base64.encode(a.bytes)}],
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
    attachments: [
      for (final a in (j['att'] as List?) ?? const [])
        ComposeAttachment(
          (a as Map)['n'] as String,
          Uint8List.fromList(base64.decode(a['b'] as String)),
          mime: a['m'] as String?,
        ),
    ],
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

/// Quill speichert Farben als `#AARRGGBB` (Alpha vorn), CSS erwartet `#RRGGBBAA`:
/// ungewandelt würde jede Farbe falsch (rötlich) ankommen. Liefert `#rrggbb` oder null.
String? cssColor(Object? v) {
  if (v is! String) return null;
  final t = v.trim();
  final m = RegExp(r'^#?([0-9a-fA-F]{8}|[0-9a-fA-F]{6}|[0-9a-fA-F]{3})$').firstMatch(t);
  if (m != null) {
    var h = m[1]!;
    if (h.length == 8) h = h.substring(2);
    if (h.length == 3) h = h.split('').map((c) => '$c$c').join();
    return '#${h.toLowerCase()}';
  }
  if (RegExp(r'^(rgb|hsl)a?\([0-9 ,.%/]+\)$').hasMatch(t) || RegExp(r'^[a-zA-Z]{3,20}$').hasMatch(t)) return t;
  return null;
}

/// Schriftart aus dem Editor (gebündelte Schrift) auf eine mailtaugliche Schriftfamilie abbilden.
/// Handschrift: Empfänger ohne passende Schrift sehen die Ersatzschrift.
String cssFontStack(String font) => switch (font) {
  'LiberationSans' || 'Arial' => "Arial,Helvetica,sans-serif",
  'LiberationSerif' || 'Times New Roman' => "'Times New Roman',Times,serif",
  'LiberationMono' || 'Courier New' => "'Courier New',Courier,monospace",
  'Carlito' || 'Calibri' => "Calibri,Carlito,Arial,sans-serif",
  'Neucha' => "'Segoe Script','Bradley Hand','Brush Script MT',cursive",
  _ => "Arial,Helvetica,sans-serif",
};

/// Quill-Delta (Liste von Operationen) in mailtaugliches HTML mit Inline-Stilen.
String deltaToHtml(List<dynamic> ops) {
  final out = StringBuffer();
  var line = StringBuffer();
  String? openList;

  String inline(String text, Map<String, dynamic>? a) {
    var t = htmlEscape(text);
    if (a == null) return t;
    final styles = <String>[];
    final col = cssColor(a['color']);
    if (col != null) styles.add('color:$col');
    final bgc = cssColor(a['background']);
    if (bgc != null) styles.add('background-color:$bgc');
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
    if (a['font'] is String) styles.add('font-family:${cssFontStack(a['font'] as String)}');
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
    ..from = [MailAddress(account.senderName.trim().isEmpty ? null : account.senderName.trim(), account.email)]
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

  static const _connectLimit = Duration(seconds: 30);
  static const _sendLimit = Duration(seconds: 120);

  Future<SmtpClient>? _warm;
  SmtpClient? _active;

  /// Bricht eine laufende Übertragung ab (Verbindung kappen).
  Future<void> abort() async {
    final a = _active;
    _active = null;
    try {
      await a?.disconnect();
    } catch (_) {}
  }

  Future<SmtpClient> _openSmtp() async {
    NetPolicy.guard('Das Senden');
    final smtp = SmtpClient('localhost');
    final secure = account.smtpSecurity == MailSecurity.sslTls;
    try {
      await () async {
        await smtp.connectToServer(account.smtpHost, account.smtpPort, isSecure: secure, timeout: _timeout);
        await smtp.ehlo();
        if (!secure) await smtp.startTls();
        final mech = smtp.serverInfo.supportsAuth(AuthMechanism.plain) ? AuthMechanism.plain : AuthMechanism.login;
        await smtp.authenticate(account.user, account.password, mech);
      }().timeout(_connectLimit, onTimeout: () => throw TimeoutException('Der Postausgangsserver antwortet nicht (Verbindung/Anmeldung).'));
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
  Future<void> send(MimeMessage message, {required List<MailAddress> recipients, String? replyPath, int? replyUid, ComposeKind kind = ComposeKind.neu, void Function(String)? onStage}) async {
    SmtpClient smtp;
    onStage?.call('Verbinde mit ${account.smtpHost} …');
    final w = _warm;
    _warm = null;
    try {
      smtp = w != null ? await w.timeout(_connectLimit) : await _openSmtp();
    } catch (_) {
      smtp = await _openSmtp(); // Vorwärmen fehlgeschlagen oder Verbindung alt: frisch verbinden.
    }
    _active = smtp;
    onStage?.call('Übertrage Mail …');
    try {
      try {
        await smtp.sendMessage(message, from: MailAddress(null, account.email), recipients: recipients).timeout(_sendLimit, onTimeout: () => throw TimeoutException('Der Server hat die Mail nicht innerhalb von 2 Minuten angenommen.'));
      } on SmtpException {
        rethrow;
      } on TimeoutException {
        rethrow;
      } catch (_) {
        // Vorgewärmte Verbindung evtl. vom Server beendet: einmal frisch versuchen.
        try {
          await smtp.disconnect();
        } catch (_) {}
        smtp = await _openSmtp();
        await smtp.sendMessage(message, from: MailAddress(null, account.email), recipients: recipients).timeout(_sendLimit, onTimeout: () => throw TimeoutException('Der Server hat die Mail nicht innerhalb von 2 Minuten angenommen.'));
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


/// Baut aus einem Entwurf die fertige Mail (Text, HTML, Signatur, Zitat, Anhänge) und die Empfänger.
/// Wird beim Senden und für zeitversetztes Senden benutzt.
({MimeMessage message, List<MailAddress> recipients}) buildMessageFromDraft(ComposeDraft d, MailAccount acc, MailDb db) {
  final to = parseAddresses(d.to), cc = parseAddresses(d.cc), bcc = parseAddresses(d.bcc);
  final ops = d.deltaJson == null ? <dynamic>[
    {'insert': '\n'},
  ] : jsonDecode(d.deltaJson!) as List<dynamic>;
  final doc = Document.fromJson(ops);
  final sig = d.withSignature ? db.signature(acc.id) : '';
  var html = deltaToHtml(doc.toDelta().toJson());
  var text = doc.toPlainText().trimRight();
  if (sig.isNotEmpty) {
    html += '<br><div class="feder-signatur">$sig</div>';
    text += '\n\n-- \n${htmlToText(sig)}';
  }
  if (d.quoteHtml.isNotEmpty) {
    html += '<br>${d.quoteHtml}';
    final q = htmlToText(d.quoteHtml);
    text += '\n\n${d.kind == ComposeKind.weiterleiten ? q : q.split('\n').map((l) => '> $l').join('\n')}';
  }
  final msg = buildMailMessage(
    account: acc,
    to: to,
    cc: cc,
    subject: d.subject.trim(),
    bodyHtml: html,
    bodyText: text,
    inReplyTo: d.inReplyTo,
    references: d.references,
    attachments: d.attachments,
  );
  return (message: msg, recipients: [...to, ...cc, ...bcc]);
}

/// Zeitversetztes Senden: Mails liegen mit Zeitpunkt in der verschlüsselten Mail-Datenbank (`sched:<id>`)
/// und werden vom Abgleich im Vordergrund (alle 3 Minuten) und im Hintergrund (WorkManager, frühestens
/// alle 15 Minuten) versendet. Fakt: Android erlaubt dem Hintergrundlauf keine minutengenaue Zeit,
/// die Mail geht also zwischen dem Zeitpunkt und einigen Minuten (im Hintergrund bis ca. 15–30) später raus.
extension MailOutbox on MailDb {
  /// Höchstgröße der Anhänge einer geplanten Mail (sie liegen in der Datenbank).
  static const maxScheduledBytes = 15 * 1024 * 1024;

  void schedule(ComposeDraft d, DateTime at) =>
      setValue('sched:${d.id}', jsonEncode({'at': at.millisecondsSinceEpoch, 'draft': d.toJson()}));

  void unschedule(String id) => db.execute('DELETE FROM kv WHERE k = ?', ['sched:$id']);

  void markScheduleError(String id, String error) {
    final s = getValue('sched:$id');
    if (s == null) return;
    final j = jsonDecode(s) as Map<String, dynamic>;
    j['err'] = error;
    j['tries'] = ((j['tries'] as num?)?.toInt() ?? 0) + 1;
    setValue('sched:$id', jsonEncode(j));
  }

  List<({String id, DateTime at, ComposeDraft draft, String? error})> scheduled() {
    final out = <({String id, DateTime at, ComposeDraft draft, String? error})>[];
    for (final r in db.select("SELECT v FROM kv WHERE k LIKE 'sched:%'")) {
      try {
        final j = jsonDecode(r['v'] as String) as Map<String, dynamic>;
        final d = ComposeDraft.fromJson(j['draft'] as Map<String, dynamic>);
        out.add((id: d.id, at: DateTime.fromMillisecondsSinceEpoch((j['at'] as num).toInt()), draft: d, error: j['err'] as String?));
      } catch (_) {}
    }
    out.sort((a, b) => a.at.compareTo(b.at));
    return out;
  }

  /// Versendet alle fälligen Mails. Gibt die Zahl der gesendeten zurück.
  Future<int> sendDue(List<MailAccount> accounts, {DateTime? now}) async {
    var sent = 0;
    final t = now ?? DateTime.now();
    for (final e in scheduled()) {
      if (e.at.isAfter(t)) continue;
      final acc = accounts.where((a) => a.id == e.draft.accountId).firstOrNull;
      if (acc == null) {
        markScheduleError(e.id, 'Konto nicht mehr vorhanden');
        continue;
      }
      try {
        final built = buildMessageFromDraft(e.draft, acc, this);
        await MailSender(acc, this).send(built.message, recipients: built.recipients, replyPath: e.draft.replyPath, replyUid: e.draft.replyUid, kind: e.draft.kind);
        unschedule(e.id);
        sent++;
      } catch (err) {
        if (NetErrors.isOffline(err)) break; // kein Netz: Mail bleibt vorgemerkt, kein Fehler
        markScheduleError(e.id, '$err');
      }
    }
    return sent;
  }
}
