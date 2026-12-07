import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:enough_mail/enough_mail.dart';

/// Verbindungsart für IMAP bzw. SMTP.
enum MailSecurity { sslTls, startTls }

/// Eingaben für den Server-Check. Das Passwort lebt nur im Speicher und wird
/// weder gespeichert noch protokolliert.
class ServerCheckInput {
  const ServerCheckInput({
    required this.imapHost,
    required this.imapPort,
    required this.imapSecurity,
    required this.smtpHost,
    required this.user,
    required this.password,
  });

  final String imapHost;
  final int imapPort;
  final MailSecurity imapSecurity;
  final String smtpHost;
  final String user;
  final String password;
}

/// Eine Zeile im Ergebnis: ok == null heißt „nur Information“.
class CheckLine {
  const CheckLine(this.label, this.value, {this.ok});
  final String label;
  final String value;
  final bool? ok;
}

class CheckSection {
  CheckSection(this.title);
  final String title;
  final lines = <CheckLine>[];
  void add(String label, String value, {bool? ok}) => lines.add(CheckLine(label, value, ok: ok));
}

/// Ergebnis des Checks. [asText] liefert eine Fassung ohne Servernamen,
/// Benutzernamen und Passwort zum Weitergeben.
class ServerCheckReport {
  ServerCheckReport(this._secrets);

  final List<String> _secrets;
  final sections = <CheckSection>[];

  CheckSection section(String title) {
    final s = CheckSection(title);
    sections.add(s);
    return s;
  }

  /// Ersetzt Server- und Benutzernamen (auch Teile davon wie die Domain).
  String redact(String text) => redactSecrets(text, _secrets);

  String asText() {
    final b = StringBuffer('Feder Server-Check\n');
    for (final s in sections) {
      b.writeln('\n== ${s.title} ==');
      for (final l in s.lines) {
        final mark = switch (l.ok) { true => '[ja]   ', false => '[nein] ', null => '       ' };
        b.writeln('$mark${l.label}: ${redact(l.value)}');
      }
    }
    return b.toString();
  }
}

/// Entfernt [secrets] (Groß-/Kleinschreibung egal) aus [text]. Bei Hostnamen
/// wird zusätzlich die Domain ohne erste Stufe ersetzt (mail.beispiel.de →
/// beispiel.de), bei E-Mail-Adressen auch der Teil vor und nach dem @.
String redactSecrets(String text, List<String> secrets) {
  final parts = <String>{};
  for (final raw in secrets) {
    final s = raw.trim();
    if (s.isEmpty) continue;
    parts.add(s);
    if (s.contains('@')) {
      final i = s.indexOf('@');
      if (i > 2) parts.add(s.substring(0, i));
      parts.add(s.substring(i + 1));
    }
    final host = s.contains('@') ? s.substring(s.indexOf('@') + 1) : s;
    final dots = host.split('.');
    if (dots.length > 2) parts.add(dots.sublist(1).join('.'));
  }
  // Längste zuerst, damit Teilstücke nicht übrig bleiben.
  final sorted = parts.where((p) => p.length >= 3).toList()..sort((a, b) => b.length.compareTo(a.length));
  var out = text;
  for (final p in sorted) {
    out = out.replaceAll(RegExp(RegExp.escape(p), caseSensitive: false), '<verborgen>');
  }
  return out;
}

/// Die wichtigsten IMAP-Erweiterungen für Feder-Post.
const importantImapCaps = ['IDLE', 'MOVE', 'CONDSTORE', 'QRESYNC', 'UIDPLUS', 'SPECIAL-USE', 'QUOTA', 'NAMESPACE', 'ENABLE', 'ESEARCH', 'SORT', 'UTF8=ACCEPT'];

/// Kurzbewertung einer Capability-Liste (ohne Werte wie AUTH=…).
Map<String, bool> rateImapCaps(Iterable<String> caps) {
  final up = caps.map((c) => c.toUpperCase()).toSet();
  return {for (final c in importantImapCaps) c: up.contains(c)};
}

class ServerCheck {
  ServerCheck(this.input, {this.timeout = const Duration(seconds: 20)});

  final ServerCheckInput input;
  final Duration timeout;

  /// Fortschritt für die Oberfläche.
  void Function(String step)? onStep;

  Future<ServerCheckReport> run() async {
    final report = ServerCheckReport([input.imapHost, input.smtpHost, input.user]);
    await _tls(report.section('TLS-Zertifikat (IMAP)'), input.imapHost, input.imapSecurity == MailSecurity.sslTls ? input.imapPort : 993);
    await _imap(report.section('IMAP'));
    await _smtp(report.section('SMTP Port 465 (SSL/TLS)'), 465, MailSecurity.sslTls);
    await _smtp(report.section('SMTP Port 587 (STARTTLS)'), 587, MailSecurity.startTls);
    await _sieve(report.section('ManageSieve Port 4190'));
    return report;
  }

  void _step(String s) => onStep?.call(s);

  Future<void> _tls(CheckSection sec, String host, int port) async {
    _step('TLS-Zertifikat prüfen …');
    X509Certificate? bad;
    try {
      final socket = await SecureSocket.connect(host, port, timeout: timeout, onBadCertificate: (c) {
        bad = c;
        return false;
      });
      final cert = socket.peerCertificate;
      sec.add('Zertifikat gültig und passt zum Servernamen', 'ja', ok: true);
      if (cert != null) _certLines(sec, cert);
      sec.add('ALPN', socket.selectedProtocol ?? 'keins');
      socket.destroy();
    } catch (e) {
      sec.add('Zertifikat gültig und passt zum Servernamen', 'nein', ok: false);
      if (bad != null) _certLines(sec, bad!);
      sec.add('Fehler', _err(e));
    }
  }

  void _certLines(CheckSection sec, X509Certificate c) {
    sec.add('Inhaber', c.subject);
    sec.add('Aussteller', c.issuer);
    sec.add('Gültig von', _date(c.startValidity));
    sec.add('Gültig bis', _date(c.endValidity), ok: c.endValidity.isAfter(DateTime.now().add(const Duration(days: 14))));
  }

  Future<void> _imap(CheckSection sec) async {
    final secure = input.imapSecurity == MailSecurity.sslTls;
    final client = ImapClient(defaultResponseTimeout: timeout, defaultWriteTimeout: timeout);
    try {
      _step('IMAP verbinden …');
      await client.connectToServer(input.imapHost, input.imapPort, isSecure: secure, timeout: timeout);
      sec.add('Verbindung', '${secure ? 'SSL/TLS' : 'unverschlüsselt, dann STARTTLS'} · Port ${input.imapPort}', ok: true);
      var pre = await client.capability();
      if (!secure) {
        _step('IMAP STARTTLS …');
        await client.startTls();
        sec.add('STARTTLS', 'ok', ok: true);
        pre = await client.capability();
      }
      sec.add('CAPABILITY vor Anmeldung', pre.map((c) => c.name).join(' '));

      _step('IMAP anmelden …');
      var post = await client.login(input.user, input.password);
      if (post.isEmpty) post = await client.capability();
      sec.add('Anmeldung', 'ok', ok: true);
      final names = post.map((c) => c.name).toList();
      sec.add('CAPABILITY nach Anmeldung', names.join(' '));
      rateImapCaps(names).forEach((k, v) => sec.add(k, v ? 'vorhanden' : 'fehlt', ok: v));

      if (client.serverInfo.supportsNamespace) {
        try {
          final ns = await client.namespace();
          if (ns != null) {
            sec.add('NAMESPACE persönlich', ns.personal.map((n) => '"${n.prefix}" Trenner "${n.delimiter ?? ''}"').join(', '));
            sec.add('NAMESPACE andere/geteilt', '${ns.otherUsers.length} / ${ns.shared.length}');
          }
        } catch (e) {
          sec.add('NAMESPACE', _err(e), ok: false);
        }
      }

      _step('Ordner lesen …');
      final boxes = await client.listMailboxes(recursive: true);
      sec.add('Ordner insgesamt', '${boxes.length}');
      sec.add('Ordner-Trenner', client.serverInfo.pathSeparator ?? 'unbekannt');
      const special = {
        MailboxFlag.inbox: 'Posteingang',
        MailboxFlag.sent: 'Gesendet (\\Sent)',
        MailboxFlag.drafts: 'Entwürfe (\\Drafts)',
        MailboxFlag.trash: 'Papierkorb (\\Trash)',
        MailboxFlag.junk: 'Spam (\\Junk)',
        MailboxFlag.archive: 'Archiv (\\Archive)',
      };
      special.forEach((flag, label) {
        final has = boxes.any((b) => b.flags.contains(flag));
        sec.add('Sonderordner $label', has ? 'vom Server markiert' : 'nicht markiert', ok: has);
      });

      if (names.map((n) => n.toUpperCase()).contains('QUOTA')) {
        try {
          final root = await client.getQuotaRoot(mailboxName: 'INBOX');
          for (final r in root.rootNames) {
            final q = await client.getQuota(quotaRoot: r.isEmpty ? '""' : r);
            for (final l in q.resourceLimits) {
              sec.add('Speicher (${l.name})', '${_kb(l.currentUsage)} von ${_kb(l.usageLimit)}');
            }
          }
        } catch (e) {
          sec.add('QUOTA', _err(e), ok: false);
        }
      }
      try {
        await client.logout();
      } catch (_) {}
    } catch (e) {
      sec.add('Fehler', _err(e), ok: false);
    } finally {
      try {
        await client.disconnect();
      } catch (_) {}
    }
  }

  Future<void> _smtp(CheckSection sec, int port, MailSecurity security) async {
    final secure = security == MailSecurity.sslTls;
    final client = SmtpClient('localhost');
    try {
      _step('SMTP Port $port …');
      await client.connectToServer(input.smtpHost, port, isSecure: secure, timeout: timeout);
      await client.ehlo();
      sec.add('Verbindung', secure ? 'SSL/TLS' : 'unverschlüsselt, dann STARTTLS', ok: true);
      if (!secure) {
        sec.add('STARTTLS angeboten', client.serverInfo.supportsStartTls ? 'ja' : 'nein', ok: client.serverInfo.supportsStartTls);
        if (!client.serverInfo.supportsStartTls) return;
        await client.startTls();
      }
      final info = client.serverInfo;
      sec.add('EHLO', info.capabilities.join(' | '));
      for (final c in ['8BITMIME', 'SMTPUTF8', 'PIPELINING', 'CHUNKING']) {
        final has = info.capabilities.any((x) => x.toUpperCase().startsWith(c));
        sec.add(c, has ? 'vorhanden' : 'fehlt', ok: has);
      }
      sec.add('Max. Nachrichtengröße', info.maxMessageSize == null ? 'nicht genannt' : '${(info.maxMessageSize! / 1024 / 1024).toStringAsFixed(1)} MB');
      final mech = info.supportsAuth(AuthMechanism.plain)
          ? AuthMechanism.plain
          : info.supportsAuth(AuthMechanism.login)
          ? AuthMechanism.login
          : null;
      sec.add('Anmeldeverfahren', info.authMechanisms.map((m) => m.name).join(', '));
      if (mech == null) {
        sec.add('Anmeldung', 'kein unterstütztes Verfahren (PLAIN/LOGIN)', ok: false);
      } else {
        _step('SMTP Port $port anmelden …');
        await client.authenticate(input.user, input.password, mech);
        sec.add('Anmeldung (${mech.name})', 'ok', ok: true);
      }
      try {
        await client.quit();
      } catch (_) {}
    } catch (e) {
      sec.add('Fehler', _err(e), ok: false);
    } finally {
      try {
        await client.disconnect();
      } catch (_) {}
    }
  }

  /// ManageSieve sendet nach dem Verbinden seine Fähigkeiten und „OK“.
  Future<void> _sieve(CheckSection sec) async {
    _step('ManageSieve …');
    Socket? socket;
    try {
      socket = await Socket.connect(input.imapHost, 4190, timeout: const Duration(seconds: 8));
      final lines = <String>[];
      final done = Completer<void>();
      final sub = socket.cast<List<int>>().transform(utf8.decoder).transform(const LineSplitter()).listen((l) {
        lines.add(l);
        if (l.startsWith('OK') || l.startsWith('NO') || l.startsWith('BYE')) {
          if (!done.isCompleted) done.complete();
        }
      }, onError: (Object e) {
        if (!done.isCompleted) done.completeError(e);
      }, onDone: () {
        if (!done.isCompleted) done.complete();
      });
      await done.future.timeout(const Duration(seconds: 8));
      await sub.cancel();
      sec.add('Port 4190 antwortet', 'ja', ok: true);
      for (final l in lines.take(20)) {
        sec.add('Antwort', l);
      }
    } catch (e) {
      sec.add('Port 4190 antwortet', 'nein (${_err(e)})', ok: false);
    } finally {
      socket?.destroy();
    }
  }

  static String _date(DateTime d) => '${d.day.toString().padLeft(2, '0')}.${d.month.toString().padLeft(2, '0')}.${d.year}';

  static String _kb(int? kb) => kb == null ? '?' : kb >= 1024 * 1024 ? '${(kb / 1024 / 1024).toStringAsFixed(2)} GB' : '${(kb / 1024).toStringAsFixed(0)} MB';

  static String _err(Object e) {
    final s = e.toString();
    return s.length > 300 ? '${s.substring(0, 300)} …' : s;
  }
}
