import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/data/dash/dash_defaults.dart';
import 'package:saber/data/dash/dash_layout.dart';
import 'package:saber/data/notify/note_reminders.dart';
import 'package:saber/data/routes.dart';
import 'package:saber/pages/calendar/note_reminders_page.dart';
import 'package:saber/pages/home/dash/dash_host.dart';
import 'package:saber/pages/home/dash/dash_registry.dart';
import 'package:saber/pages/home/dash/dash_widgets.dart' show DashCard;

void registerDashNoteReminders() {
  DashRegistry.register(
    const DashWidgetType(
      id: DashTypes.notizErinnerungen,
      name: 'Notiz-Erinnerungen',
      description: 'Alle Erinnerungen an Notizen mit der nächsten Zeit. Tippen öffnet die Notiz an der Stelle.',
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

Widget _build(BuildContext context, DashHost host, DashItem item, DashSize size) => NoteRemindersCard(editing: host.editing);

/// Karte mit allen Notiz-Erinnerungen: Fälliges zuerst, danach nach nächster Zeit.
class NoteRemindersCard extends StatefulWidget {
  const NoteRemindersCard({super.key, this.editing = false, NoteReminders? reminders}) : _reminders = reminders;

  final bool editing;
  final NoteReminders? _reminders;

  @override
  State<NoteRemindersCard> createState() => NoteRemindersCardState();
}

@visibleForTesting
class NoteRemindersCardState extends State<NoteRemindersCard> {
  late final NoteReminders reminders = widget._reminders ?? NoteReminders.instance;

  @override
  void initState() {
    super.initState();
    reminders.addListener(_changed);
    reminders.load().then((_) {
      if (mounted) setState(() {});
    });
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    reminders.removeListener(_changed);
    super.dispose();
  }

  /// Fälliges (einmalig, Zeit schon vorbei, höchstens 14 Tage) kommt vor Kommendem.
  static List<({NoteReminder r, DateTime when, bool overdue})> order(Iterable<NoteReminder> all, DateTime now) {
    final out = <({NoteReminder r, DateTime when, bool overdue})>[];
    for (final r in all) {
      final first = DateTime.fromMillisecondsSinceEpoch(r.when);
      final next = r.next(now);
      if (next != null) {
        out.add((r: r, when: next, overdue: false));
      } else if (!r.repeats && now.difference(first) < const Duration(days: 14)) {
        out.add((r: r, when: first, overdue: true));
      }
    }
    out.sort((a, b) {
      if (a.overdue != b.overdue) return a.overdue ? -1 : 1;
      return a.when.compareTo(b.when);
    });
    return out;
  }

  @override
  Widget build(BuildContext context) {
    final items = order(reminders.active, DateTime.now());
    final cs = Theme.of(context).colorScheme;
    return DashCard(
      icon: Icons.notifications_active_outlined,
      title: 'Notiz-Erinnerungen',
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
                child: Text('Keine. In einer Notiz die Glocke antippen oder einen Bereich mit dem Lasso markieren.'),
              )
            : ListView(
                padding: EdgeInsets.zero,
                children: [
                  for (final it in items)
                    ListTile(
                      dense: true,
                      leading: Icon(
                        it.overdue ? Icons.notification_important : Icons.notifications_none,
                        color: it.overdue ? cs.error : null,
                      ),
                      title: Text(it.r.title, maxLines: 1, overflow: TextOverflow.ellipsis),
                      subtitle: Text(
                        '${it.overdue ? 'fällig war ' : ''}${fmtReminderTime(it.when)} · ${reminderTarget(it.r)}'
                        '${it.r.repeats ? ' · ${it.r.repeatText}' : ''}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      onTap: widget.editing
                          ? null
                          : () => context.push(RoutePaths.editFilePathAt(it.r.path, page: it.r.page, y: it.r.y)),
                    ),
                ],
              ),
    );
  }
}
