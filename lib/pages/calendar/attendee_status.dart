import 'package:material_ui/material_ui.dart';
import 'package:saber/data/calendar/attendee.dart';
import 'package:saber/data/calendar/cal_model.dart';
import 'package:saber/data/tasks/nextcloud_dav.dart';

/// Zeigt in der Termin-Ansicht, wer zu- oder abgesagt hat, und lässt dich auf eine Einladung antworten.
class AttendeeStatus extends StatefulWidget {
  const AttendeeStatus({super.key, required this.event, required this.canRespond, required this.onRespond, this.myAddress});

  final CalEvent event;

  /// Der Kalender ist beschreibbar.
  final bool canRespond;

  /// `ACCEPTED`, `TENTATIVE` oder `DECLINED`.
  final void Function(String partstat) onRespond;

  /// Für Tests: eigene Adresse statt Abfrage beim Server.
  final String? myAddress;

  /// Kurzfassung wie „2 zugesagt, 1 offen“.
  static String summary(List<Attendee> people) {
    int n(String s) => people.where((p) => p.partstat.toUpperCase() == s).length;
    final parts = [
      if (n('ACCEPTED') > 0) '${n('ACCEPTED')} zugesagt',
      if (n('TENTATIVE') > 0) '${n('TENTATIVE')} vorläufig',
      if (n('DECLINED') > 0) '${n('DECLINED')} abgesagt',
      if (people.where((p) => !const {'ACCEPTED', 'TENTATIVE', 'DECLINED'}.contains(p.partstat.toUpperCase())).isNotEmpty)
        '${people.where((p) => !const {'ACCEPTED', 'TENTATIVE', 'DECLINED'}.contains(p.partstat.toUpperCase())).length} offen',
    ];
    return parts.join(', ');
  }

  @override
  State<AttendeeStatus> createState() => _AttendeeStatusState();
}

class _AttendeeStatusState extends State<AttendeeStatus> {
  String? _me;

  @override
  void initState() {
    super.initState();
    _me = widget.myAddress;
    if (_me == null) {
      NextcloudDav.userAddress().then((a) {
        if (mounted) setState(() => _me = a);
      }).catchError((_) {});
    }
  }

  IconData _icon(Attendee a) => switch (a.partstat.toUpperCase()) {
    'ACCEPTED' => Icons.check_circle_outline,
    'DECLINED' => Icons.cancel_outlined,
    'TENTATIVE' => Icons.help_outline,
    _ => Icons.schedule,
  };

  @override
  Widget build(BuildContext context) {
    final e = widget.event;
    final people = e.people;
    final me = _me == null ? null : Attendee.key(_me!);
    final mine = me == null ? null : people.where((p) => Attendee.key(p.email) == me).firstOrNull;
    final iAmOrganizer = me != null && e.organizer != null && Attendee.key(e.organizer!) == me;
    final sum = AttendeeStatus.summary(people);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            const Icon(Icons.group_outlined, size: 18),
            const SizedBox(width: 6),
            Expanded(child: Text('${e.attendees} Teilnehmer${sum.isEmpty ? '' : ': $sum'}', key: const Key('attendee-summary'))),
          ],
        ),
        for (final a in people)
          Padding(
            padding: const EdgeInsets.only(left: 24, top: 2),
            child: Row(
              children: [
                Icon(_icon(a), size: 16),
                const SizedBox(width: 6),
                Expanded(child: Text('${a.label}${a.optional ? ' (optional)' : ''}', overflow: TextOverflow.ellipsis)),
                Text(a.statusText, style: Theme.of(context).textTheme.bodySmall),
              ],
            ),
          ),
        if (mine != null && !iAmOrganizer && widget.canRespond)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Wrap(
              spacing: 8,
              children: [
                for (final (key, label, partstat) in const [
                  ('accept', 'Zusagen', 'ACCEPTED'),
                  ('tentative', 'Vorläufig', 'TENTATIVE'),
                  ('decline', 'Absagen', 'DECLINED'),
                ])
                  mine.partstat.toUpperCase() == partstat
                      ? FilledButton(key: Key('respond-$key'), onPressed: null, child: Text(label))
                      : OutlinedButton(key: Key('respond-$key'), onPressed: () => widget.onRespond(partstat), child: Text(label)),
              ],
            ),
          ),
      ],
    );
  }
}
