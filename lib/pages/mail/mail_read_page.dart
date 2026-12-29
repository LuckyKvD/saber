import 'package:saber/pages/mail/share_or_mail.dart';
import 'package:saber/pages/move/file_finding.dart';
import 'package:saber/pages/import/open_special.dart';
import 'package:saber/components/theming/feder_context_menu.dart';
import 'package:saber/components/scroll_actions.dart';
import 'dart:async';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/services.dart';
import 'package:flutter_widget_from_html_core/flutter_widget_from_html_core.dart';
import 'package:material_ui/material_ui.dart';
import 'package:open_file/open_file.dart';
import 'package:path_provider/path_provider.dart';
import 'package:printing/printing.dart';
import 'package:saber/data/mail/mail_account.dart';
import 'package:saber/data/mail/mail_compose.dart';
import 'package:saber/data/mail/mail_db.dart';
import 'package:saber/data/mail/mail_html.dart';
import 'package:saber/data/mail/mail_rules.dart';
import 'package:saber/data/mail/mail_sync.dart';
import 'package:saber/data/net_errors.dart';
import 'package:saber/data/prefs.dart';
import 'package:saber/data/ai/ai_client.dart';
import 'package:saber/data/translate/html_translate.dart';
import 'package:saber/data/translate/ml_translate.dart';
import 'package:saber/data/translate/translator.dart';
import 'package:saber/components/pdf_print.dart';
import 'package:saber/pages/attachment_viewer.dart';
import 'package:saber/pages/browser/feder_browser.dart';
import 'package:saber/pages/mail/mail_actions.dart';
import 'package:saber/pages/mail/mail_ai.dart';
import 'package:saber/pages/mail/mail_snooze.dart';
import 'package:saber/pages/mail/mail_compose_page.dart';
import 'package:saber/pages/mail/mail_to_feder.dart';
import 'package:saber/data/mail/mail_pins.dart';
import 'package:share_plus/share_plus.dart';
import 'package:url_launcher/url_launcher.dart';

/// Mail lesen: HTML bereinigt und ohne JavaScript, externe Bilder erst nach Freigabe,
/// Links mit Zielanzeige, Anhänge öffnen, teilen oder speichern.
/// Gibt beim Schließen ggf. eine [PlannedMailAction] (Löschen, Verschieben, Archiv) zurück,
/// die die Liste mit „Rückgängig“ ausführt.
class MailReadPage extends StatefulWidget {
  const MailReadPage({super.key, required this.sync, required this.header, this.initialReply});

  final MailSync sync;
  final MailHeader header;

  /// Aus dem Meldefenster: nach dem Laden gleich antworten oder weiterleiten.
  final ComposeKind? initialReply;

  @override
  State<MailReadPage> createState() => _MailReadPageState();
}

class _MailReadPageState extends State<MailReadPage> {
  MailContent? _content;
  String? _error;
  var _showHtml = true;
  var _allowRemote = false;
  var _replied = false;
  final _tempFiles = <File>[];
  late bool _flagged = widget.header.flagged;
  String? _trText;
  String? _trHtml;
  bool _showTranslated = false;
  bool _translating = false;

  /// Mit HTML-Ansicht wird das HTML übersetzt (Formatierung bleibt), sonst der Text.
  bool get _htmlMode => _showHtml && _content?.html != null;
  bool get _haveTranslation => _htmlMode ? _trHtml != null : _trText != null;

  /// [ai] / [ml] = ausdrücklich per KI bzw. auf dem Gerät übersetzen (nach Nachfrage, wenn das DeepL-Kontingent erschöpft ist).
  Future<void> _translate({bool auto = false, bool ai = false, bool ml = false}) async {
    final c = _content;
    if (c == null || _translating) return;
    if (_haveTranslation) {
      setState(() => _showTranslated = !_showTranslated);
      return;
    }
    if (!Translator.available) {
      if (!auto && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: Text('Kein Übersetzer eingerichtet (Einstellungen → Übersetzer).'),
        ));
      }
      return;
    }
    setState(() => _translating = true);
    String? retry;
    var failed = false;
    void showStatus() {
      final st = MlTranslate.status.value;
      if (st == null || !mounted) return;
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(duration: const Duration(minutes: 5), content: Text(MlTranslate.statusText(st))));
    }
    MlTranslate.status.addListener(showStatus);
    try {
      if (_htmlMode) {
        final clean = sanitizeMailHtml(c.html!, allowRemote: _allowRemote, cidImages: c.cidImages, pageBackground: true);
        // Nur die Textstellen gehen zum Übersetzer, das HTML-Gerüst bleibt wie es ist.
        _trHtml = await translateHtmlTexts(clean.html, (t) => Translator.translateAll(t, forceAi: ai, forceMl: ml));
      } else {
        _trText = (await Translator.translateAll([c.text], forceAi: ai, forceMl: ml)).first;
      }
      if (mounted) setState(() => _showTranslated = true);
    } on TranslateQuotaException {
      // Nie automatisch auf die KI wechseln: erst nachfragen, und nur auf Knopfdruck.
      if (!auto && mounted) {
        retry = await _askFallback();
      }
    } on TranslateException catch (e) {
      failed = true;
      if (mounted) {
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(SnackBar(content: Text(e.message)));
      }
    } finally {
      MlTranslate.status.removeListener(showStatus);
      if (mounted) {
        if (!failed) ScaffoldMessenger.of(context).hideCurrentSnackBar();
        setState(() => _translating = false);
      }
    }
    if (retry != null && mounted) await _translate(ai: retry == 'ai', ml: retry == 'ml');
  }

  /// Fragt, wie weiter übersetzt werden soll: 'ml' (auf dem Gerät), 'ai' (KI) oder null (abbrechen).
  Future<String?> _askFallback() => showDialog<String>(
    context: context,
    builder: (c) => AlertDialog(
      key: const Key('mail-translate-ai-ask'),
      title: const Text('DeepL-Kontingent aufgebraucht'),
      content: Text(
        'Diese Mail stattdessen übersetzen:\n\n'
        '• Auf dem Gerät: der Text bleibt auf dem Gerät, die Qualität ist einfacher.\n'
        '${AiClient.configured ? '• Mit KI: bessere Qualität, der Mailtext geht an den KI-Anbieter.' : '• Mit KI: nicht eingerichtet (Einstellungen → KI).'}',
      ),
      actions: [
        TextButton(key: const Key('mail-translate-ai-no'), onPressed: () => Navigator.pop(c), child: const Text('Abbrechen')),
        if (AiClient.configured)
          TextButton(key: const Key('mail-translate-ai-yes'), onPressed: () => Navigator.pop(c, 'ai'), child: const Text('Mit KI')),
        if (MlTranslate.available)
          FilledButton(key: const Key('mail-translate-ml-yes'), onPressed: () => Navigator.pop(c, 'ml'), child: const Text('Auf dem Gerät')),
      ],
    ),
  );

  Future<void> _plan(MailAction a) async {
    final sync = widget.sync;
    final plan = await planMailAction(context, a, widget.header, sync.account, sync.db.folders(sync.account.id), top: sync.db.topMoveTargets(sync.account.id));
    if (plan != null && mounted) Navigator.pop(context, plan);
  }

  /// Original-HTML der Mail anzeigen (Fehlersuche bei falscher Darstellung; dort auch kopieren und teilen).
  void _showSource() {
    final html = _content?.html;
    if (html == null || html.isEmpty) return;
    Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => MailSourcePage(html: html)));
  }

  /// Spam markieren bzw. „Kein Spam“ (siehe Mail-Liste).
  Future<void> _spam() async {
    final sync = widget.sync;
    final folders = sync.db.folders(sync.account.id);
    final cur = folders.where((f) => f.path == widget.header.path).firstOrNull;
    final inJunk = cur?.flags == 'junk';
    final target = folders.where((f) => f.flags == (inJunk ? 'inbox' : 'junk')).firstOrNull;
    if (target == null) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(inJunk ? 'Kein Posteingang gefunden.' : 'Kein Spam-Ordner gefunden. Prüfe die Ordnerzuordnung des Kontos.')));
      return;
    }
    final addr = widget.header.fromAddr.trim().toLowerCase();
    if (inJunk) {
      MailRules.removeSpamRules(sync.db, sync.account.id, [addr], cur!.path);
    } else {
      final withRule = await askSpamRule(context, {if (addr.isNotEmpty) addr});
      if (withRule == null || !mounted) return;
      if (withRule) MailRules.addSpamRules(sync.db, sync.account.id, [addr], target.path);
    }
    if (mounted) Navigator.pop(context, PlannedMailAction(MailAction.move, widget.header, target: target));
  }

  Future<void> _reply(ComposeKind kind) async {
    final c = _content;
    if (c == null) return;
    final accounts = await MailAccounts.load();
    if (!mounted) return;
    final pick = await askAttachments(context, c, kind);
    if (pick == null || !mounted) return;
    final draft = draftFromMail(c, widget.sync.account, kind, attach: pick);
    await openMailCompose(context, accounts: accounts, db: widget.sync.db, draft: draft);
  }

  Future<void> _toggleFlag() async {
    try {
      await widget.sync.setFlags(widget.header, flagged: !_flagged);
      if (mounted) setState(() => _flagged = !_flagged);
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Markieren fehlgeschlagen: $e')));
    }
  }

  Future<void> _markUnread() async {
    try {
      await widget.sync.setFlags(widget.header, seen: false);
      if (mounted) Navigator.pop(context);
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Fehlgeschlagen: $e')));
    }
  }

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    // Geöffnete Anhänge liegen nur kurz unverschlüsselt im App-Cache.
    for (final f in _tempFiles) {
      try {
        f.parent.deleteSync(recursive: true);
      } catch (_) {}
    }
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final c = await widget.sync.read(widget.header);
      if (mounted) setState(() => _content = c);
      if (mounted && widget.initialReply != null && !_replied) {
        _replied = true;
        unawaited(_reply(widget.initialReply!));
      }
      if (mounted && stows.translateAuto.value && Translator.target == 'DE' && Translator.available && c.text.trim().isNotEmpty && !Translator.looksGerman(c.text)) {
        unawaited(_translate(auto: true));
      }
    } catch (e) {
      if (mounted) setState(() => _error = 'Mail konnte nicht geladen werden: $e');
    }
  }

  String _date(DateTime d) {
    String two(int n) => n.toString().padLeft(2, '0');
    return '${two(d.day)}.${two(d.month)}.${d.year} ${two(d.hour)}:${two(d.minute)}';
  }

  static String _size(int? b) {
    if (b == null) return '';
    if (b < 1024) return '$b B';
    if (b < 1024 * 1024) return '${(b / 1024).toStringAsFixed(0)} KB';
    return '${(b / 1024 / 1024).toStringAsFixed(1)} MB';
  }

  Future<bool> _onLink(String url) async {
    final uri = Uri.tryParse(url);
    if (uri == null) return true;
    if (uri.scheme == 'mailto' || uri.scheme == 'tel') {
      await launchUrl(uri);
      return true;
    }
    if (!mounted) return true;
    // true = Feder-Browser, false = externer Browser, null = Abbrechen.
    final inFeder = await showDialog<bool>(useRootNavigator: false, 
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Link öffnen?'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Ziel: ${uri.host}', style: const TextStyle(fontWeight: FontWeight.bold)),
            const SizedBox(height: 6),
            SelectableText(contextMenuBuilder: federContextMenu, url, style: Theme.of(ctx).textTheme.bodySmall),
            if (uri.scheme == 'http') ...[
              const SizedBox(height: 6),
              const Text('Achtung: unverschlüsselte Verbindung (http).'),
            ],
          ],
        ),
        actions: [
          TextButton(key: const Key('link-cancel'), onPressed: () => Navigator.pop(ctx), child: const Text('Abbrechen')),
          TextButton(key: const Key('link-external'), onPressed: () => Navigator.pop(ctx, false), child: const Text('Externer Browser')),
          FilledButton(key: const Key('link-open'), onPressed: () => Navigator.pop(ctx, true), child: const Text('Öffnen')),
        ],
      ),
    );
    if (inFeder == null || !mounted) return true;
    if (inFeder && (uri.scheme == 'http' || uri.scheme == 'https')) {
      await Navigator.of(context).push(federBrowserRoute(uri));
    } else {
      await openLink(context, uri, forceExternal: true);
    }
    return true;
  }

  /// Druckt die Mail über den Android-Druckdialog. Es wird die bereinigte Fassung gedruckt
  /// (ohne nachgeladene Fernbilder, solange sie nicht erlaubt sind), mit Kopfzeile.
  Future<void> _printMail() async {
    final c = _content;
    if (c == null) return;
    final h = widget.header;
    String esc(String x) => x.replaceAll('&', '&amp;').replaceAll('<', '&lt;').replaceAll('>', '&gt;');
    final body = c.html != null
        ? sanitizeMailHtml(c.html!, allowRemote: _allowRemote, cidImages: c.cidImages, pageBackground: true).html
        : '<pre style="white-space:pre-wrap;font-family:inherit">${esc(c.text)}</pre>';
    final from = h.fromName.isEmpty ? h.fromAddr : '${h.fromName} <${h.fromAddr}>';
    final doc = '<html><head><meta charset="utf-8"><style>body{font-family:sans-serif;font-size:11pt}'
        '.kopf{border-bottom:1px solid #999;margin-bottom:12px;padding-bottom:8px}img{max-width:100%;height:auto}</style></head><body>'
        '<div class="kopf"><b>${esc(h.subject.isEmpty ? '(kein Betreff)' : h.subject)}</b><br>Von: ${esc(from)}<br>An: ${esc(h.to)}<br>Datum: ${h.date.toLocal().toString().substring(0, 16)}</div>'
        '$body</body></html>';
    try {
      await Printing.layoutPdf(
        name: h.subject.isEmpty ? 'Mail' : h.subject,
        onLayout: (format) => Printing.convertHtml(html: doc, format: format),
      );
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Drucken ging nicht: $e')));
    }
  }

  Future<File?> _tempFile(MailAttachment a) async {
    final bytes = _content?.attachmentBytes(a);
    if (bytes == null) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Anhang ließ sich nicht lesen.')));
      return null;
    }
    final dir = await Directory('${(await getTemporaryDirectory()).path}/post-anhang-${DateTime.now().microsecondsSinceEpoch}').create(recursive: true);
    final safe = a.name.replaceAll(RegExp(r'[\\/:*?"<>|]'), '_');
    final f = await File('${dir.path}/$safe').writeAsBytes(bytes, flush: true);
    _tempFiles.add(f);
    return f;
  }

  Future<void> _openExternal(MailAttachment a) async {
    if (SpecialFiles.handles(a.name, a.mime)) {
      final bytes = _content?.attachmentBytes(a);
      if (bytes != null) await SpecialFiles.open(context, a.name, bytes, mime: a.mime);
      return;
    }
    final f = await _tempFile(a);
    if (f == null) return;
    final r = await OpenFile.open(f.path, type: a.mime);
    if (r.type != ResultType.done && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Keine App zum Öffnen gefunden (${r.message}).')));
    }
  }

  Future<void> _attachment(MailAttachment a) async {
    final choice = await showModalBottomSheet<String>(useRootNavigator: false, 
      context: context,
      isScrollControlled: true,
      builder: (ctx) => SafeArea(
        child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(title: Text(a.name), subtitle: Text('${a.mime} ${_size(a.size)}')),
            if (SpecialFiles.handles(a.name, a.mime))
              ListTile(
                key: const Key('mail-att-special'),
                leading: Icon(switch (SpecialFiles.kind(a.name, a.mime)) { 'ics' => Icons.event, 'vcf' => Icons.person_add_alt_1, _ => Icons.wallet }),
                title: Text(switch (SpecialFiles.kind(a.name, a.mime)) { 'ics' => 'In den Kalender übernehmen', 'vcf' => 'In die Kontakte übernehmen', _ => 'Wallet-Karte öffnen mit …' }),
                onTap: () => Navigator.pop(ctx, 'feder'),
              ),
            if (!SpecialFiles.handles(a.name, a.mime))
            ListTile(leading: const Icon(Icons.visibility_outlined), title: const Text('In Feder öffnen'), subtitle: const Text('PDF und Bilder im Betrachter, Word, Excel und OpenDocument in die Ablage'), onTap: () => Navigator.pop(ctx, 'feder')),
            ListTile(leading: const Icon(Icons.open_in_new), title: const Text('Mit anderer App öffnen'), onTap: () => Navigator.pop(ctx, 'open')),
            ListTile(leading: const Icon(Icons.note_add_outlined), title: const Text('Text in Dokument oder Tabelle übernehmen'), subtitle: const Text('docx, xlsx, pdf, txt, csv, html'), onTap: () => Navigator.pop(ctx, 'extract')),
            ListTile(leading: const Icon(Icons.save_alt), title: const Text('Speichern unter …'), onTap: () => Navigator.pop(ctx, 'save')),
            if (attachmentTypeOf(a.name) == AttachmentType.pdf) ListTile(key: const Key('mail-att-library'), leading: const Icon(Icons.local_library_outlined), title: const Text('In Lesestube ablegen …'), subtitle: const Text('Ordner wählen'), onTap: () => Navigator.pop(ctx, 'library')),
            if (attachmentTypeOf(a.name) == AttachmentType.pdf) ...findingTiles(ctx, 'mail-att'),
            if (attachmentTypeOf(a.name) == AttachmentType.pdf) ListTile(key: const Key('mail-att-print'), leading: const Icon(Icons.print_outlined), title: const Text('Drucken …'), subtitle: const Text('mit Auswahl der Seiten'), onTap: () => Navigator.pop(ctx, 'print')),
            ListTile(leading: const Icon(Icons.share), title: const Text('Teilen'), onTap: () => Navigator.pop(ctx, 'share')),
          ],
        ),
        ),
      ),
    );
    if (choice == null) return;
    try {
      if (findingChoice(choice) case final kind?) {
        final bytes = _content?.attachmentBytes(a);
        if (bytes != null && mounted) await fileAsFinding(context, kind, bytes);
        return;
      }
      switch (choice) {
        case 'feder':
          final bytes = _content?.attachmentBytes(a);
          if (bytes == null) return;
          SpecialFiles.handles(a.name, a.mime)
              ? await SpecialFiles.open(context, a.name, bytes, mime: a.mime)
              : await openAttachmentBytes(context, a.name, bytes, openExternal: () => _openExternal(a));
        case 'extract':
          final cc = _content;
          if (cc != null) await convertAttachmentToFeder(context, cc, a);
        case 'open':
          await _openExternal(a);
        case 'save':
          final bytes = _content?.attachmentBytes(a);
          if (bytes == null) return;
          final path = await FilePicker.saveFile(fileName: a.name, bytes: bytes);
          if (path != null && mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Gespeichert.')));
        case 'library':
          final lb = _content?.attachmentBytes(a);
          if (lb == null) return;
          await pdfToLibrary(context, a.name, lb);
        case 'print':
          final bytes = _content?.attachmentBytes(a);
          if (bytes == null) return;
          await PdfPrint.printPdf(context, bytes, a.name);
        case 'share':
          final f = await _tempFile(a);
          if (f == null) return;
          await shareOrMail(context, ShareParams(files: [XFile(f.path, mimeType: a.mime)]));
      }
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Fehlgeschlagen: $e')));
    }
  }

  /// Ein Teil der Mail ließ sich nicht darstellen (z. B. ein Bild). Der Rest bleibt stehen; hier steht nur ein
  /// kurzer Hinweis mit der Ursache, statt den ganzen Mailtext an dieser Stelle einzublenden.
  Widget _renderError(Object error) {
    // Ein Bild, das sich nicht laden lässt (Server nicht erreichbar, Namensauflösung, HTTP-Fehler): nur ein leiser Hinweis.
    if (NetErrors.isOffline(error) || error is HttpException) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 2),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.image_not_supported_outlined, size: 14, color: Theme.of(context).hintColor),
            const SizedBox(width: 6),
            Text('Bild nicht geladen', key: const Key('mail-image-failed'), style: Theme.of(context).textTheme.bodySmall),
          ],
        ),
      );
    }
    final detail = '$error'.replaceAll(RegExp(r'\s+'), ' ');
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Wrap(
        spacing: 8,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Icon(Icons.broken_image_outlined, size: 16, color: Theme.of(context).hintColor),
          Text(
            'Teil nicht darstellbar: ${detail.length > 160 ? '${detail.substring(0, 160)} …' : detail}',
            key: const Key('mail-render-error'),
            style: Theme.of(context).textTheme.bodySmall,
          ),
          TextButton(onPressed: () => setState(() => _showHtml = false), child: const Text('Als Text zeigen')),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final h = widget.header;
    final c = _content;
    final small = Theme.of(context).textTheme.bodySmall;
    final hasHtml = c?.html != null;
    final clean = c != null && hasHtml ? sanitizeMailHtml(c.html!, allowRemote: _allowRemote, cidImages: c.cidImages, pageBackground: true) : null;
    return Scaffold(
      appBar: AppBar(
        title: Text(h.subject.isEmpty ? '(kein Betreff)' : h.subject, maxLines: 1, overflow: TextOverflow.ellipsis),
        actions: [ScrollActions(children: [
          IconButton(
            key: const Key('mail-read-translate'),
            tooltip: !_haveTranslation ? 'Übersetzen (${Translator.providerLabel})' : (_showTranslated ? 'Original zeigen' : 'Übersetzung zeigen'),
            icon: _translating
                ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2))
                : Icon(Icons.translate, color: _showTranslated ? Theme.of(context).colorScheme.primary : null),
            onPressed: c == null || _translating ? null : _translate,
          ),
          PopupMenuButton<String>(
            key: const Key('mail-read-ai'),
            tooltip: 'KI (nur auf Tastendruck)',
            icon: const Icon(Icons.auto_awesome),
            enabled: c != null,
            onSelected: (v) async {
              final mail = _content;
              if (mail == null) return;
              switch (v) {
                case 'sum':
                  await showMailSummary(context, mail);
                case 'reply':
                  final accounts = await MailAccounts.load();
                  if (!mounted) return;
                  await draftMailReply(context, mail, account: widget.sync.account, accounts: accounts, db: widget.sync.db);
                case 'find':
                  await findMailItems(context, mail);
              }
            },
            itemBuilder: (_) => const [
              PopupMenuItem(key: Key('mail-ai-sum'), value: 'sum', child: Text('Zusammenfassen')),
              PopupMenuItem(key: Key('mail-ai-reply'), value: 'reply', child: Text('Antwort entwerfen')),
              PopupMenuItem(key: Key('mail-ai-find'), value: 'find', child: Text('Termine und Aufgaben finden')),
            ],
          ),
          IconButton(
            key: const Key('mail-reply'),
            tooltip: 'Antworten',
            icon: const Icon(Icons.reply),
            onPressed: c == null ? null : () => _reply(ComposeKind.antwort),
          ),
          IconButton(
            key: const Key('mail-read-flag'),
            tooltip: _flagged ? 'Markierung entfernen' : 'Markieren',
            icon: Icon(_flagged ? Icons.flag : Icons.outlined_flag, color: _flagged ? Colors.orange : null),
            onPressed: _toggleFlag,
          ),
          IconButton(
            key: const Key('mail-read-move'),
            tooltip: 'Verschieben',
            icon: const Icon(Icons.drive_file_move_outline),
            onPressed: () => _plan(MailAction.move),
          ),
          IconButton(
            key: const Key('mail-read-trash'),
            tooltip: 'Löschen (Papierkorb)',
            icon: const Icon(Icons.delete_outline),
            onPressed: () => _plan(MailAction.trash),
          ),
          PopupMenuButton<String>(
            onSelected: (v) {
              switch (v) {
                case 'pin':
                  setState(() => widget.sync.db.setPinned([widget.header], !widget.sync.db.isPinned(widget.header)));
                case 'toTask':
                  if (c != null) convertMailToFeder(context, c, FederTarget.task);
                case 'toEvent':
                  if (c != null) convertMailToFeder(context, c, FederTarget.event);
                case 'toSheet':
                  if (c != null) convertMailToSheet(context, c);
                case 'toDoc':
                  if (c != null) convertMailToFeder(context, c, FederTarget.doc);
                case 'replyAll':
                  _reply(ComposeKind.alleAntworten);
                case 'forward':
                  _reply(ComposeKind.weiterleiten);
                case 'spam':
                  _spam();
                case 'archive':
                  _plan(MailAction.archive);
                case 'delete':
                  _plan(MailAction.delete);
                case 'snooze':
                  snoozeMails(context, widget.sync.db, [widget.header]).then((ok) {
                    if (ok && mounted) Navigator.pop(context);
                  });
                case 'unread':
                  _markUnread();
                case 'html':
                  setState(() => _showHtml = !_showHtml);
                case 'source':
                  _showSource();
                case 'translate':
                  _translate();
                case 'printMail':
                  _printMail();
              }
            },
            itemBuilder: (_) => [
              PopupMenuItem(value: 'spam', child: Text(widget.sync.db.folders(widget.sync.account.id).any((f) => f.path == widget.header.path && f.flags == 'junk') ? 'Kein Spam' : 'Als Spam markieren')),
              PopupMenuItem(value: 'pin', child: Text(widget.sync.db.isPinned(widget.header) ? 'Anheftung lösen' : 'Oben anheften')),
              if (c != null) const PopupMenuItem(value: 'replyAll', child: Text('Allen antworten')),
              if (c != null) const PopupMenuItem(value: 'toTask', child: Text('In Feder: Aufgabe anlegen')),
              if (c != null) const PopupMenuItem(value: 'toEvent', child: Text('In Feder: Termin anlegen')),
              if (c != null) const PopupMenuItem(value: 'toDoc', child: Text('In Feder: Dokument anlegen')),
              if (c != null) const PopupMenuItem(value: 'toSheet', child: Text('In Feder: Tabelle aus Mail anlegen')),
              if (c != null) const PopupMenuItem(value: 'forward', child: Text('Weiterleiten')),
              const PopupMenuItem(value: 'snooze', child: Text('Erinnern …')),
              const PopupMenuItem(value: 'archive', child: Text('Archivieren')),
              const PopupMenuItem(value: 'unread', child: Text('Als ungelesen markieren')),
              const PopupMenuItem(value: 'delete', child: Text('Endgültig löschen')),
              if (c != null) const PopupMenuItem(key: Key('mail-print'), value: 'printMail', child: Text('Mail drucken …')),
              PopupMenuItem(value: 'translate', child: Text(!_haveTranslation ? 'Übersetzen (${Translator.providerLabel})' : (_showTranslated ? 'Original zeigen' : 'Übersetzung zeigen'))),
              if (hasHtml) PopupMenuItem(value: 'html', child: Text(_showHtml ? 'Als Text zeigen' : 'Formatiert zeigen')),
              if (hasHtml) const PopupMenuItem(value: 'source', child: Text('HTML-Quelltext anzeigen')),
            ],
          ),
        ])],
      ),
      body: _error != null
          ? Center(child: Padding(padding: const EdgeInsets.all(24), child: Text(_error!, textAlign: TextAlign.center)))
          : c == null
          ? const Center(child: CircularProgressIndicator())
          : SelectionArea(
              contextMenuBuilder: federSelectionMenu,
              child: ListView(
              key: const Key('mail-read'),
              padding: const EdgeInsets.all(16),
              children: [
                Text(h.subject.isEmpty ? '(kein Betreff)' : h.subject, style: Theme.of(context).textTheme.titleMedium),
                const SizedBox(height: 8),
                Text('Von: ${c.from}', style: small),
                if (c.to.isNotEmpty) Text('An: ${c.to}', style: small),
                if (c.cc.isNotEmpty) Text('Kopie: ${c.cc}', style: small),
                Text('${_date(h.date)}${c.fromCache ? ' · aus dem Zwischenspeicher' : ''}', style: small),
                if (c.attachments.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 6,
                    runSpacing: 4,
                    children: [
                      for (final a in c.attachments)
                        ActionChip(
                          avatar: const Icon(Icons.attach_file, size: 16),
                          label: Text('${a.name} ${_size(a.size)}'.trim()),
                          onPressed: () => _attachment(a),
                        ),
                    ],
                  ),
                ],
                if (_showHtml && clean != null && clean.blockedRemote && !_allowRemote) ...[
                  const SizedBox(height: 8),
                  Card(
                    child: ListTile(
                      dense: true,
                      leading: const Icon(Icons.image_not_supported_outlined),
                      title: const Text('Externe Bilder wurden nicht geladen (Schutz vor Zählpixeln).'),
                      trailing: TextButton(
                        key: const Key('mail-load-images'),
                        onPressed: () {
                          setState(() {
                            _allowRemote = true;
                            // Übersetzung wurde ohne Bilder erzeugt: verwerfen, neu übersetzen.
                            if (_trHtml != null) {
                              _trHtml = null;
                              _showTranslated = false;
                            }
                          });
                        },
                        child: const Text('Laden'),
                      ),
                    ),
                  ),
                ],
                const Divider(height: 24),
                if (_translating) const LinearProgressIndicator(),
                if (_showTranslated && _haveTranslation) ...[
                  Text('Übersetzt mit ${Translator.providerLabel}', style: small),
                  const SizedBox(height: 6),
                  if (_htmlMode)
                    HtmlWidget(
                      _trHtml!,
                      onTapUrl: _onLink,
                      textStyle: Theme.of(context).textTheme.bodyMedium,
                      onErrorBuilder: (_, _, e) => _renderError(e),
                    )
                  else
                    Text(_trText!),
                ] else if (_showHtml && clean != null)
                  HtmlWidget(
                    clean.html,
                    key: ValueKey('html-$_allowRemote'),
                    onTapUrl: _onLink,
                    textStyle: Theme.of(context).textTheme.bodyMedium,
                    onErrorBuilder: (_, _, e) => _renderError(e),
                  )
                else
                  Text(c.text.isEmpty ? '(Kein Text)' : c.text),
              ],
            ),
            ),
    );
  }
}

/// Zeigt den HTML-Quelltext einer Mail zum Lesen, Kopieren und Teilen.
/// Der Quelltext enthält den Mailinhalt, aber nicht Absender, Empfänger oder Betreff.
class MailSourcePage extends StatelessWidget {
  const MailSourcePage({super.key, required this.html});

  final String html;

  Future<void> _share(BuildContext context) async {
    final dir = await getTemporaryDirectory();
    final f = File('${dir.path}/mail-quelltext-${DateTime.now().millisecondsSinceEpoch}.html');
    await f.writeAsString(html);
    await shareOrMail(context, ShareParams(files: [XFile(f.path, mimeType: 'text/html')]));
  }

  @override
  Widget build(BuildContext context) {
    // In Blöcken anzeigen: Ein einziger Text mit 100 KB wäre träge.
    final lines = html.split('\n');
    const block = 120;
    final chunks = [for (var i = 0; i < lines.length; i += block) lines.skip(i).take(block).join('\n')];
    return Scaffold(
      appBar: AppBar(
        title: const Text('HTML-Quelltext'),
        actions: [
          IconButton(
            key: const Key('mail-source-copy'),
            tooltip: 'Alles kopieren',
            icon: const Icon(Icons.copy),
            onPressed: () async {
              final messenger = ScaffoldMessenger.of(context);
              await Clipboard.setData(ClipboardData(text: html));
              messenger.showSnackBar(const SnackBar(content: Text('Quelltext kopiert.')));
            },
          ),
          IconButton(key: const Key('mail-source-share'), tooltip: 'Als Datei teilen', icon: const Icon(Icons.ios_share), onPressed: () => _share(context)),
        ],
      ),
      body: Scrollbar(
        child: ListView.builder(
          padding: const EdgeInsets.all(12),
          itemCount: chunks.length,
          itemBuilder: (_, i) => SelectableText(contextMenuBuilder: federContextMenu, chunks[i], style: const TextStyle(fontFamily: 'monospace', fontSize: 12)),
        ),
      ),
    );
  }
}
