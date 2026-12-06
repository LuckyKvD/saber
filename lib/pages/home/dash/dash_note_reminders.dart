import 'package:material_ui/material_ui.dart';
import 'package:saber/data/dash/dash_defaults.dart';
import 'package:saber/data/dash/dash_layout.dart';
import 'package:saber/data/notify/note_reminders.dart';
import 'package:saber/data/notify/notices.dart';
import 'package:saber/data/notify/reminder_entries.dart';
import 'package:saber/pages/calendar/note_reminders_page.dart';
import 'package:saber/pages/home/dash/dash_host.dart';
import 'package:saber/pages/home/dash/dash_registry.dart';
import 'package:saber/pages/home/dash/dash_widgets.dart' show DashCard;

void registerDashNoteReminders() {
  DashRegistry.register(
    const DashWidgetType(
      id: DashTypes.notizErinnerungen,
      name: 'Erinnerungen',
      description: 'Alle Erinnerungen: Notizen, Aufnahmen, Termine, Aufgaben. Tippen öffnet das Ziel.',
      icon: Icons.notifications_active_outlined,
      minW: 3,
      minH: 2,
      defW: 5,
      defH: 5,
      maxW: 12,
      maxH: 12,
      builder: _build,
    ),
  );
}

Widget _build(BuildContext context, DashHost host, DashItem item, DashSize size) => RemindersCard(editing: host.editing);

/// Karte mit allen Erinnerungen (Notizen, Aufnahmen, Termine, Aufgaben): Fälliges zuerst, dann nach Zeit.
class RemindersCard extends StatefulWidget {
  const RemindersCard({super.key, this.editing = false});

  final bool editing;

  @override
  State<RemindersCard> createState() => _RemindersCardState();
}

class _RemindersCardState extends State<RemindersCard> {
  final reminders = NoteReminders.instance;
  List<({String key, DateTime when, String title, String body, bool isTask})> _cal = const [];

  @override
  void initState() {
    super.initState();
    reminders.addListener(_changed);
    reminders.load().then((_) {
      if (mounted) setState(() {});
    });
    Notices.instance.calendarCache().then((c) {
      if (mounted) setState(() => _cal = c);
    }).ignore();
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    reminders.removeListener(_changed);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final items = buildReminderEntries(now: DateTime.now(), notes: reminders.active, calendar: _cal);
    final cs = Theme.of(context).colorScheme;
    return DashCard(
      icon: Icons.notifications_active_outlined,
      title: 'Erinnerungen',
      trailing: IconButton(
        tooltip: 'Alle Erinnerungen',
        visualDensity: VisualDensity.compact,
        icon: const Icon(Icons.open_in_new, size: 18),
        onPressed: widget.editing
            ? null
            : () => Navigator.of(context).push<void>(MaterialPageRoute(builder: (_) => const NoteRemindersPage())),
      ),
      child: items.isEmpty
          ? const Padding(
              padding: EdgeInsets.all(12),
              child: Text('Keine. In einer Notiz die Glocke antippen, an einer Aufnahme „Erinnerung …“ wählen.'),
            )
          : ListView(
              padding: EdgeInsets.zero,
              children: [
                for (final it in items)
                  ListTile(
                    dense: true,
                    leading: Icon(
                      it.overdue ? Icons.notification_important : reminderIcon(it),
                      color: it.overdue ? cs.error : null,
                    ),
                    title: Text(it.title, maxLines: 1, overflow: TextOverflow.ellipsis),
                    subtitle: Text(reminderSubtitle(it), maxLines: 1, overflow: TextOverflow.ellipsis),
                    onTap: widget.editing ? null : () => openReminderEntry(context, it),
                  ),
              ],
            ),
    );
  }
}
