import 'package:material_ui/material_ui.dart';
import 'package:saber/components/tasks/contact_avatar.dart';
import 'package:saber/data/tasks/contact_duplicates.dart';
import 'package:saber/data/tasks/dav_contacts.dart';
import 'package:saber/data/tasks/nextcloud_dav.dart';

/// Bereinigt Kontakte, in denen dieselbe Nummer oder E-Mail mehrfach steht. Nur diese Zeilen werden
/// entfernt, alles andere der vCard bleibt unverändert.
class ContactCleanupPage extends StatefulWidget {
  const ContactCleanupPage({super.key, required this.initial, required this.reload});

  final List<DavContact> initial;
  final Future<List<DavContact>> Function() reload;

  @override
  State<ContactCleanupPage> createState() => _ContactCleanupPageState();
}

class _ContactCleanupPageState extends State<ContactCleanupPage> {
  late List<DavContact> _hits = _scan(widget.initial);
  late final Set<String> _selected = {for (final c in _hits) c.uid};
  var _busy = false;

  static List<DavContact> _scan(List<DavContact> all) {
    final l = all.where((c) {
      final r = ContactDuplicates.repeatsIn(c);
      return r.phones > 0 || r.emails > 0;
    }).toList();
    l.sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    return l;
  }

  void _snack(String t) => ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(content: Text(t)));

  Future<void> _rescan() async {
    setState(() => _busy = true);
    try {
      final all = await widget.reload();
      if (mounted) {
        _hits = _scan(all);
        _selected.removeWhere((u) => !_hits.any((c) => c.uid == u));
      }
    } on Object catch (e) {
      _snack('Kontakte nicht ladbar: $e');
    }
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _apply() async {
    final todo = [for (final c in _hits) if (_selected.contains(c.uid)) c];
    if (todo.isEmpty) return;
    setState(() => _busy = true);
    var phones = 0, emails = 0, changed = 0;
    String? error;
    for (final c in todo) {
      try {
        var p = 0, m = 0;
        final wrote = await NextcloudDav.transformContactCard(c, (t) {
          final r = ContactDuplicates.dedupCard(t);
          p = r.phones;
          m = r.emails;
          return r.text;
        });
        if (wrote) {
          changed++;
          phones += p;
          emails += m;
        }
      } on Object catch (e) {
        error = '„${c.name}“: $e';
        break;
      }
    }
    if (mounted) {
      _snack(error ?? '$changed Kontakt${changed == 1 ? '' : 'e'} bereinigt: $phones doppelte Nummer${phones == 1 ? '' : 'n'}, $emails doppelte E-Mail${emails == 1 ? '' : 's'} entfernt.');
    }
    await _rescan();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Kontakte bereinigen'),
        actions: [
          IconButton(
            key: const Key('cleanup-all'),
            tooltip: 'Alle an/aus',
            icon: const Icon(Icons.select_all),
            onPressed: () => setState(() {
              if (_selected.length == _hits.length) {
                _selected.clear();
              } else {
                _selected.addAll(_hits.map((c) => c.uid));
              }
            }),
          ),
          IconButton(key: const Key('cleanup-refresh'), tooltip: 'Neu suchen', icon: const Icon(Icons.refresh), onPressed: _busy ? null : _rescan),
        ],
        bottom: _busy ? const PreferredSize(preferredSize: Size.fromHeight(3), child: LinearProgressIndicator()) : null,
      ),
      bottomNavigationBar: _selected.isEmpty
          ? null
          : SafeArea(
              child: Padding(
                padding: const EdgeInsets.all(8),
                child: FilledButton.icon(
                  key: const Key('cleanup-apply'),
                  icon: const Icon(Icons.cleaning_services),
                  label: Text('${_selected.length} Kontakt${_selected.length == 1 ? '' : 'e'} bereinigen'),
                  onPressed: _busy ? null : _apply,
                ),
              ),
            ),
      body: _hits.isEmpty
          ? const Center(child: Padding(padding: EdgeInsets.all(24), child: Text('Keine Kontakte mit doppelten Nummern oder E-Mails gefunden.', textAlign: TextAlign.center)))
          : ListView(
              children: [
                Padding(
                  padding: const EdgeInsets.all(12),
                  child: Text(
                    '${_hits.length} Kontakt${_hits.length == 1 ? '' : 'e'} mit mehrfach vorhandenen Nummern oder E-Mails. '
                    'Nummern gelten als gleich, wenn nur Leerzeichen, Striche oder +49/0 abweichen. Von gleichen Nummern bleibt die mit der genaueren Art (Mobil, Arbeit, Privat).',
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ),
                for (var i = 0; i < _hits.length; i++)
                  CheckboxListTile(
                    key: Key('cleanup-item-$i'),
                    dense: true,
                    value: _selected.contains(_hits[i].uid),
                    onChanged: (v) => setState(() => v == true ? _selected.add(_hits[i].uid) : _selected.remove(_hits[i].uid)),
                    secondary: ContactAvatar(_hits[i]),
                    title: Text(_hits[i].name, maxLines: 1, overflow: TextOverflow.ellipsis),
                    subtitle: Text(_describe(_hits[i])),
                  ),
              ],
            ),
    );
  }

  static String _describe(DavContact c) {
    final r = ContactDuplicates.repeatsIn(c);
    return [
      if (r.phones > 0) '${r.phones} doppelte Nummer${r.phones == 1 ? '' : 'n'}: ${c.phones.map((p) => p.number).join(', ')}',
      if (r.emails > 0) '${r.emails} doppelte E-Mail${r.emails == 1 ? '' : 's'}: ${c.emails.join(', ')}',
    ].join('\n');
  }
}
