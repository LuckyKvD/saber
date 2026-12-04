import 'package:material_ui/material_ui.dart';
import 'package:saber/components/tasks/contact_actions.dart';
import 'package:saber/data/tasks/contact_duplicates.dart';
import 'package:saber/data/tasks/dav_contacts.dart';

/// Doppelte Kontakte: Gruppen nach Name, E-Mail und Telefonnummer; je Kontakt bearbeiten oder
/// löschen, je Gruppe zusammenführen. [reload] lädt die Kontakte frisch aus Nextcloud.
class DuplicateContactsPage extends StatefulWidget {
  const DuplicateContactsPage({super.key, required this.initial, required this.reload});

  final List<DavContact> initial;
  final Future<List<DavContact>> Function() reload;

  @override
  State<DuplicateContactsPage> createState() => _DuplicateContactsPageState();
}

class _DuplicateContactsPageState extends State<DuplicateContactsPage> {
  late List<DupGroup> _groups = ContactDuplicates.find(widget.initial);
  var _busy = false;

  Future<void> _refresh() async {
    setState(() => _busy = true);
    try {
      final all = await widget.reload();
      if (mounted) _groups = ContactDuplicates.find(all);
    } on Object catch (e) {
      _snack('Kontakte nicht ladbar: $e');
    }
    if (mounted) setState(() => _busy = false);
  }

  void _snack(String t) => ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(content: Text(t)));

  Future<void> _edit(DavContact c) async {
    if (await editContact(context, c) != null) await _refresh();
  }

  Future<void> _delete(DavContact c) async {
    if (await deleteContact(context, c)) await _refresh();
  }

  Future<void> _merge(DupGroup g) async {
    var keep = ContactDuplicates.suggestKeeper(g.contacts);
    final ok = await showDialog<DavContact>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, set) {
          final others = [for (final c in g.contacts) if (c.uid != keep.uid) c];
          final extra = ContactDuplicates.extraPhones(keep, others);
          return AlertDialog(
            title: const Text('Zusammenführen'),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text('Dieser Kontakt bleibt erhalten:'),
                  for (final c in g.contacts)
                    RadioListTile<String>(
                      key: Key('merge-keep-${c.uid}'),
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      title: Text(c.name),
                      subtitle: Text(_info(c)),
                      value: c.uid,
                      groupValue: keep.uid,
                      onChanged: (_) => set(() => keep = c),
                    ),
                  const SizedBox(height: 8),
                  Text(
                    '${others.map((c) => '„${c.name}“').join(', ')} ${others.length == 1 ? 'wird' : 'werden'} danach gelöscht, ohne Rückgängig. '
                    '${extra.isEmpty ? 'Es gibt keine Nummern zu übernehmen.' : 'Übernommen werden: ${extra.map((p) => p.number).join(', ')}.'} '
                    'Fehlen beim Haupteintrag E-Mail oder Foto, kommen sie von den anderen. Notizen und Adressen der anderen gehen verloren.',
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Abbrechen')),
              FilledButton(key: const Key('merge-confirm'), onPressed: () => Navigator.pop(ctx, keep), child: const Text('Zusammenführen')),
            ],
          );
        },
      ),
    );
    if (ok == null) return;
    setState(() => _busy = true);
    try {
      await mergeContacts(ok, [for (final c in g.contacts) if (c.uid != ok.uid) c]);
      _snack('Zusammengeführt in „${ok.name}“.');
    } on Object catch (e) {
      _snack('Zusammenführen fehlgeschlagen: $e');
    }
    await _refresh();
  }

  static String _info(DavContact c) => [
    if (c.phones.isNotEmpty) c.phones.map((p) => p.number).join(', '),
    if (c.emails.isNotEmpty) c.emails.join(', '),
  ].join(' · ');

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Doppelte Kontakte'),
        actions: [IconButton(key: const Key('dup-refresh'), tooltip: 'Neu suchen', icon: const Icon(Icons.refresh), onPressed: _busy ? null : _refresh)],
        bottom: _busy ? const PreferredSize(preferredSize: Size.fromHeight(3), child: LinearProgressIndicator()) : null,
      ),
      body: _groups.isEmpty
          ? const Center(child: Padding(padding: EdgeInsets.all(24), child: Text('Keine doppelten Kontakte gefunden (nach Name, E-Mail und Telefonnummer).', textAlign: TextAlign.center)))
          : ListView(
              padding: const EdgeInsets.all(12),
              children: [
                Text('${_groups.length} Gruppe${_groups.length == 1 ? '' : 'n'} gefunden. Prüfe jede Gruppe: Gleicher Name heißt nicht immer dieselbe Person.', style: Theme.of(context).textTheme.bodySmall),
                for (var i = 0; i < _groups.length; i++)
                  Card(
                    key: Key('dup-group-$i'),
                    margin: const EdgeInsets.only(top: 8),
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(8, 8, 8, 4),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 8),
                            child: Wrap(spacing: 6, children: [for (final r in _groups[i].reasons) Chip(label: Text(r.label, style: const TextStyle(fontSize: 12)), visualDensity: VisualDensity.compact)]),
                          ),
                          for (final c in _groups[i].contacts)
                            ListTile(
                              dense: true,
                              leading: CircleAvatar(
                                radius: 18,
                                backgroundColor: cs.primaryContainer,
                                foregroundColor: cs.onPrimaryContainer,
                                backgroundImage: c.photo == null ? null : MemoryImage(c.photo!),
                                child: c.photo == null ? Text(c.initials, style: const TextStyle(fontSize: 13)) : null,
                              ),
                              title: Text(c.name, maxLines: 1, overflow: TextOverflow.ellipsis),
                              subtitle: Text(_info(c).isEmpty ? 'Keine Nummer, keine E-Mail' : _info(c), maxLines: 2, overflow: TextOverflow.ellipsis),
                              trailing: ContactMenuButton(onSelected: (a) => a == ContactAction.edit ? _edit(c) : _delete(c)),
                            ),
                          Align(
                            alignment: Alignment.centerRight,
                            child: TextButton.icon(
                              key: Key('dup-merge-$i'),
                              icon: const Icon(Icons.merge_type),
                              label: const Text('Zusammenführen …'),
                              onPressed: _busy ? null : () => _merge(_groups[i]),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
    );
  }
}
