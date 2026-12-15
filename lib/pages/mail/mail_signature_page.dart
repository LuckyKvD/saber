import 'package:saber/components/theming/feder_context_menu.dart';
import 'dart:convert';

import 'package:flutter_quill/flutter_quill.dart';
import 'package:flutter_widget_from_html_core/flutter_widget_from_html_core.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/data/mail/mail_account.dart';
import 'package:saber/data/mail/mail_compose.dart';
import 'package:saber/data/mail/mail_db.dart';
import 'package:saber/data/mail/mail_html.dart';
import 'package:saber/pages/mail/mail_image.dart';

/// HTML-Signatur eines Kontos: gestalten (Editor + Bild/Logo) oder HTML-Quelltext
/// einfügen (z. B. aus einem anderen Mailprogramm). Liegt verschlüsselt in der Mail-Datenbank.
class MailSignaturePage extends StatefulWidget {
  const MailSignaturePage({super.key, required this.account, required this.db});

  final MailAccount account;
  final MailDb db;

  @override
  State<MailSignaturePage> createState() => _MailSignaturePageState();
}

class _MailSignaturePageState extends State<MailSignaturePage> with SingleTickerProviderStateMixin {
  late final Map<String, dynamic> _src = _loadSrc();
  late final _tabs = TabController(length: 2, vsync: this, initialIndex: _src['mode'] == 'html' ? 1 : 0);
  late final QuillController _quill = _src['delta'] is String
      ? QuillController(document: Document.fromJson(jsonDecode(_src['delta'] as String) as List), selection: const TextSelection.collapsed(offset: 0))
      : QuillController.basic();
  final _focus = FocusNode();
  final _editorScroll = ScrollController();
  late final _raw = TextEditingController(text: _src['raw'] as String? ?? widget.db.signature(widget.account.id));
  late String? _logo = _src['logo'] as String?;
  late String _logoPos = _src['logoPos'] as String? ?? 'below';
  late double _logoWidth = (_src['logoWidth'] as num?)?.toDouble() ?? 120;

  Map<String, dynamic> _loadSrc() {
    try {
      final s = widget.db.getValue('sigsrc:${widget.account.id}');
      if (s != null) return jsonDecode(s) as Map<String, dynamic>;
    } catch (_) {}
    return {};
  }

  @override
  void initState() {
    super.initState();
    _quill.addListener(() => setState(() {}));
    _raw.addListener(() => setState(() {}));
    _tabs.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _focus.dispose();
    _editorScroll.dispose();
    _quill.dispose();
    _raw.dispose();
    _tabs.dispose();
    super.dispose();
  }

  String get _html {
    if (_tabs.index == 1) return sanitizeMailHtml(_raw.text, allowRemote: true).html;
    final text = _quill.document.toPlainText().trim().isEmpty ? '' : deltaToHtml(_quill.document.toDelta().toJson());
    final logo = _logo;
    if (logo == null) return text;
    final img = '<img src="$logo" width="${_logoWidth.round()}" style="max-width:100%">';
    return switch (_logoPos) {
      'above' => '<div>$img</div>$text',
      'right' => '<table cellpadding="0" cellspacing="0"><tr><td valign="top" style="padding-right:12px">$text</td><td valign="top">$img</td></tr></table>',
      _ => '$text<div>$img</div>',
    };
  }

  Future<void> _pickLogo() async {
    final r = await pickAndEditMailImage(context, maxBytes: 300 * 1024, defaultWidth: 400);
    if (r == null || !mounted) return;
    setState(() {
      _logo = 'data:${r.mime};base64,${base64.encode(r.bytes)}';
      _logoWidth = (r.width < 400 ? r.width : 400) / 2;
    });
  }

  void _save() {
    final id = widget.account.id;
    widget.db.setSignature(id, _html);
    widget.db.setValue(
      'sigsrc:$id',
      jsonEncode({
        'mode': _tabs.index == 1 ? 'html' : 'editor',
        'delta': jsonEncode(_quill.document.toDelta().toJson()),
        'raw': _raw.text,
        'logo': _logo,
        'logoPos': _logoPos,
        'logoWidth': _logoWidth,
      }),
    );
    Navigator.pop(context, true);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text('Signatur: ${widget.account.label}'),
        bottom: TabBar(controller: _tabs, tabs: const [Tab(text: 'Gestalten'), Tab(text: 'HTML-Quelltext')]),
        actions: [IconButton(key: const Key('signature-save'), tooltip: 'Speichern', icon: const Icon(Icons.check), onPressed: _save)],
      ),
      body: ListView(
        padding: const EdgeInsets.all(12),
        children: [
          if (_tabs.index == 0) ...[
            QuillSimpleToolbar(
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
                showHeaderStyle: false,
                showListCheck: false,
                showCodeBlock: false,
                showInlineCode: false,
                showSearchButton: false,
                showSubscript: false,
                showSuperscript: false,
                showSmallButton: false,
                showDirection: false,
                showIndent: false,
                showBackgroundColorButton: false,
              ),
            ),
            Container(
              constraints: const BoxConstraints(minHeight: 140),
              decoration: BoxDecoration(border: Border.all(color: Theme.of(context).dividerColor), borderRadius: BorderRadius.circular(6)),
              padding: const EdgeInsets.all(8),
              child: QuillEditor(controller: _quill, focusNode: _focus, scrollController: _editorScroll, config: const QuillEditorConfig(contextMenuBuilder: federQuillMenu, placeholder: 'Name, Anschrift, Telefon …', minHeight: 120, padding: EdgeInsets.zero, scrollable: false, autoFocus: false, expands: false)),
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                OutlinedButton.icon(onPressed: _pickLogo, icon: const Icon(Icons.image_outlined), label: Text(_logo == null ? 'Bild/Logo hinzufügen' : 'Bild ersetzen')),
                if (_logo != null) IconButton(tooltip: 'Bild entfernen', icon: const Icon(Icons.delete_outline), onPressed: () => setState(() => _logo = null)),
              ],
            ),
            if (_logo != null) ...[
              SegmentedButton<String>(
                segments: const [
                  ButtonSegment(value: 'above', label: Text('Oben')),
                  ButtonSegment(value: 'below', label: Text('Unten')),
                  ButtonSegment(value: 'right', label: Text('Rechts')),
                ],
                selected: {_logoPos},
                onSelectionChanged: (v) => setState(() => _logoPos = v.first),
              ),
              Row(
                children: [
                  const Text('Breite'),
                  Expanded(child: Slider(min: 40, max: 400, value: _logoWidth.clamp(40, 400), onChanged: (v) => setState(() => _logoWidth = v))),
                  Text('${_logoWidth.round()} px'),
                ],
              ),
            ],
          ] else ...[
            const Text('HTML der Signatur einfügen, z. B. aus einem anderen Mailprogramm. Skripte und Formulare werden entfernt.'),
            const SizedBox(height: 8),
            TextField(contextMenuBuilder: federContextMenu, 
              key: const Key('signature-raw'),
              controller: _raw,
              maxLines: 12,
              minLines: 6,
              style: const TextStyle(fontFamily: 'monospace', fontSize: 12),
              decoration: const InputDecoration(border: OutlineInputBorder(), hintText: '<div>…</div>'),
            ),
          ],
          const Divider(height: 32),
          Text('Vorschau', style: Theme.of(context).textTheme.titleSmall),
          const SizedBox(height: 8),
          Container(
            padding: const EdgeInsets.all(12),
            color: Colors.white,
            child: DefaultTextStyle(style: const TextStyle(color: Colors.black), child: HtmlWidget(_html.isEmpty ? '<i>(leer)</i>' : _html)),
          ),
        ],
      ),
    );
  }
}
