import 'package:saber/data/notify/note_reminders.dart';

enum ReminderKind { note, voice, event, task }

/// Eine Zeile der gemeinsamen Erinnerungsliste (Notiz, Sprachaufnahme, Termin, Aufgabe).
class ReminderEntry {
  const ReminderEntry({
    required this.kind,
    required this.id,
    required this.title,
    required this.when,
    this.overdue = false,
    this.note,
    this.repeatText = '',
    this.detail = '',
  });

  final ReminderKind kind;

  /// Notiz/Aufnahme: Kennung der Erinnerung (zum Löschen); Termin/Aufgabe: Schlüssel der Meldung.
  final String id;
  final String title;
  final DateTime when;
  final bool overdue;

  /// Nur bei Notiz/Aufnahme: die Erinnerung selbst (Ziel zum Öffnen).
  final NoteReminder? note;
  final String repeatText;
  final String detail;

  bool get deletable => note != null;
}

/// Mischt alle Erinnerungen: Fälliges (einmalig, bis 14 Tage zurück) zuerst, dann nach Zeit.
List<ReminderEntry> buildReminderEntries({
  required DateTime now,
  required Iterable<NoteReminder> notes,
  required Iterable<({String key, DateTime when, String title, String body, bool isTask})> calendar,
}) {
  final out = <ReminderEntry>[];
  for (final r in notes) {
    final first = DateTime.fromMillisecondsSinceEpoch(r.when);
    final next = r.next(now);
    final kind = r.isVoice ? ReminderKind.voice : ReminderKind.note;
    if (next != null) {
      out.add(ReminderEntry(kind: kind, id: r.id, title: r.title, when: next, note: r, repeatText: r.repeats ? r.repeatText : '', detail: reminderWhere(r)));
    } else if (!r.repeats && now.difference(first) < const Duration(days: 14)) {
      out.add(ReminderEntry(kind: kind, id: r.id, title: r.title, when: first, overdue: true, note: r, detail: reminderWhere(r)));
    }
  }
  for (final c in calendar) {
    if (c.when.isBefore(now)) continue;
    out.add(ReminderEntry(kind: c.isTask ? ReminderKind.task : ReminderKind.event, id: c.key, title: c.title, when: c.when, detail: c.body));
  }
  out.sort((a, b) {
    if (a.overdue != b.overdue) return a.overdue ? -1 : 1;
    return a.when.compareTo(b.when);
  });
  return out;
}

/// Ziel einer Notiz-/Aufnahme-Erinnerung in Worten.
String reminderWhere(NoteReminder r) {
  if (r.isVoice) return 'Aufnahme';
  if (r.page == null) return 'ganzes Notizbuch';
  return r.y == null ? 'Seite ${r.page! + 1}' : 'Bereich auf Seite ${r.page! + 1}';
}
