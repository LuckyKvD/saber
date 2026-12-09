import 'package:saber/data/notify/note_reminders.dart';

enum ReminderKind { note, voice, event, task, resume, mail }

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
    this.focus,
    this.resumeKey,
    this.resumeExtra,
    this.mailKey,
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

  /// Termin/Aufgabe: Tag, den der Kalender beim Öffnen zeigen soll (Beginn bzw. Fälligkeit).
  final DateTime? focus;

  /// Weiterschauen/Weiterlesen: Schlüssel (zum Abschalten) und Angaben zum Öffnen.
  final String? resumeKey;
  final Map<String, Object?>? resumeExtra;

  /// Zurückgestellte Mail: `Konto|Ordner|UID` (zum Zurückholen).
  final String? mailKey;

  bool get deletable => note != null || resumeKey != null || mailKey != null;
}

/// Mischt alle Erinnerungen: Fälliges (einmalig, bis 14 Tage zurück) zuerst, dann nach Zeit.
List<ReminderEntry> buildReminderEntries({
  required DateTime now,
  required Iterable<NoteReminder> notes,
  required Iterable<({String key, DateTime when, String title, String body, bool isTask})> calendar,
  Iterable<({String key, DateTime when, String title, String body, Map<String, Object?> extra})> resume = const [],
  Iterable<({String key, DateTime when, String title, String body})> mail = const [],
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
    out.add(ReminderEntry(kind: c.isTask ? ReminderKind.task : ReminderKind.event, id: c.key, title: c.title, when: c.when, detail: c.body, focus: reminderFocusFromKey(c.key)));
  }
  for (final r in resume) {
    out.add(ReminderEntry(kind: ReminderKind.resume, id: r.key, title: r.title, when: r.when, detail: r.body, repeatText: 'täglich', resumeKey: r.key, resumeExtra: r.extra));
  }
  for (final m in mail) {
    out.add(ReminderEntry(kind: ReminderKind.mail, id: m.key, title: m.title, when: m.when, detail: m.body, mailKey: m.key));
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

/// Beginn eines Termins bzw. Fälligkeit einer Aufgabe aus dem Meldungsschlüssel
/// (`e:<Adresse>|<Beginn ms>[|a<Minuten>]`, `t:<Adresse>|<Fällig ms>`); sonst `null`.
DateTime? reminderFocusFromKey(String key) {
  if (!key.startsWith('e:') && !key.startsWith('t:')) return null;
  var parts = key.split('|');
  if (parts.length > 2 && RegExp(r'^a-?\d+$').hasMatch(parts.last)) parts = parts.sublist(0, parts.length - 1);
  final ms = int.tryParse(parts.last);
  return ms == null || ms <= 0 ? null : DateTime.fromMillisecondsSinceEpoch(ms);
}
