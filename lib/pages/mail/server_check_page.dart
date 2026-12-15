import 'package:saber/components/theming/feder_context_menu.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/data/mail/server_check.dart';

/// Feder-Post: „Server prüfen“. Zeigt, was der Mailserver kann (IMAP, SMTP,
/// Zertifikat, ManageSieve). Es wird keine Mail gelesen. Zugangsdaten werden
/// nicht gespeichert; das kopierbare Ergebnis enthält weder Server- noch
/// Benutzernamen.
class ServerCheckPage extends StatefulWidget {
  const ServerCheckPage({super.key});

  @override
  State<ServerCheckPage> createState() => _ServerCheckPageState();
}

class _ServerCheckPageState extends State<ServerCheckPage> {
  final _imapHost = TextEditingController();
  final _imapPort = TextEditingController(text: '993');
  final _smtpHost = TextEditingController();
  final _user = TextEditingController();
  final _password = TextEditingController();
  var _security = MailSecurity.sslTls;
  var _smtpTouched = false;
  var _running = false;
  String? _step;
  ServerCheckReport? _report;

  @override
  void dispose() {
    for (final c in [_imapHost, _imapPort, _smtpHost, _user, _password]) {
      c.dispose();
    }
    super.dispose();
  }

  void _imapChanged(String v) {
    if (_smtpTouched) return;
    final h = v.trim();
    _smtpHost.text = h.startsWith('imap.') ? 'smtp.${h.substring(5)}' : h;
  }

  Future<void> _run() async {
    final port = int.tryParse(_imapPort.text.trim());
    if (_imapHost.text.trim().isEmpty || _user.text.trim().isEmpty || _password.text.isEmpty || port == null) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Bitte Server, Port, Benutzer und Passwort eingeben.')));
      return;
    }
    FocusScope.of(context).unfocus();
    setState(() {
      _running = true;
      _report = null;
      _step = 'Start …';
    });
    final check = ServerCheck(
      ServerCheckInput(
        imapHost: _imapHost.text.trim(),
        imapPort: port,
        imapSecurity: _security,
        smtpHost: _smtpHost.text.trim().isEmpty ? _imapHost.text.trim() : _smtpHost.text.trim(),
        user: _user.text.trim(),
        password: _password.text,
      ),
    )..onStep = (s) {
        if (mounted) setState(() => _step = s);
      };
    ServerCheckReport? report;
    try {
      report = await check.run();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Check abgebrochen: $e')));
      }
    }
    if (!mounted) return;
    setState(() {
      _running = false;
      _step = null;
      _report = report;
    });
  }

  Future<void> _copy() async {
    final r = _report;
    if (r == null) return;
    await Clipboard.setData(ClipboardData(text: r.asText()));
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Ergebnis kopiert (ohne Server- und Benutzernamen).')));
  }

  @override
  Widget build(BuildContext context) {
    final r = _report;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Server prüfen'),
        actions: [
          if (r != null)
            IconButton(key: const Key('server-check-copy'), tooltip: 'Als Text kopieren', icon: const Icon(Icons.copy), onPressed: _copy),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          const Text('Liest nur, was der Server kann. Es werden keine Mails geöffnet. Passwort und Server werden nicht gespeichert.'),
          const SizedBox(height: 12),
          TextField(contextMenuBuilder: federContextMenu, 
            key: const Key('server-check-imap'),
            controller: _imapHost,
            decoration: const InputDecoration(labelText: 'IMAP-Server', hintText: 'imap.example.org'),
            keyboardType: TextInputType.url,
            autocorrect: false,
            onChanged: _imapChanged,
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              SizedBox(
                width: 110,
                child: TextField(contextMenuBuilder: federContextMenu, 
                  controller: _imapPort,
                  decoration: const InputDecoration(labelText: 'Port'),
                  keyboardType: TextInputType.number,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: DropdownButtonFormField<MailSecurity>(
                  initialValue: _security,
                  decoration: const InputDecoration(labelText: 'Verbindung'),
                  items: const [
                    DropdownMenuItem(value: MailSecurity.sslTls, child: Text('SSL/TLS')),
                    DropdownMenuItem(value: MailSecurity.startTls, child: Text('STARTTLS')),
                  ],
                  onChanged: (v) => setState(() {
                    _security = v ?? MailSecurity.sslTls;
                    _imapPort.text = _security == MailSecurity.sslTls ? '993' : '143';
                  }),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          TextField(contextMenuBuilder: federContextMenu, 
            controller: _smtpHost,
            decoration: const InputDecoration(labelText: 'SMTP-Server', hintText: 'smtp.example.org'),
            keyboardType: TextInputType.url,
            autocorrect: false,
            onChanged: (_) => _smtpTouched = true,
          ),
          const SizedBox(height: 8),
          TextField(contextMenuBuilder: federContextMenu, 
            controller: _user,
            decoration: const InputDecoration(labelText: 'Benutzer'),
            keyboardType: TextInputType.emailAddress,
            autocorrect: false,
          ),
          const SizedBox(height: 8),
          TextField(contextMenuBuilder: federContextMenu, 
            controller: _password,
            decoration: const InputDecoration(labelText: 'Passwort'),
            obscureText: true,
            autocorrect: false,
            enableSuggestions: false,
          ),
          const SizedBox(height: 16),
          FilledButton.icon(
            key: const Key('server-check-run'),
            onPressed: _running ? null : _run,
            icon: _running
                ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                : const Icon(Icons.play_arrow),
            label: Text(_running ? (_step ?? 'Prüfe …') : 'Prüfen'),
          ),
          if (r != null) ...[
            const SizedBox(height: 16),
            OutlinedButton.icon(onPressed: _copy, icon: const Icon(Icons.copy), label: const Text('Als Text kopieren')),
            for (final s in r.sections) _SectionCard(section: s),
          ],
        ],
      ),
    );
  }
}

class _SectionCard extends StatelessWidget {
  const _SectionCard({required this.section});
  final CheckSection section;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Card(
      margin: const EdgeInsets.only(top: 12),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(section.title, style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 6),
            for (final l in section.lines)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 3),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SizedBox(
                      width: 22,
                      child: switch (l.ok) {
                        true => Icon(Icons.check_circle, size: 18, color: cs.primary),
                        false => Icon(Icons.cancel, size: 18, color: cs.error),
                        null => const SizedBox.shrink(),
                      },
                    ),
                    Expanded(child: SelectableText(contextMenuBuilder: federContextMenu, '${l.label}: ${l.value}')),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}
