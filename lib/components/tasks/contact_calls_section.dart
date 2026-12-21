import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/data/call_log.dart';
import 'package:saber/data/call_notes.dart';
import 'package:saber/data/contact_calls.dart';
import 'package:saber/data/routes.dart';

/// Was der Abschnitt „Telefonate“ zeigt.
typedef ContactCallData = ({bool allowed, List<CallEntry> log, List<CallNoteLink> links});

/// Abschnitt „Telefonate“ im Kontakt: wann telefoniert wurde und wo es eine Anrufnotiz gibt.
class ContactCallsSection extends StatefulWidget {
  const ContactCallsSection({super.key, required this.numbers, this.load});

  final List<String> numbers;

  /// Für Tests ersetzbar.
  final Future<ContactCallData> Function(List<String> tails)? load;

  static const shortCount = 3;

  @override
  State<ContactCallsSection> createState() => _ContactCallsSectionState();
}

class _ContactCallsSectionState extends State<ContactCallsSection> {
  ContactCallData? _data;
  var _all = false;

  @override
  void initState() {
    super.initState();
    _reload();
  }

  static Future<ContactCallData> _loadDevice(List<String> tails) async {
    final links = await CallNotes.allLinks();
    var allowed = await CallLogReader.hasPermission();
    var log = const <CallEntry>[];
    if (allowed) {
      try {
        log = await CallLogReader.forTails(tails);
      } on Object {
        allowed = false;
      }
    }
    return (allowed: allowed, log: log, links: links);
  }

  Future<void> _reload() async {
    final tails = ContactCalls.tailsOf(widget.numbers);
    if (tails.isEmpty) return;
    final d = await (widget.load ?? _loadDevice)(tails);
    if (mounted) setState(() => _data = d);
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
      onTap: note == null ? null : () => GoRouter.of(context).push(RoutePaths.editFilePathPage(CallNotes.notebook, note.page)),
    );
  }

  @override
  Widget build(BuildContext context) {
    final d = _data;
    if (d == null) return const SizedBox.shrink();
    final calls = ContactCalls.merge(widget.numbers, d.log, d.links);
    final notes = calls.where((c) => c.note != null).length;
    final shown = _all ? calls : calls.take(ContactCallsSection.shortCount).toList();
    return Column(
      key: const Key('contact-calls'),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SizedBox(height: 12),
        Text(
          notes == 0 ? 'Telefonate (${calls.length})' : 'Telefonate (${calls.length}) · $notes mit Notiz',
          style: Theme.of(context).textTheme.titleSmall,
        ),
        if (calls.isEmpty && d.allowed) const Text('Keine Telefonate auf diesem Gerät gefunden.'),
        for (final c in shown) _row(c),
        if (calls.length > ContactCallsSection.shortCount)
          TextButton(
            key: const Key('contact-calls-all'),
            onPressed: () => setState(() => _all = !_all),
            child: Text(_all ? 'Weniger zeigen' : 'Alle ${calls.length} zeigen'),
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
