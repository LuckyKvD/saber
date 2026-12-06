import 'package:saber/data/calendar/cal_model.dart';
import 'package:saber/data/tasks/nextcloud_dav.dart';

/// Feder: Offene Aufgaben mit Datum als zusätzliche Ebene im Kalender. Jede Aufgabe wird zu einem
/// Pseudo-Termin (nur Anzeige, wird nie auf den Server geschrieben).
abstract class TaskLayer {
  static const calendarUrl = 'feder-aufgaben';
  static const uidPrefix = 'task:';
  static const defaultColor = 0xFF607D8B;

  static bool isTask(CalEvent e) => e.calendarUrl == calendarUrl;

  /// Aufgaben ohne Fälligkeit und ohne Beginn entfallen.
  static List<CalEvent> eventsFor(Iterable<DavTask> tasks) {
    final out = <CalEvent>[];
    for (final t in tasks) {
      final a = t.anchor;
      final href = t.href;
      if (a == null || href == null) continue;
      final hasTime = t.due != null ? t.dueHasTime : t.startHasTime;
      final day = DateTime(a.year, a.month, a.day);
      out.add(
        CalEvent(
          uid: '$uidPrefix$href',
          href: href,
          calendarUrl: calendarUrl,
          title: t.title,
          start: hasTime ? a : day,
          end: hasTime ? a.add(const Duration(minutes: 30)) : DateTime(day.year, day.month, day.day + 1),
          allDay: !hasTime,
          description: t.description,
          color: t.shownColor ?? defaultColor,
        ),
      );
    }
    return out;
  }
}
