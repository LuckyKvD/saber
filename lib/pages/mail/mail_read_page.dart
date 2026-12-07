import 'package:material_ui/material_ui.dart';
import 'package:saber/data/mail/mail_db.dart';
import 'package:saber/data/mail/mail_sync.dart';

/// Mail lesen (Phase 1: als Text, keine Bilder, keine Links zum Antippen).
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

  @override
  void initState() {
    super.initState();
    _load();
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

  @override
  Widget build(BuildContext context) {
    final h = widget.header;
    final c = _content;
    final small = Theme.of(context).textTheme.bodySmall;
    return Scaffold(
      appBar: AppBar(title: Text(h.subject.isEmpty ? '(kein Betreff)' : h.subject, maxLines: 1, overflow: TextOverflow.ellipsis)),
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
                Text(_date(h.date), style: small),
                if (c.attachmentNames.isNotEmpty) ...[
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 6,
                    runSpacing: 4,
                    children: [for (final n in c.attachmentNames) Chip(avatar: const Icon(Icons.attach_file, size: 16), label: Text(n))],
                  ),
                  Text('Anhänge öffnen folgt in Phase 3.', style: small),
                ],
                if (c.isHtmlFallback) ...[
                  const SizedBox(height: 6),
                  Text('Nur als HTML gesendet, hier vereinfacht als Text. Die formatierte Ansicht folgt in Phase 3.', style: small),
                ],
                const Divider(height: 24),
                SelectableText(c.text),
              ],
            ),
    );
  }
}
