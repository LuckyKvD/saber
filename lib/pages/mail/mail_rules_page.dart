import 'package:saber/components/theming/feder_context_menu.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/data/mail/mail_account.dart';
import 'package:saber/data/mail/mail_db.dart';
import 'package:saber/data/mail/mail_rules.dart';
import 'package:saber/data/mail/mail_sync.dart';
import 'package:saber/pages/mail/mail_actions.dart';

/// Sortierregeln: neue Mails im Posteingang wandern automatisch in einen Unterordner.
class MailRulesPage extends StatefulWidget {
  const MailRulesPage({super.key, required this.db, required this.accounts});

  final MailDb db;
  final List<MailAccount> accounts;

  @override
  State<MailRulesPage> createState() => _MailRulesPageState();
}

class _MailRulesPageState extends State<MailRulesPage> {
  late List<MailRule> _rules = MailRules.load(widget.db);
  var _busy = false;

  String _accLabel(String id) => widget.accounts.where((a) => a.id == id).firstOrNull?.label ?? id;

  void _save() {
    MailRules.save(widget.db, _rules);
    setState(() {});
  }

  Future<void> _add() async {
    if (widget.accounts.isEmpty) return;
    var acc = widget.accounts.first;
    var field = RuleField.from;
    final text = TextEditingController();
    MailFolder? target;
    final ok = await showDialog<bool>(useRootNavigator: false, 
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) => AlertDialog(
          title: const Text('Neue Sortierregel'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (widget.accounts.length > 1)
                  DropdownButtonFormField<MailAccount>(
                    initialValue: acc,
                    decoration: const InputDecoration(labelText: 'Postfach'),
                    items: [for (final a in widget.accounts) DropdownMenuItem(value: a, child: Text(a.label))],
                    onChanged: (v) => setD(() {
                      acc = v ?? acc;
                      target = null;
                    }),
                  ),
                DropdownButtonFormField<RuleField>(
                  key: const Key('mail-rule-field'),
                  initialValue: field,
                  decoration: const InputDecoration(labelText: 'Wenn …'),
                  items: [for (final f in RuleField.values) DropdownMenuItem(value: f, child: Text('${f.label} enthält'))],
                  onChanged: (v) => setD(() => field = v ?? field),
                ),
                TextField(contextMenuBuilder: federContextMenu, key: const Key('mail-rule-text'), controller: text, decoration: const InputDecoration(labelText: 'Text (z. B. Adresse oder Stichwort)'), onChanged: (_) => setD(() {})),
                const SizedBox(height: 12),
                OutlinedButton.icon(
                  key: const Key('mail-rule-target'),
                  icon: const Icon(Icons.folder_outlined),
                  label: Text(target == null ? 'Zielordner wählen …' : 'Ziel: ${target!.path}'),
                  onPressed: () async {
                    final t = await pickMailFolder(ctx, widget.db.folders(acc.id).where((f) => f.flags != 'inbox').toList(), title: 'In diesen Ordner sortieren');
                    if (t != null) setD(() => target = t);
                  },
                ),
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Abbrechen')),
            FilledButton(key: const Key('mail-rule-save'), onPressed: text.text.trim().isEmpty || target == null ? null : () => Navigator.pop(ctx, true), child: const Text('Speichern')),
          ],
        ),
      ),
    );
    if (ok != true || target == null) return;
    _rules = [
      ..._rules,
      MailRule(id: DateTime.now().microsecondsSinceEpoch.toString(), acc: acc.id, field: field, text: text.text.trim(), targetPath: target!.path),
    ];
    _save();
  }

  /// Regeln einmal auf den aktuellen Posteingang anwenden (auch auf Bestand).
  Future<void> _applyNow() async {
    setState(() => _busy = true);
    var moved = 0;
    String? err;
    try {
      for (final a in widget.accounts) {
        final inbox = widget.db.folders(a.id).where((f) => f.flags == 'inbox').firstOrNull;
        if (inbox == null) continue;
        final list = widget.db.headers(a.id, inbox.path, limit: 2000);
        moved += await MailRules.applyTo(MailSync(a, widget.db), list);
      }
    } catch (e) {
      err = '$e';
    }
    if (!mounted) return;
    setState(() => _busy = false);
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(err != null ? 'Fehlgeschlagen: $err' : (moved == 0 ? 'Keine Mail im Posteingang passt auf eine Regel.' : '$moved Mails sortiert.'))));
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Sortierregeln'),
        actions: [
          IconButton(
            key: const Key('mail-rules-apply'),
            tooltip: 'Jetzt auf den Posteingang anwenden',
            icon: _busy ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2)) : const Icon(Icons.play_arrow),
            onPressed: _busy || _rules.isEmpty ? null : _applyNow,
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(key: const Key('mail-rules-add'), onPressed: _add, icon: const Icon(Icons.add), label: const Text('Regel')),
      body: _rules.isEmpty
          ? const Center(child: Padding(padding: EdgeInsets.all(24), child: Text('Noch keine Regel. Neue Mails im Posteingang, die auf eine Regel passen, werden beim Abruf automatisch in den Zielordner verschoben. Es gilt die erste passende Regel.', textAlign: TextAlign.center)))
          : ReorderableListView(
              padding: const EdgeInsets.only(bottom: 88),
              onReorder: (a, b) {
                if (b > a) b--;
                final r = _rules.removeAt(a);
                _rules.insert(b, r);
                _save();
              },
              children: [
                for (final r in _rules)
                  ListTile(
                    key: ValueKey(r.id),
                    title: Text('${r.field.label} enthält „${r.text}“'),
                    subtitle: Text('→ ${r.targetPath}${widget.accounts.length > 1 ? ' (${_accLabel(r.acc)})' : ''}'),
                    trailing: IconButton(
                      tooltip: 'Regel löschen',
                      icon: const Icon(Icons.delete_outline),
                      onPressed: () {
                        _rules = _rules.where((x) => x.id != r.id).toList();
                        _save();
                      },
                    ),
                  ),
              ],
            ),
    );
  }
}
