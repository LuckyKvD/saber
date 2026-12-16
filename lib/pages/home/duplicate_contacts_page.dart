import 'package:material_ui/material_ui.dart';
import 'package:saber/components/scroll_actions.dart';
import 'package:saber/components/tasks/contact_actions.dart';
import 'package:saber/components/tasks/contact_avatar.dart';
import 'package:saber/data/tasks/contact_duplicates.dart';
import 'package:saber/data/tasks/dav_contacts.dart';
import 'package:saber/pages/home/contact_cleanup_page.dart';

/// Doppelte Kontakte: Gruppen gleichen Namens. Mehrere Gruppen ankreuzen, dann wird Gruppe für Gruppe
/// gefragt, welcher Kontakt bleibt. [reload] lädt die Kontakte frisch aus Nextcloud.
class DuplicateContactsPage extends StatefulWidget {
  const DuplicateContactsPage({super.key, required this.initial, required this.reload});

  final List<DavContact> initial;
  final Future<List<DavContact>> Function() reload;

  @override
  State<DuplicateContactsPage> createState() => _DuplicateContactsPageState();
}

/// Ergebnis der Abfrage zu einer Gruppe.
enum _Step { merge, mergeRest, skip, stop }

class _DuplicateContactsPageState extends State<DuplicateContactsPage> {
  late List<DupGroup> _groups = ContactDuplicates.find(widget.initial);
  final _selected = <String>{}; // Name-Schlüssel (erster Kontakt der Gruppe)
  var _busy = false;

  String _id(DupGroup g) => g.contacts.map((c) => c.uid).join('|');

  Future<void> _refresh() async {
    setState(() => _busy = true);
    try {
      final all = await widget.reload();
      if (mounted) {
        _groups = ContactDuplicates.find(all);
        final ids = _groups.map(_id).toSet();
        _selected.removeWhere((s) => !ids.contains(s));
      }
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

  void _selectWhere(bool Function(DupGroup) test) => setState(() {
    _selected
      ..clear()
      ..addAll(_groups.where(test).map(_id));
  });

  /// Fragt für Gruppe [index] von [total], wer bleibt. Liefert Schritt, Haupteintrag und ob Nummern übernommen werden.
  Future<(_Step, DavContact, bool)> _ask(DupGroup g, int index, int total) async {
    var keep = ContactDuplicates.suggestKeeper(g.contacts);
    var takePhones = true;
    final res = await showDialog<(_Step, DavContact, bool)>(useRootNavigator: false, 
      context: context,
      barrierDismissible: false,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, set) {
          final others = [for (final c in g.contacts) if (c.uid != keep.uid) c];
          final extra = ContactDuplicates.extraPhones(keep, others);
          return AlertDialog(
            title: Text('Gruppe $index von $total'),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text('Dieser Kontakt bleibt:'),
                  for (final c in g.contacts)
                    RadioListTile<String>(
                      key: Key('merge-keep-${c.uid}'),
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      secondary: ContactAvatar(c, radius: 16),
                      title: Text(c.name),
                      subtitle: Text(_info(c)),
                      value: c.uid,
                      groupValue: keep.uid,
                      onChanged: (_) => set(() => keep = c),
                    ),
                  if (extra.isNotEmpty)
                    CheckboxListTile(
                      key: const Key('merge-take-phones'),
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      controlAffinity: ListTileControlAffinity.leading,
                      title: Text('Abweichende Nummern übernehmen: ${extra.map((p) => p.number).join(', ')}'),
                      value: takePhones,
                      onChanged: (v) => set(() => takePhones = v ?? true),
                    ),
                  const SizedBox(height: 6),
                  Text(
                    '${others.map((c) => '„${c.name}“ (${_info(c).isEmpty ? 'leer' : _info(c)})').join(', ')} ${others.length == 1 ? 'wird' : 'werden'} danach gelöscht, ohne Rückgängig. '
                    'Fehlen beim Haupteintrag E-Mail oder Foto, kommen sie von den anderen. Notizen und Adressen der anderen gehen verloren.',
                    style: Theme.of(ctx).textTheme.bodySmall,
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(key: const Key('merge-stop'), onPressed: () => Navigator.pop(ctx, (_Step.stop, keep, takePhones)), child: const Text('Abbrechen')),
              TextButton(key: const Key('merge-skip'), onPressed: () => Navigator.pop(ctx, (_Step.skip, keep, takePhones)), child: const Text('Überspringen')),
              if (index < total)
                TextButton(key: const Key('merge-rest'), onPressed: () => Navigator.pop(ctx, (_Step.mergeRest, keep, takePhones)), child: const Text('Rest automatisch')),
              FilledButton(key: const Key('merge-confirm'), onPressed: () => Navigator.pop(ctx, (_Step.merge, keep, takePhones)), child: const Text('Zusammenführen')),
            ],
          );
        },
      ),
    );
    return res ?? (_Step.stop, keep, takePhones);
  }

  Future<void> _mergeSelected() async {
    final todo = [for (final g in _groups) if (_selected.contains(_id(g))) g];
    if (todo.isEmpty) return;
    var auto = false;
    var done = 0;
    var failed = 0;
    for (var i = 0; i < todo.length; i++) {
      if (!mounted) return;
      final g = todo[i];
      var keep = ContactDuplicates.suggestKeeper(g.contacts);
      var takePhones = true;
      if (!auto) {
        final (step, k, t) = await _ask(g, i + 1, todo.length);
        if (step == _Step.stop) break;
        if (step == _Step.skip) continue;
        if (step == _Step.mergeRest) auto = true;
        keep = k;
        takePhones = t;
      }
      setState(() => _busy = true);
      try {
        await mergeContacts(keep, [for (final c in g.contacts) if (c.uid != keep.uid) c], takePhones: takePhones);
        done++;
      } on Object catch (e) {
        failed++;
        _snack('„${g.contacts.first.name}“ fehlgeschlagen: $e');
        break;
      }
    }
    if (mounted) _snack('$done Gruppe${done == 1 ? '' : 'n'} zusammengeführt${failed > 0 ? ', Fehler bei einer' : ''}.');
    await _refresh();
  }

  static String _info(DavContact c) => [
    if (c.phones.isNotEmpty) c.phones.map((p) => p.number).join(', '),
    if (c.emails.isNotEmpty) c.emails.join(', '),
  ].join(' · ');

  @override
  Widget build(BuildContext context) {
    final identicalCount = _groups.where((g) => g.identical).length;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Doppelte Kontakte'),
        actions: [ScrollActions(children: [
          PopupMenuButton<String>(
            key: const Key('dup-select-menu'),
            icon: const Icon(Icons.checklist),
            tooltip: 'Auswählen',
            onSelected: (v) => switch (v) {
              'all' => _selectWhere((_) => true),
              'identical' => _selectWhere((g) => g.identical),
              'phones' => _selectWhere((g) => g.emailsSame && !g.phonesSame),
              _ => setState(_selected.clear),
            },
            itemBuilder: (_) => [
              const PopupMenuItem(value: 'all', child: Text('Alle auswählen')),
              PopupMenuItem(value: 'identical', child: Text('Nur komplett identische ($identicalCount)')),
              const PopupMenuItem(value: 'phones', child: Text('Nur Nummern weichen ab')),
              const PopupMenuItem(value: 'none', child: Text('Auswahl aufheben')),
            ],
          ),
          IconButton(
            key: const Key('dup-cleanup'),
            tooltip: 'Doppelte Nummern/E-Mails im Kontakt bereinigen',
            icon: const Icon(Icons.cleaning_services_outlined),
            onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => ContactCleanupPage(initial: widget.initial, reload: widget.reload))),
          ),
          IconButton(key: const Key('dup-refresh'), tooltip: 'Neu suchen', icon: const Icon(Icons.refresh), onPressed: _busy ? null : _refresh),
        ])],
        bottom: _busy ? const PreferredSize(preferredSize: Size.fromHeight(3), child: LinearProgressIndicator()) : null,
      ),
      bottomNavigationBar: _selected.isEmpty
          ? null
          : SafeArea(
              child: Padding(
                padding: const EdgeInsets.all(8),
                child: FilledButton.icon(
                  key: const Key('dup-merge-selected'),
                  icon: const Icon(Icons.merge_type),
                  label: Text('${_selected.length} Gruppe${_selected.length == 1 ? '' : 'n'} zusammenführen …'),
                  onPressed: _busy ? null : _mergeSelected,
                ),
              ),
            ),
      body: _groups.isEmpty
          ? const Center(child: Padding(padding: EdgeInsets.all(24), child: Text('Keine doppelten Kontakte gefunden (gleicher Name).', textAlign: TextAlign.center)))
          : ListView(
              padding: const EdgeInsets.all(12),
              children: [
                Text(
                  '${_groups.length} Gruppe${_groups.length == 1 ? '' : 'n'} mit gleichem Namen. Nur der Name entscheidet, '
                  'Nummern und E-Mails werden nur verglichen. Kreuze Gruppen an und führe sie nacheinander zusammen.',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
                for (var i = 0; i < _groups.length; i++) _groupCard(i, _groups[i]),
              ],
            ),
    );
  }

  Widget _groupCard(int i, DupGroup g) {
    final id = _id(g);
    final on = _selected.contains(id);
    return Card(
      key: Key('dup-group-$i'),
      margin: const EdgeInsets.only(top: 8),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(4, 4, 4, 4),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            CheckboxListTile(
              key: Key('dup-check-$i'),
              dense: true,
              controlAffinity: ListTileControlAffinity.leading,
              value: on,
              onChanged: (v) => setState(() => v == true ? _selected.add(id) : _selected.remove(id)),
              title: Wrap(
                spacing: 6,
                runSpacing: 2,
                children: [
                  _chip(g.identical ? 'Komplett identisch' : (g.phonesSame ? 'Nummern gleich' : 'Nummern abweichend'), warn: !g.phonesSame),
                  if (!g.identical && g.phonesSame) _chip('E-Mails abweichend', warn: true),
                  if (!g.identical && !g.phonesSame && !g.emailsSame) _chip('E-Mails abweichend', warn: true),
                ],
              ),
            ),
            for (final c in g.contacts)
              ListTile(
                dense: true,
                leading: ContactAvatar(c),
                title: Text(c.name, maxLines: 1, overflow: TextOverflow.ellipsis),
                subtitle: Text(_info(c).isEmpty ? 'Keine Nummer, keine E-Mail' : _info(c), maxLines: 2, overflow: TextOverflow.ellipsis),
                trailing: ContactMenuButton(onSelected: (a) => a == ContactAction.edit ? _edit(c) : _delete(c)),
              ),
          ],
        ),
      ),
    );
  }

  Widget _chip(String t, {bool warn = false}) => Chip(
    label: Text(t, style: const TextStyle(fontSize: 12)),
    visualDensity: VisualDensity.compact,
    backgroundColor: warn ? Theme.of(context).colorScheme.tertiaryContainer : null,
  );
}
