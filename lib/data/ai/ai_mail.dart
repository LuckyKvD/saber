import 'dart:convert';

/// Ein von der KI gefundener Termin in einer Mail (nur ein Vorschlag, nichts wird ungefragt angelegt).
class AiEventIdea {
  const AiEventIdea({required this.title, required this.start, this.end, this.allDay = false, this.place = '', this.note = ''});
  final String title;
  final DateTime start;
  final DateTime? end;
  final bool allDay;
  final String place;
  final String note;
}

/// Eine von der KI gefundene Aufgabe in einer Mail.
class AiTaskIdea {
  const AiTaskIdea({required this.title, this.due, this.dueHasTime = false, this.note = ''});
  final String title;
  final DateTime? due;
  final bool dueHasTime;
  final String note;
}

class AiMailFindings {
  const AiMailFindings({this.events = const [], this.tasks = const []});
  final List<AiEventIdea> events;
  final List<AiTaskIdea> tasks;
  bool get isEmpty => events.isEmpty && tasks.isEmpty;
}

/// KI-Aufträge rund um Mails und das Tagesbriefing. Alles läuft nur auf Knopfdruck.
class AiMail {
  AiMail._();

  /// Mehr Text schickt Feder nicht an die KI.
  static const maxChars = 12000;

  static const summarySystem =
      'Du fasst E-Mails auf Deutsch zusammen. Antworte ohne Einleitung und ohne Markdown-Zeichen. '
      'Aufbau: ein Satz mit dem Kern der Mail, dann bis zu fünf kurze Stichpunkte mit Bindestrich. '
      'Danach, nur wenn vorhanden: eine Zeile „Fristen und Termine:“ und eine Zeile „Offene Fragen an dich:“. '
      'Nenne nur, was in der Mail steht. Erfinde nichts und ergänze nichts. Ist die Mail in einer anderen '
      'Sprache, fasse trotzdem auf Deutsch zusammen.';

  static const replySystem =
      'Du schreibst den Entwurf einer Antwort auf eine E-Mail. Antworte ausschließlich mit dem Text der '
      'Antwort, ohne Betreffzeile, ohne Einleitung, ohne Erklärung, ohne Anführungszeichen. Aufbau: Anrede, '
      'kurze Absätze, Grußformel. Absätze trennst du durch eine Leerzeile. Schreibe in der Sprache der Mail '
      'und in der Anredeform (du oder Sie), die die Mail nahelegt. Sage nichts zu, was im Auftrag nicht steht: '
      'keine Termine, Preise oder Zusagen. Wo eine Angabe fehlt, setze einen Platzhalter in eckigen '
      'Klammern, z. B. [Datum]. Keine Markdown-Zeichen. Den Namen des Absenders darunter lässt du weg.';

  static String extractSystem(DateTime today) =>
      'Du suchst in einer E-Mail nach Terminen und Aufgaben für den Empfänger. Heute ist ${_iso(today)} '
      '(${_weekday(today)}). Antworte ausschließlich mit einem JSON-Objekt, ohne Markdown-Zäune und ohne Text '
      'davor oder danach, in dieser Form: '
      '{"termine":[{"titel":"","start":"JJJJ-MM-TT oder JJJJ-MM-TTTHH:MM","ende":"wie start oder null","ort":"","hinweis":""}],'
      '"aufgaben":[{"titel":"","faellig":"JJJJ-MM-TT oder JJJJ-MM-TTTHH:MM oder null","hinweis":""}]}. '
      'Termine sind feste Zeitpunkte (Besprechung, Einladung, Lieferung, Frist-Termin). Aufgaben sind Dinge, '
      'die der Empfänger tun soll, optional mit Frist. Rechne Angaben wie „nächsten Freitag“ anhand des '
      'heutigen Datums in ein Datum um. Nenne nur, was in der Mail steht; erfinde nichts. Fehlt die Uhrzeit, '
      'schreibe nur das Datum. Gibt es nichts, liefere leere Listen.';

  static const briefingSystem =
      'Du schreibst ein kurzes Tagesbriefing auf Deutsch aus den gelieferten Terminen, Aufgaben und '
      'verpassten Anrufen. Antworte ohne Einleitung und ohne Markdown-Zeichen. Aufbau: ein Satz zur Lage '
      'des Tages, dann „Termine:“ in zeitlicher Reihenfolge, dann „Aufgaben:“ mit überfälligen zuerst, '
      'dann bei Bedarf „Verpasste Anrufe:“. Nenne nur, was geliefert wurde; erfinde nichts. Ist nichts '
      'geliefert, sage in einem Satz, dass nichts ansteht. Höchstens zwölf Zeilen.';

  static String _iso(DateTime d) => '${d.year}-${_two(d.month)}-${_two(d.day)}';
  static String _two(int n) => n.toString().padLeft(2, '0');
  static String _weekday(DateTime d) => const ['Montag', 'Dienstag', 'Mittwoch', 'Donnerstag', 'Freitag', 'Samstag', 'Sonntag'][d.weekday - 1];

  static String clip(String s) => s.length <= maxChars ? s : '${s.substring(0, maxChars)}\n[… gekürzt]';

  static String summaryRequest(String mailText) => 'E-Mail:\n\n${clip(mailText)}';

  static String replyRequest(String mailText, String wish) {
    final w = wish.trim();
    return 'E-Mail, auf die geantwortet wird:\n\n${clip(mailText)}\n\n'
        '${w.isEmpty ? 'Auftrag: Schreibe eine passende, höfliche Antwort.' : 'Auftrag für die Antwort: $w'}';
  }

  static String extractRequest(String mailText) => 'E-Mail:\n\n${clip(mailText)}';

  /// Tagesbriefing aus Terminen und Aufgaben (jeweils fertige Textzeilen).
  static String briefingRequest({required DateTime today, required List<String> events, required List<String> tasks, required List<String> missedCalls}) {
    String block(String h, List<String> l) => '$h\n${l.isEmpty ? '(keine)' : l.map((e) => '- $e').join('\n')}';
    return 'Heute: ${_weekday(today)}, ${_iso(today)}\n\n${block('Termine:', events)}\n\n${block('Aufgaben:', tasks)}\n\n${block('Verpasste Anrufe:', missedCalls)}';
  }

  /// Liest die JSON-Antwort der KI; ungültige Einträge werden übersprungen. Wirft nichts.
  static AiMailFindings parseFindings(String answer) {
    final map = _jsonObject(answer);
    if (map == null) return const AiMailFindings();
    final events = <AiEventIdea>[];
    for (final e in (map['termine'] is List ? map['termine'] as List : const [])) {
      if (e is! Map) continue;
      final title = (e['titel'] ?? '').toString().trim();
      final s = _date(e['start']);
      if (title.isEmpty || s == null) continue;
      final en = _date(e['ende']);
      events.add(AiEventIdea(
        title: title,
        start: s.$1,
        end: en != null && !en.$1.isBefore(s.$1) ? en.$1 : null,
        allDay: !s.$2,
        place: (e['ort'] ?? '').toString().trim(),
        note: (e['hinweis'] ?? '').toString().trim(),
      ));
    }
    final tasks = <AiTaskIdea>[];
    for (final t in (map['aufgaben'] is List ? map['aufgaben'] as List : const [])) {
      if (t is! Map) continue;
      final title = (t['titel'] ?? '').toString().trim();
      if (title.isEmpty) continue;
      final d = _date(t['faellig']);
      tasks.add(AiTaskIdea(title: title, due: d?.$1, dueHasTime: d?.$2 ?? false, note: (t['hinweis'] ?? '').toString().trim()));
    }
    return AiMailFindings(events: events, tasks: tasks);
  }

  static Map<String, dynamic>? _jsonObject(String answer) {
    final a = answer.indexOf('{');
    final b = answer.lastIndexOf('}');
    if (a < 0 || b <= a) return null;
    try {
      final j = jsonDecode(answer.substring(a, b + 1));
      return j is Map<String, dynamic> ? j : null;
    } on FormatException {
      return null;
    }
  }

  /// (Zeitpunkt, hat Uhrzeit) oder null bei fehlendem/ungültigem Wert.
  static (DateTime, bool)? _date(Object? v) {
    if (v == null) return null;
    final s = v.toString().trim();
    final m = RegExp(r'^(\d{4})-(\d{2})-(\d{2})(?:[T ](\d{1,2}):(\d{2}))?').firstMatch(s);
    if (m == null) return null;
    final y = int.parse(m.group(1)!), mo = int.parse(m.group(2)!), d = int.parse(m.group(3)!);
    if (mo < 1 || mo > 12 || d < 1 || d > 31) return null;
    final h = m.group(4) == null ? null : int.parse(m.group(4)!);
    final mi = m.group(5) == null ? 0 : int.parse(m.group(5)!);
    if (h != null && (h > 23 || mi > 59)) return null;
    return (DateTime(y, mo, d, h ?? 0, mi), h != null);
  }

  /// Quill-Delta eines Antwortentwurfs (Text + Leerzeile, darunter folgt das Zitat der Originalmail).
  static List<Map<String, dynamic>> replyDelta(String text) => [
        {'insert': '${text.trim()}\n\n'},
      ];
}
