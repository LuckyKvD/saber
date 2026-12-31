import 'dart:convert';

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

/// Eine Zeile der Übersicht: links [lead] (Zeit, Tag, Symbol), Mitte [text], rechts [trail].
class BriefingRow {
  const BriefingRow(this.lead, this.text, {this.trail = '', this.warn = false});
  final String lead, text, trail;

  /// Hervorgehoben (überfällig, verpasst).
  final bool warn;
}

/// Ein Abschnitt der Übersicht mit Symbol, Titel und Zeilen; [empty] steht, wenn es keine Zeilen gibt.
class BriefingSection {
  const BriefingSection(this.icon, this.title, this.rows, {this.empty = '', this.private = false});
  final String icon, title, empty;

  /// Vertraulich (Gesundheit): eingeklappt, wird weder gespeichert noch kopiert noch gemeldet.
  final bool private;
  final List<BriefingRow> rows;
}

/// Die Übersicht als reiner Text (für die Meldung und „Kopieren“).
String briefingPlain(BriefingRange range, List<BriefingSection> sections, {String summary = ''}) {
  final b = StringBuffer();
  if (summary.trim().isNotEmpty) b.writeln('${summary.trim()}\n');
  for (final s in sections) {
    if (s.private || (s.rows.isEmpty && s.empty.isEmpty)) continue;
    b.writeln('${s.icon} ${s.title}');
    if (s.rows.isEmpty) {
      b.writeln('   ${s.empty}');
    } else {
      for (final r in s.rows) {
        b.writeln('  ${r.lead.isEmpty ? '•' : r.lead}  ${r.text}${r.trail.isEmpty ? '' : '  ·  ${r.trail}'}');
      }
    }
    b.writeln();
  }
  return b.toString().trim();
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
    this.sections = const [],
    this.movement = const [],
    this.health = const [],
  });

  final BriefingRange range;
  final DateTime today;
  final List<String> events, tasks, missedCalls, weather, unreadMailLines, started, notes;
  final int unreadMails;

  /// Zeilen aus „Bewegung“ und Gesundheit; gehen nur mit eigenem Schalter an die KI.
  final List<String> movement, health;

  /// Die fertige, gegliederte Übersicht (wird ohne KI angezeigt).
  final List<BriefingSection> sections;
}

/// KI-Aufträge für das Briefing (Tag, Woche, Monat). Läuft nur nach Tipp auf den Briefing-Knopf.
class AiBriefing {
  AiBriefing._();

  static const maxMailLines = 15;

  /// Die Übersicht selbst baut Feder; die KI schreibt nur eine kurze Einschätzung dazu.
  static String system(BriefingRange r) {
    final span = switch (r) {
      BriefingRange.day => 'den heutigen Tag',
      BriefingRange.week => 'die nächsten sieben Tage',
      BriefingRange.month => 'die nächsten dreißig Tage',
    };
    return 'Du bekommst Angaben für $span: Wetter, Termine, Aufgaben, verpasste Anrufe, ungelesene Mails (nur Betreffzeilen), '
        'angefangene Filme und Lesestücke. Die Liste dieser Angaben sieht der Leser ohnehin in einer eigenen Übersicht. '
        'Schreibe auf Deutsch nur eine kurze Einschätzung in zwei bis fünf Sätzen, ohne Markdown und ohne Aufzählung: '
        'Was ist das Wichtigste, was kollidiert oder drängt, womit fängt man sinnvoll an, was sagt das Wetter für die Termine. '
        'Wiederhole die Liste nicht. Nenne nur, was geliefert wurde; erfinde nichts, auch keine Wetterwerte und keine Absender.';
  }

  static String _two(int n) => n.toString().padLeft(2, '0');
  static String _iso(DateTime d) => '${d.year}-${_two(d.month)}-${_two(d.day)}';
  static String weekday(DateTime d) => const ['Montag', 'Dienstag', 'Mittwoch', 'Donnerstag', 'Freitag', 'Samstag', 'Sonntag'][d.weekday - 1];

  /// Zusatz zum Auftrag, wenn Bewegungs- oder Gesundheitsangaben mitgehen.
  static const goalsSystem =
      ' Zusätzlich bekommst du Angaben zu Bewegung und Gesundheit. Dafür darfst du ausführlicher werden (bis etwa zwölf Sätze): '
      'Ordne die Werte im Vergleich zum Zeitraum davor ein, nenne erkennbare Muster und schlage konkrete nächste Schritte vor, die zu den Zielen passen. '
      'Stelle keine Diagnose und bewerte keine Krankheiten; bei auffälligen Werten rate nur dazu, sie ärztlich ansehen zu lassen. '
      'Ist ein Ruhetag empfohlen, schlage Erholung statt weiterer Bewegung vor. '
      'Keine Vorwürfe, nichts erfinden, nur die genannten freien Zeiten vorschlagen.';

  static String request(BriefingInput i, {bool movement = false, bool health = false}) {
    String block(String h, List<String> l) => '$h\n${l.isEmpty ? '(keine)' : l.map((e) => '- $e').join('\n')}';
    final mail = i.unreadMails == 0
        ? 'Ungelesene Mails: keine'
        : 'Ungelesene Mails: ${i.unreadMails}${i.unreadMailLines.isEmpty ? '' : '\n${i.unreadMailLines.take(maxMailLines).map((e) => '- $e').join('\n')}'}';
    return 'Zeitraum: ${i.range.label} ab ${weekday(i.today)}, ${_iso(i.today)}\n\n'
        '${block('Wetter:', i.weather)}\n\n${block('Termine:', i.events)}\n\n${block('Aufgaben:', i.tasks)}\n\n'
        '${block('Verpasste Anrufe:', i.missedCalls)}\n\n$mail\n\n'
        '${block('Angefangene Filme, Serien und Lesestücke:', i.started)}'
        '${movement && i.movement.isNotEmpty ? '\n\n${block('Bewegung:', i.movement)}' : ''}'
        '${health && i.health.isNotEmpty ? '\n\n${block('Gesundheitswerte:', i.health)}' : ''}'
        '${i.notes.isEmpty ? '' : '\n\nHinweise zur Datenlage:\n${i.notes.map((e) => '- $e').join('\n')}'}';
  }
}

/// Ein fertiges Briefing, so wie es angezeigt und gespeichert wird.
class SavedBriefing {
  const SavedBriefing({required this.range, required this.time, required this.sections, this.summary = '', this.notes = const []});
  final BriefingRange range;
  final DateTime time;
  final List<BriefingSection> sections;

  /// Einschätzung der KI; leer, wenn keine KI lief oder sie ausgefallen ist.
  final String summary;
  final List<String> notes;

  String get plain => briefingPlain(range, sections, summary: summary);

  Map<String, Object?> toJson() => {
    'r': range.name,
    't': time.millisecondsSinceEpoch,
    's': summary,
    'n': notes,
    'x': [
      for (final s in sections)
        if (!s.private)
        {
          'i': s.icon,
          't': s.title,
          'e': s.empty,
          'r': [
            for (final r in s.rows) [r.lead, r.text, r.trail, r.warn],
          ],
        },
    ],
  };

  static SavedBriefing? tryFromJson(Object? j) {
    if (j is! Map) return null;
    try {
      final range = BriefingRange.values.firstWhere((r) => r.name == j['r']);
      return SavedBriefing(
        range: range,
        time: DateTime.fromMillisecondsSinceEpoch((j['t'] as num).toInt()),
        summary: (j['s'] as String?) ?? '',
        notes: [for (final n in (j['n'] as List? ?? const [])) n.toString()],
        sections: [
          for (final s in (j['x'] as List))
            BriefingSection(
              s['i'] as String,
              s['t'] as String,
              [
                for (final r in (s['r'] as List)) BriefingRow(r[0] as String, r[1] as String, trail: r[2] as String, warn: r[3] as bool),
              ],
              empty: (s['e'] as String?) ?? '',
            ),
        ],
      );
    } on Object {
      return null;
    }
  }
}

/// Letztes Briefing je Zeitraum; liegt in den Einstellungen (nur lokal).
abstract class BriefingStore {
  static List<SavedBriefing> decode(String raw) {
    if (raw.isEmpty) return const [];
    try {
      final j = jsonDecode(raw);
      if (j is! List) return const [];
      final out = [for (final e in j) ?SavedBriefing.tryFromJson(e)];
      return out..sort((a, b) => b.time.compareTo(a.time));
    } on Object {
      return const [];
    }
  }

  static String encodeWith(String raw, SavedBriefing b) {
    final all = [for (final e in decode(raw)) if (e.range != b.range) e, b];
    return jsonEncode([for (final e in all) e.toJson()]);
  }
}
