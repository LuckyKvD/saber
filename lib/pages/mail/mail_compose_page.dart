import 'package:saber/data/ai/ai_client.dart';
import 'package:saber/components/theming/feder_context_menu.dart';
import 'package:saber/components/scroll_actions.dart';
import '../../components/wheel_picker.dart';
import 'dart:async';
import 'dart:convert';

import 'package:enough_mail/enough_mail.dart' show MailAddress, MimeMessage;
import 'package:flutter_quill/flutter_quill.dart';
import 'package:flutter_widget_from_html_core/flutter_widget_from_html_core.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/data/mail/mail_account.dart';
import 'package:saber/data/mail/mail_compose.dart';
import 'package:saber/data/mail/mail_db.dart';
import 'package:saber/data/mail/mail_sync.dart';
import 'package:saber/data/ai/ai_tasks.dart';
import 'package:saber/data/net_errors.dart';
import 'package:saber/data/net_status.dart';
import 'package:saber/data/prefs.dart';
import 'package:saber/data/tasks/contact_search.dart';
import 'package:saber/pages/ai/ai_create_dialog.dart';
import 'package:saber/pages/ai/ai_dialog.dart';
import 'package:saber/data/tasks/dav_contacts.dart';
import 'package:saber/pages/mail/mail_attach.dart';
import 'package:saber/pages/mail/mail_spell.dart';
import 'package:saber/pages/organizer/contacts_host.dart';

/// Ergebnis des Schreibens: fertige Mail plus Entwurf (für „Rückgängig“).
class ComposeResult {
  ComposeResult(this.draft, this.message, this.recipients, this.account, {this.sendAt});

  /// Gesetzt = zeitversetzt senden.
  final DateTime? sendAt;
  final ComposeDraft draft;
  final MimeMessage message;
  final List<MailAddress> recipients;
  final MailAccount account;
}

/// Öffnet das Schreiben und versendet nach 10 Sekunden „Rückgängig“.
/// Bei Fehlern bleibt die Mail als Entwurf erhalten.
Future<void> openMailCompose(BuildContext context, {required List<MailAccount> accounts, required MailDb db, required ComposeDraft draft}) async {
  final messenger = ScaffoldMessenger.of(context);
  final nav = Navigator.of(context);
  final r = await nav.push<ComposeResult>(MaterialPageRoute(builder: (_) => MailComposePage(accounts: accounts, db: db, draft: draft)));
  if (r == null) return;
  messenger.hideCurrentSnackBar();
  final at = r.sendAt;
  if (at != null) {
    db.schedule(r.draft, at);
    db.deleteDraft(r.draft.id);
    String two(int n) => n.toString().padLeft(2, '0');
    messenger.showSnackBar(SnackBar(content: Text('Wird gesendet am ${two(at.day)}.${two(at.month)}.${at.year} um ${two(at.hour)}:${two(at.minute)} (⋮ → Geplante Mails).'), persist: false, duration: const Duration(seconds: 10)));
    return;
  }
  // Kein Netz (vom System gemeldet): nicht erst auf eine Zeitüberschreitung warten, sondern vormerken.
  // Die Mail geht automatisch raus, sobald wieder Verbindung besteht, und steht bis dahin unter „Wartende Aufgaben“.
  if (NetStatus.offline.value || NetErrors.recentlyOffline) {
    db.schedule(r.draft, DateTime.now());
    db.deleteDraft(r.draft.id);
    messenger.showSnackBar(const SnackBar(content: Text('Kein Netz: Die Mail ist vorgemerkt und geht raus, sobald du wieder online bist (Einstellungen → Wartende Aufgaben).'), persist: false, duration: Duration(seconds: 8)));
    return;
  }
  // Sicherungskopie: Die Mail liegt bis zum erfolgreichen Versand bei den Entwürfen.
  db.saveDraft(r.draft);
  final sender = MailSender(r.account, db);
  final undoSec = stows.mailUndoSec.value;
  if (undoSec > 0) {
    sender.warmUp(); // Verbindung steht, wenn die Zeit abgelaufen ist.
    // Zeit und „Rückgängig“ laufen über einen eigenen Timer: Eine Snackbar mit Aktion bleibt in
    // neueren Flutter-Versionen stehen, bis man sie wegwischt (persist), darauf darf nichts warten.
    final undo = Completer<bool>();
    messenger.showSnackBar(
      SnackBar(
        content: const Text('Wird gesendet …'),
        persist: false,
        duration: Duration(seconds: undoSec),
        action: SnackBarAction(label: 'Rückgängig', onPressed: () => undo.isCompleted ? null : undo.complete(true)),
      ),
    );
    final undone = await Future.any<bool>([undo.future, Future<bool>.delayed(Duration(seconds: undoSec), () => false)]);
    if (undone) {
      unawaited(sender.cancelWarm());
      messenger.hideCurrentSnackBar();
      if (context.mounted) await openMailCompose(context, accounts: accounts, db: db, draft: r.draft);
      return;
    }
    messenger.hideCurrentSnackBar();
  }
  final status = ValueNotifier<String>('Wird gesendet …');
  final cancelled = Completer<void>();
  final sheet = nav.context.mounted
      ? showModalBottomSheet<void>(useRootNavigator: false, 
          context: nav.context,
          isDismissible: false,
          enableDrag: false,
          builder: (ctx) => SafeArea(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const LinearProgressIndicator(),
                  const SizedBox(height: 12),
                  ValueListenableBuilder<String>(valueListenable: status, builder: (context, v, child) => Text(v)),
                  const SizedBox(height: 8),
                  Align(
                    alignment: Alignment.centerRight,
                    child: TextButton(
                      onPressed: () {
                        if (!cancelled.isCompleted) cancelled.complete();
                      },
                      child: const Text('Abbrechen (bleibt als Entwurf)'),
                    ),
                  ),
                ],
              ),
            ),
          ),
        )
      : null;
  Object? error;
  var done = false;
  try {
    await Future.any<void>([
      sender
          .send(r.message, recipients: r.recipients, replyPath: r.draft.replyPath, replyUid: r.draft.replyUid, kind: r.draft.kind, onStage: (t) => status.value = t)
          .then((_) => done = true),
      cancelled.future,
    ]);
    if (cancelled.isCompleted && !done) await sender.abort();
  } catch (e) {
    error = e;
  }
  if (nav.context.mounted && sheet != null) nav.pop();
  status.dispose();
  messenger.hideCurrentSnackBar();
  if (done) {
    db.deleteDraft(r.draft.id);
    messenger.showSnackBar(const SnackBar(content: Text('Gesendet.'), persist: false, duration: Duration(seconds: 3)));
  } else {
    unawaited(sender.cancelWarm());
    db.saveDraft(r.draft);
    messenger.showSnackBar(
      SnackBar(
        content: Text(error == null ? 'Senden abgebrochen. Die Mail liegt in den Entwürfen.' : 'Senden fehlgeschlagen, als Entwurf gesichert: $error'),
        persist: false,
        duration: const Duration(seconds: 10),
      ),
    );
  }
}

class MailComposePage extends StatefulWidget {
  const MailComposePage({super.key, required this.accounts, required this.db, required this.draft});

  final List<MailAccount> accounts;
  final MailDb db;
  final ComposeDraft draft;

  @override
  State<MailComposePage> createState() => _MailComposePageState();
}

class _MailComposePageState extends State<MailComposePage> {
  late final ComposeDraft d = widget.draft;
  late final _to = TextEditingController(text: d.to);
  late final _cc = TextEditingController(text: d.cc);
  late final _bcc = TextEditingController(text: d.bcc);
  late final _subject = TextEditingController(text: d.subject);
  late final QuillController _quill = d.deltaJson == null
      ? QuillController.basic()
      : QuillController(document: Document.fromJson(jsonDecode(d.deltaJson!) as List), selection: const TextSelection.collapsed(offset: 0));
  late final MailSpell _spell = MailSpell(_quill);
  final _focus = FocusNode();
  late var _showCc = d.cc.isNotEmpty || d.bcc.isNotEmpty;
  var _dirty = false;
  List<({String label, String email, DavContact? contact})> _contacts = const [];
  TextEditingController? _active;
  String _query = '';

  MailAccount get _account => widget.accounts.firstWhere((a) => a.id == d.accountId, orElse: () => widget.accounts.first);

  @override
  void initState() {
    super.initState();
    for (final c in [_to, _cc, _bcc]) {
      c.addListener(() => _onAddressChanged(c));
    }
    _subject.addListener(() => _dirty = true);
    _quill.addListener(() => _dirty = true);
    unawaited(_loadContacts());
    // Zwischenspeichern: Bricht die App ab oder wird das Fenster verlassen, bleibt der Entwurf erhalten.
    _autosave = Timer.periodic(const Duration(seconds: 15), (_) {
      if (!_dirty) return;
      if (_to.text.isEmpty && _subject.text.isEmpty && _quill.document.toPlainText().trim().isEmpty) return;
      _syncDraft();
      widget.db.saveDraft(d);
    });
  }

  Timer? _autosave;

  @override
  void dispose() {
    _autosave?.cancel();
    for (final c in [_to, _cc, _bcc, _subject]) {
      c.dispose();
    }
    _spell.dispose();
    _quill.dispose();
    _focus.dispose();
    super.dispose();
  }

  Future<void> _loadContacts() async {
    final list = <String, String>{};
    final cards = <String, DavContact>{};
    // Zuletzt gesehene Absender aus der Mail-Datenbank.
    try {
      for (final r in widget.db.db.select('SELECT from_name, from_addr, max(date) AS d FROM msgs WHERE from_addr <> \'\' GROUP BY lower(from_addr) ORDER BY d DESC LIMIT 800')) {
        final e = r['from_addr'] as String;
        list[e.toLowerCase()] = (r['from_name'] as String).isEmpty ? e : '${r['from_name']} <$e>';
      }
    } catch (_) {}
    // Nextcloud-Kontakte (überschreiben die Anzeige).
    try {
      final contacts = ContactsHost.cache.isNotEmpty ? ContactsHost.cache : await ContactsHost.load();
      for (final DavContact c in contacts) {
        for (final e in c.emails) {
          if (e.trim().isEmpty) continue;
          list[e.toLowerCase()] = c.name.isEmpty ? e : '${c.name} <$e>';
          cards[e.toLowerCase()] = c;
        }
      }
    } catch (_) {}
    if (!mounted) return;
    setState(() => _contacts = [for (final e in list.entries) (label: e.value, email: e.key, contact: cards[e.key])]);
  }

  void _onAddressChanged(TextEditingController c) {
    _dirty = true;
    final t = c.text;
    final last = t.split(RegExp(r'[,;]')).last.trim();
    setState(() {
      _active = c;
      _query = last.length >= 2 && !last.contains('>') ? last.toLowerCase() : '';
    });
  }

  void _pickSuggestion(String label) {
    final c = _active;
    if (c == null) return;
    final parts = c.text.split(RegExp(r'[,;]'));
    parts.removeLast();
    final next = [...parts.map((p) => p.trim()).where((p) => p.isNotEmpty), label].join(', ');
    c.text = '$next, ';
    c.selection = TextSelection.collapsed(offset: c.text.length);
    setState(() => _query = '');
  }

  List<({String label, String email, DavContact? contact})> get _suggestions {
    if (_query.isEmpty) return const [];
    // Treffer in Name oder Adresse zuerst, danach Treffer in den übrigen Feldern des Kontakts.
    final direct = [for (final c in _contacts) if (c.label.toLowerCase().contains(_query)) c];
    final other = [
      for (final c in _contacts)
        if (c.contact != null && !c.label.toLowerCase().contains(_query) && ContactSearch.matches(c.contact!, _query)) c,
    ];
    return [...direct, ...other].take(6).toList();
  }

  void _syncDraft() {
    d
      ..to = _to.text
      ..cc = _cc.text
      ..bcc = _bcc.text
      ..subject = _subject.text
      ..deltaJson = jsonEncode(_quill.document.toDelta().toJson());
  }

  Future<bool> _confirmLeave() async {
    if (!_dirty) return true;
    final r = await showDialog<String>(useRootNavigator: false, 
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Mail nicht gesendet'),
        content: const Text('Als Entwurf speichern? Anhänge werden im Entwurf nicht gespeichert.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, 'stay'), child: const Text('Weiter schreiben')),
          TextButton(onPressed: () => Navigator.pop(ctx, 'drop'), child: const Text('Verwerfen')),
          FilledButton(onPressed: () => Navigator.pop(ctx, 'save'), child: const Text('Speichern')),
        ],
      ),
    );
    if (r == 'save') {
      _syncDraft();
      widget.db.saveDraft(d);
    }
    if (r == 'drop') widget.db.deleteDraft(d.id);
    return r == 'save' || r == 'drop';
  }

  bool _validate() {
    final all = [...parseAddresses(_to.text), ...parseAddresses(_cc.text), ...parseAddresses(_bcc.text)];
    final bad = all.where((a) => !isValidEmail(a.email)).map((a) => a.email).toList();
    if (all.isEmpty || bad.isNotEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(all.isEmpty ? 'Bitte mindestens einen Empfänger angeben.' : 'Ungültige Adresse: ${bad.join(', ')}')));
      return false;
    }
    return true;
  }

  void _send({DateTime? at}) {
    if (!_validate()) return;
    _syncDraft();
    d.accountId = _account.id;
    final acc = _account;
    final built = buildMessageFromDraft(d, acc, widget.db);
    _dirty = false;
    Navigator.pop(context, ComposeResult(d, built.message, built.recipients, acc, sendAt: at));
  }

  /// Zeitpunkt wählen und die Mail zeitversetzt senden.
  Future<void> _sendLater() async {
    if (!_validate()) return;
    if (d.attachments.fold<int>(0, (n, a) => n + a.bytes.length) > MailOutbox.maxScheduledBytes) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Für zeitversetztes Senden dürfen die Anhänge zusammen höchstens 15 MB groß sein.')));
      return;
    }
    final now = DateTime.now();
    final day = await wheelDate(context: context, initialDate: now, firstDate: DateTime(now.year, now.month, now.day), lastDate: now.add(const Duration(days: 365)), helpText: 'Senden am');
    if (day == null || !mounted) return;
    final t = await wheelTime(
      context: context,
      initialTime: TimeOfDay(hour: (now.hour + 1) % 24, minute: 0),
      initialEntryMode: TimePickerEntryMode.input,
      helpText: 'Senden um',
      builder: (c, child) => MediaQuery(data: MediaQuery.of(c).copyWith(alwaysUse24HourFormat: true), child: child!),
    );
    if (t == null || !mounted) return;
    final at = DateTime(day.year, day.month, day.day, t.hour, t.minute);
    if (!at.isAfter(DateTime.now())) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Der Zeitpunkt liegt in der Vergangenheit.')));
      return;
    }
    _send(at: at);
  }

  /// KI: markierten Text (sonst den ganzen Text) prüfen oder umformulieren; bei leerem Text neuen Text schreiben lassen.
  Future<void> _ai() async {
    final len = _quill.document.length - 1;
    if (_quill.document.toPlainText().trim().isEmpty) {
      final text = await showAiWriteDialog(context, area: AiArea.mail);
      if (text == null || text.trim().isEmpty || !mounted) return;
      _quill.replaceText(0, 0, text, TextSelection.collapsed(offset: text.length));
      return;
    }
    final sel = _quill.selection;
    final hasSel = sel.isValid && !sel.isCollapsed;
    final start = hasSel ? sel.start : 0;
    final end = hasSel ? sel.end : len;
    final text = _quill.document.toPlainText().substring(start, end.clamp(start, len));
    if (text.contains('\uFFFC')) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Die Auswahl enthält Bilder. Markiere nur Text.')));
      return;
    }
    final result = await showAiDialog(context, text: text, tasks: mailTasks, canApply: true, area: AiArea.mail);
    if (result == null || !mounted) return;
    final out = result.trimRight();
    _quill.replaceText(start, end.clamp(start, len) - start, out, TextSelection.collapsed(offset: start + out.length));
  }

  Future<void> _attach() async {
    final r = await showMailAttachMenu(context, db: widget.db);
    if (r == null || !mounted) return;
    setState(() {
      d.attachments.addAll(r.attachments);
      _dirty = true;
    });
    final insert = r.insertText;
    if (insert != null) {
      final idx = _quill.selection.baseOffset < 0 ? _quill.document.length - 1 : _quill.selection.baseOffset;
      _quill.replaceText(idx, 0, insert.text, TextSelection.collapsed(offset: idx + insert.text.length));
      if (insert.link != null) _quill.formatText(idx, insert.text.length, LinkAttribute(insert.link));
    }
  }

  Widget _addressField(TextEditingController c, String label, {Key? key, Widget? suffix}) => TextField(contextMenuBuilder: federContextMenu, 
    key: key,
    controller: c,
    keyboardType: TextInputType.emailAddress,
    autocorrect: false,
    decoration: InputDecoration(labelText: label, isDense: true, suffixIcon: suffix),
    onTap: () => setState(() => _active = c),
  );

  @override
  Widget build(BuildContext context) {
    final acc = _account;
    final sig = widget.db.signature(acc.id);
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop) return;
        if (await _confirmLeave() && context.mounted) Navigator.pop(context);
      },
      child: Scaffold(
        appBar: AppBar(
          title: Text(switch (d.kind) {
            ComposeKind.neu => 'Neue Mail',
            ComposeKind.weiterleiten => 'Weiterleiten',
            _ => 'Antworten',
          }),
          actions: [ScrollActions(children: [
            IconButton(key: const Key('compose-ai'), tooltip: 'KI: prüfen, umformulieren, schreiben', icon: const Icon(Icons.auto_awesome), onPressed: _ai),
            IconButton(key: const Key('compose-attach'), tooltip: 'Anhängen oder einfügen', icon: const Icon(Icons.attach_file), onPressed: _attach),
            IconButton(key: const Key('compose-send'), tooltip: 'Senden', icon: const Icon(Icons.send), onPressed: () => _send()),
            PopupMenuButton<String>(
              onSelected: (v) {
                if (v == 'save') {
                  _syncDraft();
                  widget.db.saveDraft(d);
                  _dirty = false;
                  ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Entwurf gespeichert (ohne Anhänge).')));
                } else if (v == 'later') {
                  _sendLater();
                } else if (v == 'cc') {
                  setState(() => _showCc = !_showCc);
                } else if (v == 'spell') {
                  setState(() => _spell.enabled = !_spell.enabled);
                }
              },
              itemBuilder: (_) => [
                const PopupMenuItem(value: 'later', child: Text('Später senden …')),
                const PopupMenuItem(value: 'save', child: Text('Als Entwurf speichern')),
                PopupMenuItem(value: 'cc', child: Text(_showCc ? 'Kopie/Blindkopie ausblenden' : 'Kopie/Blindkopie zeigen')),
                PopupMenuItem(value: 'spell', child: Text(_spell.enabled ? 'Rechtschreibprüfung ausschalten' : 'Rechtschreibprüfung einschalten')),
              ],
            ),
          ])],
        ),
        body: Column(
          children: [
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
                children: [
                  if (widget.accounts.length > 1)
                    DropdownButtonFormField<String>(
                      initialValue: acc.id,
                      decoration: const InputDecoration(labelText: 'Von', isDense: true),
                      items: [for (final a in widget.accounts) DropdownMenuItem(value: a.id, child: Text('${a.label} <${a.email}>', overflow: TextOverflow.ellipsis))],
                      onChanged: (v) => setState(() => d.accountId = v ?? d.accountId),
                    )
                  else
                    Text('Von: ${acc.label} <${acc.email}>', style: Theme.of(context).textTheme.bodySmall),
                  _addressField(_to, 'An', key: const Key('compose-to'), suffix: IconButton(icon: Icon(_showCc ? Icons.expand_less : Icons.expand_more), tooltip: 'Kopie/Blindkopie', onPressed: () => setState(() => _showCc = !_showCc))),
                  if (_showCc) ...[
                    _addressField(_cc, 'Kopie (Cc)'),
                    _addressField(_bcc, 'Blindkopie (Bcc)'),
                  ],
                  for (final s in _suggestions)
                    ListTile(dense: true, leading: const Icon(Icons.person_outline, size: 18), title: Text(s.label), onTap: () => _pickSuggestion(s.label)),
                  TextField(contextMenuBuilder: federContextMenu, key: const Key('compose-subject'), controller: _subject, decoration: const InputDecoration(labelText: 'Betreff', isDense: true)),
                  const SizedBox(height: 8),
                  if (d.attachments.isNotEmpty)
                    Wrap(
                      spacing: 6,
                      children: [
                        for (final a in d.attachments)
                          InputChip(
                            avatar: const Icon(Icons.attach_file, size: 16),
                            label: Text('${a.name} (${(a.bytes.length / 1024).ceil()} KB)'),
                            onDeleted: () => setState(() => d.attachments.remove(a)),
                          ),
                      ],
                    ),
                  Container(
                    constraints: const BoxConstraints(minHeight: 220),
                    decoration: BoxDecoration(border: Border.all(color: Theme.of(context).dividerColor), borderRadius: BorderRadius.circular(6)),
                    padding: const EdgeInsets.all(8),
                    child: QuillEditor.basic(
                      controller: _quill,
                      focusNode: _focus,
                      config: QuillEditorConfig(contextMenuBuilder: federQuillMenu, placeholder: 'Text …', minHeight: 200, padding: EdgeInsets.zero, textSpanBuilder: _spell.spanBuilder),
                    ),
                  ),
                  MailSpellBar(spell: _spell),
                  if (sig.isNotEmpty)
                    SwitchListTile(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      title: const Text('Signatur anfügen'),
                      value: d.withSignature,
                      onChanged: (v) => setState(() => d.withSignature = v),
                    ),
                  if (sig.isNotEmpty && d.withSignature)
                    Opacity(opacity: 0.8, child: HtmlWidget(sig, textStyle: Theme.of(context).textTheme.bodySmall)),
                  if (d.quoteHtml.isNotEmpty)
                    ExpansionTile(
                      tilePadding: EdgeInsets.zero,
                      title: Text(d.kind == ComposeKind.weiterleiten ? 'Weitergeleitete Nachricht' : 'Zitierter Text'),
                      children: [HtmlWidget(d.quoteHtml, textStyle: Theme.of(context).textTheme.bodySmall)],
                    ),
                ],
              ),
            ),
            SafeArea(
              top: false,
              child: QuillSimpleToolbar(
                controller: _quill,
                config: QuillSimpleToolbarConfig(
                  buttonOptions: QuillSimpleToolbarButtonOptions(
                    fontFamily: const QuillToolbarFontFamilyButtonOptions(
                      items: {'Arial': 'LiberationSans', 'Times New Roman': 'LiberationSerif', 'Calibri': 'Carlito', 'Handschrift': 'Neucha'},
                      initialValue: 'Arial',
                    ),
                    fontSize: QuillToolbarFontSizeButtonOptions(
                      items: {for (final s in [8, 9, 10, 11, 12, 13, 14, 16, 18, 20, 22, 24, 28, 32, 36, 48]) '$s': '$s'},
                      initialValue: '14',
                    ),
                  ),
                  multiRowsDisplay: false,
                  showFontFamily: true,
                  showFontSize: true,
                  showUndo: true,
                  showRedo: true,
                  showBoldButton: true,
                  showItalicButton: true,
                  showUnderLineButton: true,
                  showStrikeThrough: true,
                  showColorButton: true,
                  showBackgroundColorButton: false,
                  showClearFormat: true,
                  showAlignmentButtons: true,
                  showHeaderStyle: false,
                  showListNumbers: true,
                  showListBullets: true,
                  showListCheck: false,
                  showCodeBlock: false,
                  showQuote: true,
                  showIndent: false,
                  showLink: true,
                  showInlineCode: false,
                  showSearchButton: false,
                  showSubscript: false,
                  showSuperscript: false,
                  showSmallButton: false,
                  showDirection: false,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Startet eine Antwort, „Allen antworten“ oder Weiterleitung aus einer gelesenen Mail.
ComposeDraft draftFromMail(MailContent c, MailAccount acc, ComposeKind kind, {Set<int>? attach}) {
  final m = c.message;
  final msgId = m.getHeaderValue('message-id')?.trim();
  final refs = [m.getHeaderValue('references')?.trim() ?? '', msgId ?? ''].where((s) => s.isNotEmpty).join(' ');
  String to = '', cc = '';
  if (kind != ComposeKind.weiterleiten) {
    final replyTo = m.replyTo?.isNotEmpty == true ? m.replyTo! : (m.from ?? const <MailAddress>[]);
    final own = acc.email.toLowerCase();
    String fmt(MailAddress a) => (a.personalName?.isNotEmpty ?? false) ? '${a.personalName} <${a.email}>' : a.email;
    to = replyTo.map(fmt).join(', ');
    if (kind == ComposeKind.alleAntworten) {
      final seen = {...replyTo.map((a) => a.email.toLowerCase()), own};
      final more = [...?m.to, ...?m.cc].where((a) => seen.add(a.email.toLowerCase())).map(fmt);
      cc = more.join(', ');
    }
  }
  final draft = ComposeDraft(
    accountId: acc.id,
    to: to,
    cc: cc,
    subject: prefixedSubject(c.header.subject, kind),
    quoteHtml: kind == ComposeKind.weiterleiten ? forwardHtml(c) : replyQuoteHtml(c),
    inReplyTo: kind == ComposeKind.weiterleiten ? null : msgId,
    references: kind == ComposeKind.weiterleiten ? null : refs,
    replyPath: c.header.path,
    replyUid: c.header.uid,
    kind: kind,
  );
  // Ohne Auswahl: Weiterleiten nimmt alle Anhänge mit, Antworten keinen. Mit Auswahl nur die gewählten.
  final wanted = attach ?? (kind == ComposeKind.weiterleiten ? {for (var i = 0; i < c.attachments.length; i++) i} : <int>{});
  for (var i = 0; i < c.attachments.length; i++) {
    if (!wanted.contains(i)) continue;
    final a = c.attachments[i];
    final b = c.attachmentBytes(a);
    if (b != null) draft.attachments.add(ComposeAttachment(a.name, b, mime: a.mime));
  }
  return draft;
}

/// Fragt bei Antwort oder Weiterleitung, welche Anhänge der Mail mitgesendet werden. Ohne Anhänge: keine Frage.
/// `null` = abgebrochen. Voreinstellung: Weiterleiten alle an, Antworten alle aus.
Future<Set<int>?> askAttachments(BuildContext context, MailContent c, ComposeKind kind) async {
  if (c.attachments.isEmpty) return <int>{};
  final fwd = kind == ComposeKind.weiterleiten;
  final on = <int>{if (fwd) for (var i = 0; i < c.attachments.length; i++) i};
  return showDialog<Set<int>>(useRootNavigator: false, 
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, set) => AlertDialog(
        key: const Key('mail-attach-ask'),
        title: Text(fwd ? 'Anhänge weiterleiten?' : 'Anhänge mitsenden?'),
        content: SizedBox(
          width: 360,
          child: ListView(
            shrinkWrap: true,
            children: [
              for (var i = 0; i < c.attachments.length; i++)
                CheckboxListTile(
                  key: Key('mail-attach-$i'),
                  value: on.contains(i),
                  title: Text(c.attachments[i].name, maxLines: 2, overflow: TextOverflow.ellipsis),
                  subtitle: c.attachments[i].size == null ? null : Text('${(c.attachments[i].size! / 1024).ceil()} KB'),
                  onChanged: (v) => set(() => v == true ? on.add(i) : on.remove(i)),
                ),
            ],
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Abbrechen')),
          TextButton(key: const Key('mail-attach-none'), onPressed: () => Navigator.pop(ctx, <int>{}), child: const Text('Keine')),
          FilledButton(key: const Key('mail-attach-ok'), onPressed: () => Navigator.pop(ctx, {...on}), child: const Text('Weiter')),
        ],
      ),
    ),
  );
}
