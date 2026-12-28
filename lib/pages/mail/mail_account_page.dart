import 'package:saber/components/theming/feder_context_menu.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/data/mail/mail_account.dart';
import 'package:saber/data/mail/mail_color.dart';
import 'package:saber/data/mail/mail_db.dart';
import 'package:saber/data/mail/mail_sync.dart';
import 'package:saber/data/mail/server_check.dart';
import 'package:saber/pages/mail/mail_signature_page.dart';

/// Konto anlegen oder bearbeiten. Speichern prüft zuerst die IMAP-Anmeldung.
/// Gibt `true` zurück, wenn sich etwas geändert hat.
class MailAccountPage extends StatefulWidget {
  const MailAccountPage({super.key, this.account, this.folders = const []});

  final MailAccount? account;

  /// Bekannte Ordner für die Wahl des Archivordners.
  final List<MailFolder> folders;

  @override
  State<MailAccountPage> createState() => _MailAccountPageState();
}

/// Bekannte Anbieter: Server und Hinweise (ohne Gewähr, beim Speichern wird die Anmeldung geprüft).
class MailProvider {
  const MailProvider(this.label, this.imap, this.smtp, this.hint);
  final String label, imap, smtp, hint;

  static const all = [
    MailProvider('GMX', 'imap.gmx.net', 'mail.gmx.net', 'Bei GMX muss der Zugriff per IMAP in den Einstellungen des Postfachs (POP3/IMAP Abruf) eingeschaltet sein.'),
    MailProvider('Gmail', 'imap.gmail.com', 'smtp.gmail.com', 'Gmail verlangt ein App-Passwort (Google-Konto → Sicherheit → Bestätigung in zwei Schritten → App-Passwörter). Das normale Passwort funktioniert nicht.'),
  ];
}

class _MailAccountPageState extends State<MailAccountPage> {
  String? _hint;

  void _applyProvider(MailProvider p) => setState(() {
    _imapHost.text = p.imap;
    _imapPort.text = '993';
    _imapSec = MailSecurity.sslTls;
    _smtpHost.text = p.smtp;
    _smtpPort.text = '465';
    _smtpSec = MailSecurity.sslTls;
    if (_name.text.isEmpty) _name.text = p.label;
    _hint = p.hint;
  });

  late final _name = TextEditingController(text: widget.account?.name ?? '');
  late final _sender = TextEditingController(text: widget.account?.senderName ?? '');
  late final _email = TextEditingController(text: widget.account?.email ?? '');
  late final _imapHost = TextEditingController(text: widget.account?.imapHost ?? '');
  late final _imapPort = TextEditingController(text: '${widget.account?.imapPort ?? 993}');
  late final _smtpHost = TextEditingController(text: widget.account?.smtpHost ?? '');
  late final _smtpPort = TextEditingController(text: '${widget.account?.smtpPort ?? 465}');
  late final _user = TextEditingController(text: widget.account?.user ?? '');
  late final _password = TextEditingController(text: widget.account?.password ?? '');
  late var _imapSec = widget.account?.imapSecurity ?? MailSecurity.sslTls;
  late var _smtpSec = widget.account?.smtpSecurity ?? MailSecurity.sslTls;
  late String? _archive = widget.account?.archivePath;
  late var _months = widget.account?.months ?? 6;
  late var _inUnified = widget.account?.inUnified ?? true;
  late var _countBadge = widget.account?.countBadge ?? true;
  late int? _color = widget.account?.color;
  var _busy = false;
  String? _error;

  @override
  void dispose() {
    for (final c in [_name, _sender, _email, _imapHost, _imapPort, _smtpHost, _smtpPort, _user, _password]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _save() async {
    final imapPort = int.tryParse(_imapPort.text.trim());
    final smtpPort = int.tryParse(_smtpPort.text.trim());
    if (_email.text.trim().isEmpty || _imapHost.text.trim().isEmpty || _password.text.isEmpty || imapPort == null || smtpPort == null) {
      setState(() => _error = 'Bitte E-Mail-Adresse, IMAP-Server, Ports und Passwort ausfüllen.');
      return;
    }
    // Neues Konto ohne gewählte Farbe: die erste Farbe, die noch kein anderes Konto nutzt.
    final color = _color ?? (widget.account == null ? MailColors.firstUnused(await MailAccounts.load()) : null);
    final a = MailAccount(
      id: widget.account?.id ?? MailAccount.newId(),
      name: _name.text.trim(),
      senderName: _sender.text.replaceAll(RegExp(r'[\r\n]'), ' ').trim(),
      email: _email.text.trim(),
      imapHost: _imapHost.text.trim(),
      imapPort: imapPort,
      imapSecurity: _imapSec,
      smtpHost: _smtpHost.text.trim().isEmpty ? _imapHost.text.trim() : _smtpHost.text.trim(),
      smtpPort: smtpPort,
      smtpSecurity: _smtpSec,
      user: _user.text.trim().isEmpty ? _email.text.trim() : _user.text.trim(),
      password: _password.text,
      archivePath: _archive,
      months: _months,
      inUnified: _inUnified,
      countBadge: _countBadge,
      color: color,
    );
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await MailSync.testLogin(a);
      await MailAccounts.upsert(a);
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) setState(() => _error = 'Anmeldung fehlgeschlagen, nichts gespeichert: $e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _delete() async {
    final a = widget.account;
    if (a == null) return;
    final ok = await showDialog<bool>(useRootNavigator: false, 
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Konto entfernen?'),
        content: const Text('Das Konto und alle in Feder gespeicherten Kopfzeilen werden auf diesem Gerät entfernt. Auf dem Server bleibt alles erhalten.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Abbrechen')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Entfernen')),
        ],
      ),
    );
    if (ok != true) return;
    await MailAccounts.remove(a.id);
    if (mounted) Navigator.pop(context, true);
  }

  Widget _field(TextEditingController c, String label, {String? hint, TextInputType? type, bool obscure = false, ValueChanged<String>? onChanged}) => Padding(
    padding: const EdgeInsets.only(bottom: 8),
    child: TextField(contextMenuBuilder: federContextMenu, 
      controller: c,
      decoration: InputDecoration(labelText: label, hintText: hint),
      keyboardType: type,
      obscureText: obscure,
      autocorrect: false,
      enableSuggestions: !obscure,
      onChanged: onChanged,
    ),
  );

  Widget _sec(MailSecurity v, ValueChanged<MailSecurity> on) => DropdownButtonFormField<MailSecurity>(
    initialValue: v,
    decoration: const InputDecoration(labelText: 'Verbindung'),
    items: const [
      DropdownMenuItem(value: MailSecurity.sslTls, child: Text('SSL/TLS')),
      DropdownMenuItem(value: MailSecurity.startTls, child: Text('STARTTLS')),
    ],
    onChanged: (x) => on(x ?? MailSecurity.sslTls),
  );

  @override
  Widget build(BuildContext context) {
    final editing = widget.account != null;
    return Scaffold(
      appBar: AppBar(
        title: Text(editing ? 'Konto bearbeiten' : 'Konto hinzufügen'),
        actions: [
          if (editing) IconButton(tooltip: 'Konto entfernen', icon: const Icon(Icons.delete_outline), onPressed: _busy ? null : _delete),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          if (!editing) ...[
            Wrap(
              spacing: 8,
              children: [
                const Padding(padding: EdgeInsets.only(top: 8), child: Text('Vorlage:')),
                for (final p in MailProvider.all) ActionChip(label: Text(p.label), onPressed: () => _applyProvider(p)),
              ],
            ),
            if (_hint != null) Padding(padding: const EdgeInsets.symmetric(vertical: 6), child: Text(_hint!, style: Theme.of(context).textTheme.bodySmall)),
            const SizedBox(height: 8),
          ],
          _field(_name, 'Bezeichnung (optional, nur für die Kontenliste)'),
          _field(_sender, 'Absendername (steht beim Senden im Absender)', hint: 'Vor- und Nachname'),
          _field(_email, 'E-Mail-Adresse', type: TextInputType.emailAddress),
          const SizedBox(height: 8),
          Text('Posteingang (IMAP)', style: Theme.of(context).textTheme.titleSmall),
          _field(_imapHost, 'Server', hint: 'imap.example.org', type: TextInputType.url, onChanged: (v) {
            final h = v.trim();
            if (h.startsWith('imap.')) _smtpHost.text = 'smtp.${h.substring(5)}';
          }),
          Row(children: [
            SizedBox(width: 100, child: _field(_imapPort, 'Port', type: TextInputType.number)),
            const SizedBox(width: 12),
            Expanded(child: _sec(_imapSec, (x) => setState(() {
              _imapSec = x;
              _imapPort.text = x == MailSecurity.sslTls ? '993' : '143';
            }))),
          ]),
          const SizedBox(height: 8),
          Text('Postausgang (SMTP)', style: Theme.of(context).textTheme.titleSmall),
          _field(_smtpHost, 'Server', hint: 'smtp.example.org', type: TextInputType.url),
          Row(children: [
            SizedBox(width: 100, child: _field(_smtpPort, 'Port', type: TextInputType.number)),
            const SizedBox(width: 12),
            Expanded(child: _sec(_smtpSec, (x) => setState(() {
              _smtpSec = x;
              _smtpPort.text = x == MailSecurity.sslTls ? '465' : '587';
            }))),
          ]),
          const SizedBox(height: 8),
          Text('Anmeldung', style: Theme.of(context).textTheme.titleSmall),
          _field(_user, 'Benutzer (leer = E-Mail-Adresse)', type: TextInputType.emailAddress),
          _field(_password, 'Passwort', obscure: true),
          const SizedBox(height: 8),
          DropdownButtonFormField<int>(
            initialValue: const [1, 3, 6, 12, 24].contains(_months) ? _months : 6,
            decoration: const InputDecoration(labelText: 'Mails laden für die letzten (je Ordner erweiterbar)'),
            items: const [
              DropdownMenuItem(value: 1, child: Text('1 Monat')),
              DropdownMenuItem(value: 3, child: Text('3 Monate')),
              DropdownMenuItem(value: 6, child: Text('6 Monate')),
              DropdownMenuItem(value: 12, child: Text('12 Monate')),
              DropdownMenuItem(value: 24, child: Text('24 Monate')),
            ],
            onChanged: (v) => setState(() => _months = v ?? 6),
          ),
          if (widget.account != null)
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.badge_outlined),
              title: const Text('Signatur (HTML)'),
              trailing: const Icon(Icons.chevron_right),
              onTap: () async {
                final db = await MailDb.instance();
                if (!context.mounted) return;
                await Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => MailSignaturePage(account: widget.account!, db: db)));
              },
            ),
          const SizedBox(height: 8),
          Text('Farbe des Randstreifens in den Maillisten', style: Theme.of(context).textTheme.labelLarge),
          const SizedBox(height: 6),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              ChoiceChip(key: const Key('mail-color-auto'), label: const Text('Automatisch'), selected: _color == null, onSelected: (_) => setState(() => _color = null)),
              for (final c in MailColors.palette)
                InkWell(
                  key: Key('mail-color-${c.toRadixString(16)}'),
                  customBorder: const CircleBorder(),
                  onTap: () => setState(() => _color = c),
                  child: Container(
                    width: 32,
                    height: 32,
                    decoration: BoxDecoration(
                      color: Color(c),
                      shape: BoxShape.circle,
                      border: Border.all(color: _color == c ? Theme.of(context).colorScheme.onSurface : Colors.transparent, width: 3),
                    ),
                  ),
                ),
            ],
          ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Sammeleingang und Meldungen'),
            subtitle: const Text('Aus: Dieses Postfach erscheint nur einzeln und meldet sich nicht.'),
            value: _inUnified,
            onChanged: (v) => setState(() => _inUnified = v),
          ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Im Zähler oben mitzählen'),
            value: _countBadge,
            onChanged: (v) => setState(() => _countBadge = v),
          ),
          if (widget.folders.isNotEmpty) ...[
            const SizedBox(height: 8),
            DropdownButtonFormField<String?>(
              initialValue: widget.folders.any((f) => f.path == _archive) ? _archive : null,
              decoration: const InputDecoration(labelText: 'Archivordner (der Server markiert keinen)'),
              items: [
                const DropdownMenuItem<String?>(value: null, child: Text('keiner')),
                for (final f in widget.folders) DropdownMenuItem<String?>(value: f.path, child: Text(f.path, overflow: TextOverflow.ellipsis)),
              ],
              onChanged: (v) => setState(() => _archive = v),
            ),
          ],
          const SizedBox(height: 12),
          const Text('Zugangsdaten liegen nur im sicheren Speicher dieses Geräts, nicht in Nextcloud und nicht in Sicherungen.'),
          if (_error != null) ...[
            const SizedBox(height: 8),
            Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
          ],
          const SizedBox(height: 16),
          FilledButton.icon(
            key: const Key('mail-account-save'),
            onPressed: _busy ? null : _save,
            icon: _busy ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)) : const Icon(Icons.check),
            label: Text(_busy ? 'Anmeldung wird geprüft …' : 'Prüfen und speichern'),
          ),
        ],
      ),
    );
  }
}
