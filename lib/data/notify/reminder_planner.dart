import 'package:saber/data/tasks/nextcloud_dav.dart';

/// Eine geplante Erinnerung (Termin oder Aufgabe).
class PlannedNotice {
  const PlannedNotice({
    required this.key,
    required this.id,
    required this.when,
    required this.title,
    required this.body,
    required this.isTask,
    this.href,
    this.extra = const {},
  });

  /// Stabiler Schlüssel (für „erledigt“-Abgleich zwischen Geräten).
  final String key;

  /// Id der Benachrichtigung (aus [key] abgeleitet, damit Neuplanen sie ersetzt).
  final int id;
  final DateTime when;
  final String title, body;
  final bool isTask;

  /// Adresse der Aufgabe auf dem Server (für „Erledigt“ in der Meldung).
  final String? href;

  /// Zusätzliche Angaben für die Meldung (z. B. Ziel einer Notiz-Erinnerung).
  final Map<String, Object?> extra;
}

/// Reine Planung ohne Netz und Plattform: aus Terminen und Aufgaben werden die
/// Zeitpunkte der Erinnerungen. Wird in Tests direkt geprüft.
abstract class ReminderPlanner {
  /// Stunde, zu der Erinnerungen für ganztägige Termine und Aufgaben ohne
  /// Uhrzeit kommen.
  static const dayStartHour = 8;

  /// Wie weit voraus geplant wird (Android erlaubt nur begrenzt viele Alarme).
  static const horizon = Duration(days: 14);

  static const maxPlanned = 60;

  static String eventKey(DavEvent e) => 'e:${e.href ?? e.title}|${e.start.millisecondsSinceEpoch}';

  /// Schlüssel einer Erinnerung (VALARM) eines Termins.
  static String alarmKey(DavEvent e, int minutes) => '${eventKey(e)}|a$minutes';

  /// Schlüssel einer eigenen Erinnerung einer Aufgabe.
  static String taskAlarmKey(DavTask t, int minutes) => '${taskKey(t)}|a$minutes';

  static String taskKey(DavTask t) => 't:${t.href ?? t.title}|${t.due?.millisecondsSinceEpoch ?? 0}';

  /// Positive 31-Bit-Zahl aus dem Schlüssel (FNV-1a), stabil über Starts hinweg.
  static int idFor(String key) {
    var h = 0x811c9dc5;
    for (final c in key.codeUnits) {
      h ^= c;
      h = (h * 0x01000193) & 0xFFFFFFFF;
    }
    // 0 und 1 sind für die News-Sammelmeldung reserviert.
    return (h & 0x3FFFFFFF) + 16;
  }

  static String _two(int n) => n.toString().padLeft(2, '0');

  static String clock(DateTime d) => '${_two(d.hour)}:${_two(d.minute)}';

  static String _leadText(int minutes) {
    if (minutes <= 0) return 'jetzt';
    if (minutes < 60) return 'in $minutes Min.';
    if (minutes % 60 == 0) return 'in ${minutes ~/ 60} Std.';
    return 'in $minutes Min.';
  }

  /// Erinnerungen, die noch in der Zukunft liegen, nicht bestätigt sind und
  /// innerhalb des Planungszeitraums liegen; nach Zeit sortiert.
  static List<PlannedNotice> plan({
    required List<DavEvent> events,
    required List<DavTask> tasks,
    required DateTime now,
    required bool withEvents,
    required bool withTasks,
    required int leadMinutes,
    required bool Function(String key) acked,
  }) {
    final out = <PlannedNotice>[];
    final limit = now.add(horizon);
    Map<String, Object?> locOf(DavEvent e) => {if (e.location != null && e.location!.trim().isNotEmpty) 'loc': e.location!.trim()};
    void add(PlannedNotice n) {
      if (!n.when.isAfter(now) || n.when.isAfter(limit) || acked(n.key)) return;
      out.add(n);
    }

    if (withEvents) {
      for (final e in events) {
        if (e.alarms.isNotEmpty) {
          // Eigene Erinnerungen des Termins (VALARM) gehen vor dem globalen Vorlauf.
          final where = e.location == null || e.location!.isEmpty ? '' : ' · ${e.location}';
          for (final m in e.alarms) {
            final key = alarmKey(e, m);
            final base = e.allDay ? DateTime(e.start.year, e.start.month, e.start.day) : e.start;
            final when = base.subtract(Duration(minutes: m));
            final String body;
            if (e.allDay) {
              body = 'Ganztägig am ${_two(e.start.day)}.${_two(e.start.month)}.$where';
            } else if (m > 0) {
              body = '${_leadText(m)} um ${clock(e.start)}$where';
            } else {
              body = m == 0 ? 'Jetzt um ${clock(e.start)}$where' : 'Begann um ${clock(e.start)}$where';
            }
            add(PlannedNotice(key: key, id: idFor(key), when: when, title: e.title, body: body, isTask: false, extra: locOf(e)));
          }
          continue;
        }
        final key = eventKey(e);
        final DateTime when;
        final String body;
        if (e.allDay) {
          when = DateTime(e.start.year, e.start.month, e.start.day, dayStartHour);
          body = 'Heute, ganztägig${e.location == null || e.location!.isEmpty ? '' : ' · ${e.location}'}';
        } else {
          when = e.start.subtract(Duration(minutes: leadMinutes));
          final where = e.location == null || e.location!.isEmpty ? '' : ' · ${e.location}';
          body = '${_leadText(leadMinutes)} um ${clock(e.start)}$where';
        }
        add(PlannedNotice(key: key, id: idFor(key), when: when, title: e.title, body: body, isTask: false, extra: locOf(e)));
      }
    }
    if (withTasks) {
      for (final t in tasks) {
        final due = t.due;
        // Eigene Erinnerungen der Aufgabe: Minuten vor Fälligkeit (sonst vor dem Beginn)
        if (t.alarms.isNotEmpty && t.anchor != null) {
          final hasTime = due != null ? t.dueHasTime : t.startHasTime;
          final a = t.anchor!;
          final base = hasTime ? a : DateTime(a.year, a.month, a.day);
          for (final m in t.alarms) {
            final key = taskAlarmKey(t, m);
            final when = base.subtract(Duration(minutes: m));
            final String body;
            if (!hasTime) {
              body = 'Aufgabe am ${_two(a.day)}.${_two(a.month)}.';
            } else if (m > 0) {
              body = 'Aufgabe ${_leadText(m)} um ${clock(a)}';
            } else {
              body = 'Aufgabe jetzt um ${clock(a)}';
            }
            add(PlannedNotice(key: key, id: idFor(key), when: when, title: t.title, body: body, isTask: true, href: t.href));
          }
          continue;
        }
        if (due == null) continue;
        final key = taskKey(t);
        final when = t.dueHasTime ? due : DateTime(due.year, due.month, due.day, dayStartHour);
        final body = t.dueHasTime ? 'Aufgabe fällig um ${clock(due)}' : 'Aufgabe heute fällig';
        add(PlannedNotice(key: key, id: idFor(key), when: when, title: t.title, body: body, isTask: true, href: t.href));
      }
    }
    out.sort((a, b) => a.when.compareTo(b.when));
    return out.length > maxPlanned ? out.sublist(0, maxPlanned) : out;
  }
}
