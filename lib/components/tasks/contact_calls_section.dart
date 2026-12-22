import 'package:material_ui/material_ui.dart';
import 'package:saber/data/call_journal.dart';
import 'package:saber/data/call_log.dart';
import 'package:saber/data/call_notes.dart';
import 'package:saber/data/contact_calls.dart';

/// Was der Abschnitt „Telefonate“ zeigt.
typedef ContactCallData = ({bool allowed, List<CallEntry> log, List<CallNoteLink> links});

/// Abschnitt „Telefonate“ im Kontakt: wann telefoniert wurde und wo es eine Anrufnotiz gibt.
class ContactCallsSection extends StatefulWidget {
  const ContactCallsSection({super.key, required this.numbers, this.load, this.delete});

  final List<String> numbers;

  /// Für Tests ersetzbar.
  final Future<ContactCallData> Function(List<String> tails)? load;

  /// Für Tests ersetzbar.
  final Future<void> Function(List<String> tails)? delete;

  static const shortCount = 3;

  /// So viele kommen je Tipp auf „Weitere“ dazu (die Liste selbst hat keine Obergrenze).
  static const step = 50;

  @override
  State<ContactCallsSection> createState() => _ContactCallsSectionState();
}

class _ContactCallsSectionState extends State<ContactCallsSection> {
  ContactCallData? _data;
  var _count = ContactCallsSection.shortCount;

  @override
  void initState() {
    super.initState();
    _reload();
  }

  static Future<ContactCallData> _loadDevice(List<String> tails) async {
    await CallJournal.capture();
    final marks = await CallJournal.deletions();
    final links = [
      for (final l in await CallNotes.existingOnly(await CallNotes.allLinks()))
        if (!CallJournal.isDeleted(l.tail, l.start, marks)) l,
    ];
    final allowed = await CallLogReader.hasPermission();
    final log = await CallJournal.forTails(tails);
    return (allowed: allowed, log: log, links: links);
  }

  Future<void> _reload() async {
    final tails = ContactCalls.tailsOf(widget.numbers);
    if (tails.isEmpty) return;
    final d = await (widget.load ?? _loadDevice)(tails);
    if (mounted) setState(() => _data = d);
  }

  Future<void> _delete(int count) async {
    final messenger = ScaffoldMessenger.maybeOf(context);
    final ok = await showDialog<bool>(context: context, builder: (_) => _DeleteDialog(count: count));
    if (ok != true || !mounted) return;
    try {
      await (widget.delete ?? CallJournal.delete)(ContactCalls.tailsOf(widget.numbers));
    } on Object {
      messenger?.showSnackBar(const SnackBar(content: Text('Löschen nicht möglich. Es wurde nichts oder nur ein Teil entfernt.')));
    }
    if (mounted) await _reload();
  }

  static String _duration(int seconds) {
    if (seconds <= 0) return '';
    final m = seconds ~/ 60, s = seconds % 60;
    return m > 0 ? '$m Min. ${s.toString().padLeft(2, '0')} Sek.' : '$s Sek.';
  }

  Widget _row(ContactCall c) {
    final e = c.entry;
    final (icon, kind) = e == null
        ? (Icons.sticky_note_2_outlined, 'Anrufnotiz')
        : e.missed
        ? (Icons.call_missed, 'Verpasst')
        : e.outgoing
        ? (Icons.call_made, 'Ausgehend')
        : (Icons.call_received, 'Eingehend');
    final sub = [kind, if (e != null) _duration(e.duration)].where((s) => s.isNotEmpty).join(' · ');
    final note = c.note;
    return ListTile(
      key: Key('contact-call-${c.date.millisecondsSinceEpoch}'),
      dense: true,
      contentPadding: EdgeInsets.zero,
      leading: Icon(icon, size: 20, color: e != null && e.missed ? Theme.of(context).colorScheme.error : null),
      title: Text(CallNotes.dateLabel(c.date)),
      subtitle: Text(sub),
      trailing: note == null ? null : const Icon(Icons.edit_note, semanticLabel: 'Notiz öffnen'),
      // Die Seite legt sich über den Dialog; „Zurück“ führt wieder in den Kontakt, Eingaben bleiben erhalten.
      onTap: note == null
          ? null
          : () async {
              await CallNotes.openNote(context, note);
              // Nach der Rückkehr neu prüfen: die Notiz kann gerade gelöscht worden sein.
              if (mounted) await _reload();
            },
    );
  }

  @override
  Widget build(BuildContext context) {
    final d = _data;
    if (d == null) return const SizedBox.shrink();
    final calls = ContactCalls.merge(widget.numbers, d.log, d.links);
    final notes = calls.where((c) => c.note != null).length;
    final shown = calls.take(_count).toList();
    final rest = calls.length - shown.length;
    return Column(
      key: const Key('contact-calls'),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SizedBox(height: 12),
        Text(
          notes == 0 ? 'Telefonate (${calls.length})' : 'Telefonate (${calls.length}) · $notes mit Notiz',
          style: Theme.of(context).textTheme.titleSmall,
        ),
        if (calls.isEmpty) const Text('Noch keine Telefonate festgehalten.'),
        for (final c in shown) _row(c),
        Wrap(
          children: [
            if (rest > 0)
              TextButton(
                key: const Key('contact-calls-more'),
                onPressed: () => setState(() => _count += ContactCallsSection.step),
                child: Text('Weitere zeigen ($rest)'),
              ),
            if (_count > ContactCallsSection.shortCount && calls.length > ContactCallsSection.shortCount)
              TextButton(
                key: const Key('contact-calls-less'),
                onPressed: () => setState(() => _count = ContactCallsSection.shortCount),
                child: const Text('Weniger zeigen'),
              ),
            if (calls.isNotEmpty)
              TextButton.icon(
                key: const Key('contact-calls-delete'),
                icon: const Icon(Icons.delete_outline, size: 18),
                label: const Text('Telefonate löschen'),
                onPressed: () => _delete(calls.length),
              ),
          ],
        ),
        if (!d.allowed)
          TextButton.icon(
            key: const Key('contact-calls-allow'),
            icon: const Icon(Icons.phone_locked, size: 18),
            label: const Text('Anrufliste freigeben'),
            onPressed: () async {
              await CallLogReader.request();
              if (mounted) await _reload();
            },
          ),
      ],
    );
  }
}

class _DeleteDialog extends StatefulWidget {
  const _DeleteDialog({required this.count});

  final int count;

  @override
  State<_DeleteDialog> createState() => _DeleteDialogState();
}

class _DeleteDialogState extends State<_DeleteDialog> {
  var _word = '';

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Telefonate löschen?'),
    content: SingleChildScrollView(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Alle ${widget.count} Telefonate mit den Nummern dieses Kontakts werden auf allen Geräten gelöscht, '
            'auch die Verknüpfungen zu Notizen. Das lässt sich nicht rückgängig machen.\n\n'
            'Die Notizseiten und die Android-Anrufliste bleiben. Teilen sich mehrere Kontakte eine Nummer, gilt es für alle.',
          ),
          TextField(
            key: const Key('contact-calls-delete-word'),
            decoration: const InputDecoration(labelText: 'Zum Bestätigen LÖSCHEN eingeben'),
            textCapitalization: TextCapitalization.characters,
            onChanged: (v) => setState(() => _word = v.trim()),
          ),
        ],
      ),
    ),
    actions: [
      TextButton(onPressed: () => Navigator.of(context).pop(false), child: const Text('Abbrechen')),
      FilledButton(
        key: const Key('contact-calls-delete-ok'),
        onPressed: _word == 'LÖSCHEN' ? () => Navigator.of(context).pop(true) : null,
        child: const Text('Löschen'),
      ),
    ],
  );
}
