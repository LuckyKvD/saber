import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter_widget_from_html_core/flutter_widget_from_html_core.dart';
import 'package:material_ui/material_ui.dart';
import 'package:open_file/open_file.dart';
import 'package:path_provider/path_provider.dart';
import 'package:saber/data/mail/mail_db.dart';
import 'package:saber/data/mail/mail_html.dart';
import 'package:saber/data/mail/mail_sync.dart';
import 'package:share_plus/share_plus.dart';
import 'package:url_launcher/url_launcher.dart';

/// Mail lesen: HTML bereinigt und ohne JavaScript, externe Bilder erst nach Freigabe,
/// Links mit Zielanzeige, Anhänge öffnen, teilen oder speichern.
class MailReadPage extends StatefulWidget {
  const MailReadPage({super.key, required this.sync, required this.header});

  final MailSync sync;
  final MailHeader header;

  @override
  State<MailReadPage> createState() => _MailReadPageState();
}

class _MailReadPageState extends State<MailReadPage> {
  MailContent? _content;
  String? _error;
  var _showHtml = true;
  var _allowRemote = false;
  final _tempFiles = <File>[];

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
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Link öffnen?'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Ziel: ${uri.host}', style: const TextStyle(fontWeight: FontWeight.bold)),
            const SizedBox(height: 6),
            SelectableText(url, style: Theme.of(ctx).textTheme.bodySmall),
            if (uri.scheme == 'http') ...[
              const SizedBox(height: 6),
              const Text('Achtung: unverschlüsselte Verbindung (http).'),
            ],
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Abbrechen')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Im Browser öffnen')),
        ],
      ),
    );
    if (ok == true) await launchUrl(uri, mode: LaunchMode.externalApplication);
    return true;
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

  Future<void> _attachment(MailAttachment a) async {
    final choice = await showModalBottomSheet<String>(
      context: context,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(title: Text(a.name), subtitle: Text('${a.mime} ${_size(a.size)}')),
            ListTile(leading: const Icon(Icons.open_in_new), title: const Text('Öffnen'), onTap: () => Navigator.pop(ctx, 'open')),
            ListTile(leading: const Icon(Icons.save_alt), title: const Text('Speichern unter …'), onTap: () => Navigator.pop(ctx, 'save')),
            ListTile(leading: const Icon(Icons.share), title: const Text('Teilen'), onTap: () => Navigator.pop(ctx, 'share')),
          ],
        ),
      ),
    );
    if (choice == null) return;
    try {
      switch (choice) {
        case 'open':
          final f = await _tempFile(a);
          if (f == null) return;
          final r = await OpenFile.open(f.path, type: a.mime);
          if (r.type != ResultType.done && mounted) {
            ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Keine App zum Öffnen gefunden (${r.message}).')));
          }
        case 'save':
          final bytes = _content?.attachmentBytes(a);
          if (bytes == null) return;
          final path = await FilePicker.saveFile(fileName: a.name, bytes: bytes);
          if (path != null && mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Gespeichert.')));
        case 'share':
          final f = await _tempFile(a);
          if (f == null) return;
          await SharePlus.instance.share(ShareParams(files: [XFile(f.path, mimeType: a.mime)]));
      }
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Fehlgeschlagen: $e')));
    }
  }

  @override
  Widget build(BuildContext context) {
    final h = widget.header;
    final c = _content;
    final small = Theme.of(context).textTheme.bodySmall;
    final hasHtml = c?.html != null;
    final clean = c != null && hasHtml ? sanitizeMailHtml(c.html!, allowRemote: _allowRemote, cidImages: c.cidImages) : null;
    return Scaffold(
      appBar: AppBar(
        title: Text(h.subject.isEmpty ? '(kein Betreff)' : h.subject, maxLines: 1, overflow: TextOverflow.ellipsis),
        actions: [
          if (hasHtml)
            IconButton(
              key: const Key('mail-toggle-html'),
              tooltip: _showHtml ? 'Als Text zeigen' : 'Formatiert zeigen',
              icon: Icon(_showHtml ? Icons.notes : Icons.web),
              onPressed: () => setState(() => _showHtml = !_showHtml),
            ),
        ],
      ),
      body: _error != null
          ? Center(child: Padding(padding: const EdgeInsets.all(24), child: Text(_error!, textAlign: TextAlign.center)))
          : c == null
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              key: const Key('mail-read'),
              padding: const EdgeInsets.all(16),
              children: [
                SelectableText(h.subject.isEmpty ? '(kein Betreff)' : h.subject, style: Theme.of(context).textTheme.titleMedium),
                const SizedBox(height: 8),
                SelectableText('Von: ${c.from}', style: small),
                if (c.to.isNotEmpty) SelectableText('An: ${c.to}', style: small),
                if (c.cc.isNotEmpty) SelectableText('Kopie: ${c.cc}', style: small),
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
                        onPressed: () => setState(() => _allowRemote = true),
                        child: const Text('Laden'),
                      ),
                    ),
                  ),
                ],
                const Divider(height: 24),
                if (_showHtml && clean != null)
                  HtmlWidget(
                    clean.html,
                    key: ValueKey('html-$_allowRemote'),
                    onTapUrl: _onLink,
                    textStyle: Theme.of(context).textTheme.bodyMedium,
                    onErrorBuilder: (_, _, _) => SelectableText(c.text),
                  )
                else
                  SelectableText(c.text.isEmpty ? '(Kein Text)' : c.text),
              ],
            ),
    );
  }
}
