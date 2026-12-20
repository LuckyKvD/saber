/// Zeitraum eines Briefings.
enum BriefingRange {
  day('Tag', 'Tagesbriefing', 1),
  week('Woche', 'Wochenbriefing', 7),
  month('Monat', 'Monatsbriefing', 30);

  const BriefingRange(this.label, this.title, this.days);
  final String label, title;
  final int days;

  /// Erster Tag nach dem Zeitraum (ab 0 Uhr von [today]).
  DateTime end(DateTime today) => DateTime(today.year, today.month, today.day + days);
}

/// Alles, was ins Briefing einfließt (jeweils fertige Textzeilen).
class BriefingInput {
  const BriefingInput({
    required this.range,
    required this.today,
    this.events = const [],
    this.tasks = const [],
    this.missedCalls = const [],
    this.weather = const [],
    this.unreadMails = 0,
    this.unreadMailLines = const [],
    this.started = const [],
    this.notes = const [],
  });

  final BriefingRange range;
  final DateTime today;
  final List<String> events, tasks, missedCalls, weather, unreadMailLines, started, notes;
  final int unreadMails;
}

/// KI-Aufträge für das Briefing (Tag, Woche, Monat). Läuft nur nach Tipp auf den Briefing-Knopf.
class AiBriefing {
  AiBriefing._();

  static const maxMailLines = 15;

  static String system(BriefingRange r) {
    final span = switch (r) {
      BriefingRange.day => 'den heutigen Tag',
      BriefingRange.week => 'die nächsten sieben Tage',
      BriefingRange.month => 'die nächsten dreißig Tage',
    };
    final extra = r == BriefingRange.day
        ? 'Nenne Termine mit Uhrzeit.'
        : 'Gliedere nach Tagen (Woche) bzw. nach Wochen (Monat) und nenne nur die wichtigsten Termine und Fristen.';
    return 'Du schreibst ein Briefing auf Deutsch für $span aus den gelieferten Angaben: Wetter, Termine, Aufgaben, '
        'verpasste Anrufe, ungelesene Mails, angefangene Filme und Serien sowie angefangene Lesestücke. '
        'Antworte ohne Einleitung und ohne Markdown-Zeichen. Aufbau: ein Satz zur Lage, dann die Abschnitte '
        '„Wetter:“, „Termine:“, „Aufgaben:“ (überfällige zuerst), „Mails:“ (Anzahl, dann das Wichtigste nach Betreff; Absender sind nicht bekannt), '
        '„Weiterschauen und Weiterlesen:“. Lass einen Abschnitt weg, wenn dazu nichts geliefert wurde. $extra '
        'Zeilen „Am Terminort“ sind Wetter am Ort eines Termins. Nenne nur, was geliefert wurde; erfinde nichts, auch keine Wetterwerte. Höchstens zwanzig Zeilen.';
  }

  static String _two(int n) => n.toString().padLeft(2, '0');
  static String _iso(DateTime d) => '${d.year}-${_two(d.month)}-${_two(d.day)}';
  static String weekday(DateTime d) => const ['Montag', 'Dienstag', 'Mittwoch', 'Donnerstag', 'Freitag', 'Samstag', 'Sonntag'][d.weekday - 1];

  static String request(BriefingInput i) {
    String block(String h, List<String> l) => '$h\n${l.isEmpty ? '(keine)' : l.map((e) => '- $e').join('\n')}';
    final mail = i.unreadMails == 0
        ? 'Ungelesene Mails: keine'
        : 'Ungelesene Mails: ${i.unreadMails}${i.unreadMailLines.isEmpty ? '' : '\n${i.unreadMailLines.take(maxMailLines).map((e) => '- $e').join('\n')}'}';
    return 'Zeitraum: ${i.range.label} ab ${weekday(i.today)}, ${_iso(i.today)}\n\n'
        '${block('Wetter:', i.weather)}\n\n${block('Termine:', i.events)}\n\n${block('Aufgaben:', i.tasks)}\n\n'
        '${block('Verpasste Anrufe:', i.missedCalls)}\n\n$mail\n\n'
        '${block('Angefangene Filme, Serien und Lesestücke:', i.started)}'
        '${i.notes.isEmpty ? '' : '\n\nHinweise zur Datenlage:\n${i.notes.map((e) => '- $e').join('\n')}'}';
  }
}
