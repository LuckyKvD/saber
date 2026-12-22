import 'package:saber/components/theming/feder_context_menu.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/data/calendar/attendee.dart';
import 'package:saber/data/tasks/contact_search.dart';
import 'package:saber/pages/organizer/contacts_host.dart';

/// Teilnehmer eines Termins: hinzufügen (aus den Kontakten oder per E-Mail-Adresse), Rolle
/// umschalten, entfernen. Die Einladungen verschickt der Nextcloud-Server.
class AttendeesSection extends StatefulWidget {
  const AttendeesSection({super.key, required this.people, required this.onChanged, this.myAddress, this.checkBusy});

  /// Wird direkt verändert.
  final List<Attendee> people;
  final VoidCallback onChanged;

  /// Eigene Adresse (wird nicht als Teilnehmer angeboten).
  final String? myAddress;

  /// Fragt Frei/Belegt der Teilnehmer für die eingestellte Zeit ab (Adresse in Kleinschreibung → belegt/frei/unbekannt).
  final Future<Map<String, bool?>> Function(List<String> emails)? checkBusy;

  @override
  State<AttendeesSection> createState() => _AttendeesSectionState();
}

class _AttendeesSectionState extends State<AttendeesSection> {
  Map<String, bool?> _busy = {};
  bool _checking = false;
  String? _checkError;

  Future<void> _check() async {
    setState(() {
      _checking = true;
      _checkError = null;
    });
    try {
      final r = await widget.checkBusy!([for (final p in widget.people) p.email]);
      if (mounted) setState(() => _busy = r);
    } on Object catch (e) {
      if (mounted) setState(() => _checkError = '$e'.replaceFirst('Bad state: ', ''));
    } finally {
      if (mounted) setState(() => _checking = false);
    }
  }

  String _busyText(Attendee a) {
    if (!_busy.containsKey(a.email.toLowerCase())) return '';
    return switch (_busy[a.email.toLowerCase()]) {
      true => ' · zu dieser Zeit belegt',
      false => ' · zu dieser Zeit frei',
      null => ' · Zeit unbekannt',
    };
  }

  Future<void> _add() async {
    final a = await showDialog<Attendee>(useRootNavigator: false, 
      context: context,
      builder: (_) => _AddDialog(taken: {for (final p in widget.people) Attendee.key(p.email), if (widget.myAddress != null) Attendee.key(widget.myAddress!)}),
    );
    if (a == null || !mounted) return;
    setState(() {
      widget.people.add(a);
      _busy = {};
    });
    widget.onChanged();
  }

  IconData _icon(Attendee a) => switch (a.partstat.toUpperCase()) {
    'ACCEPTED' => Icons.check_circle_outline,
    'DECLINED' => Icons.cancel_outlined,
    'TENTATIVE' => Icons.help_outline,
    _ => Icons.schedule,
  };

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(child: Text('Teilnehmer', style: Theme.of(context).textTheme.labelLarge)),
            TextButton.icon(key: const Key('attendee-add'), onPressed: _add, icon: const Icon(Icons.person_add_alt), label: const Text('Hinzufügen')),
          ],
        ),
        if (widget.people.isEmpty) const Padding(padding: EdgeInsets.only(bottom: 4), child: Text('Keine Teilnehmer')),
        for (var i = 0; i < widget.people.length; i++)
          ListTile(
            key: Key('attendee-$i'),
            dense: true,
            contentPadding: EdgeInsets.zero,
            leading: Icon(_icon(widget.people[i])),
            title: Text(widget.people[i].label, overflow: TextOverflow.ellipsis),
            subtitle: Text('${widget.people[i].email} · ${widget.people[i].optional ? 'optional' : 'erforderlich'} · ${widget.people[i].statusText}${_busyText(widget.people[i])}'),
            onTap: () {
              setState(() => widget.people[i] = widget.people[i].copyWith(optional: !widget.people[i].optional));
              widget.onChanged();
            },
            trailing: IconButton(
              key: Key('attendee-del-$i'),
              tooltip: 'Entfernen',
              icon: const Icon(Icons.close),
              onPressed: () {
                setState(() => widget.people.removeAt(i));
                widget.onChanged();
              },
            ),
          ),
        if (widget.people.isNotEmpty && widget.checkBusy != null)
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              key: const Key('attendee-check'),
              onPressed: _checking ? null : _check,
              icon: _checking ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2)) : const Icon(Icons.event_available_outlined),
              label: const Text('Zeit der Teilnehmer prüfen'),
            ),
          ),
        if (_checkError != null) Text(_checkError!, key: const Key('attendee-check-error'), style: TextStyle(color: Theme.of(context).colorScheme.error)),
        if (widget.people.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text(
              'Antippen schaltet erforderlich/optional um. Die Einladung verschickt dein Nextcloud-Server, sobald du speicherst. Frei/Belegt kennt er nur von Nutzern auf diesem Server.',
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ),
      ],
    );
  }
}

class _AddDialog extends StatefulWidget {
  const _AddDialog({required this.taken});
  final Set<String> taken;

  @override
  State<_AddDialog> createState() => _AddDialogState();
}

class _AddDialogState extends State<_AddDialog> {
  final _q = TextEditingController();

  @override
  void initState() {
    super.initState();
    if (ContactsHost.cache.isEmpty) {
      ContactsHost.load().then((_) {
        if (mounted) setState(() {});
      }).catchError((_) {});
    }
  }

  @override
  void dispose() {
    _q.dispose();
    super.dispose();
  }

  /// Kontakte mit E-Mail-Adresse, die zur Eingabe passen (Name oder Adresse).
  List<Attendee> get _matches {
    final q = _q.text.trim().toLowerCase();
    final out = <Attendee>[];
    for (final c in ContactsHost.cache) {
      for (final m in c.emails) {
        if (!Attendee.valid(m) || widget.taken.contains(Attendee.key(m))) continue;
        if (ContactSearch.matches(c, q) || m.toLowerCase().contains(q)) {
          out.add(Attendee(email: m.trim(), name: c.name));
        }
        if (out.length >= 6) return out;
      }
    }
    return out;
  }

  @override
  Widget build(BuildContext context) {
    final typed = _q.text.trim();
    final canTyped = Attendee.valid(typed) && !widget.taken.contains(Attendee.key(typed));
    return AlertDialog(
      title: const Text('Teilnehmer hinzufügen'),
      content: SizedBox(
        width: 360,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(contextMenuBuilder: federContextMenu, 
              key: const Key('attendee-query'),
              controller: _q,
              autofocus: true,
              keyboardType: TextInputType.emailAddress,
              onChanged: (_) => setState(() {}),
              decoration: const InputDecoration(labelText: 'Name oder E-Mail-Adresse', border: OutlineInputBorder()),
            ),
            const SizedBox(height: 8),
            Flexible(
              child: ListView(
                shrinkWrap: true,
                children: [
                  if (canTyped)
                    ListTile(
                      key: const Key('attendee-typed'),
                      dense: true,
                      leading: const Icon(Icons.alternate_email),
                      title: Text(typed),
                      subtitle: const Text('Diese Adresse verwenden'),
                      onTap: () => Navigator.pop(context, Attendee(email: typed)),
                    ),
                  for (final a in _matches)
                    ListTile(
                      key: Key('attendee-pick-${a.email}'),
                      dense: true,
                      leading: const Icon(Icons.person_outline),
                      title: Text(a.name),
                      subtitle: Text(a.email),
                      onTap: () => Navigator.pop(context, a),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
      actions: [TextButton(onPressed: () => Navigator.pop(context), child: const Text('Abbrechen'))],
    );
  }
}
