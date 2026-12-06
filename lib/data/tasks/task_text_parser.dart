import 'package:saber/data/tasks/due_date_parser.dart';

/// Ergebnis der Texterkennung für eine Aufgabe.
class TaskTextResult {
  const TaskTextResult({
    required this.title,
    this.due,
    this.hasTime = false,
    this.priority = 0,
    this.tags = const [],
  });

  /// Titel ohne die erkannten Angaben.
  final String title;
  final DateTime? due;
  final bool hasTime;

  /// RFC 5545: 0 keine, 1 hoch, 5 mittel, 9 niedrig.
  final int priority;
  final List<String> tags;

  bool get foundAnything => due != null || priority != 0 || tags.isNotEmpty;
}

/// Feder: Zieht aus einem frei getippten oder diktierten Satz Fälligkeit, Uhrzeit,
/// Dringlichkeit und `#Tags` heraus und lässt den Rest als Titel stehen.
abstract class TaskTextParser {
  static final _prep = r'(?:(?:bis|am|um|spätestens|ab|zum|für|bitte)\s+)*';
  static const _wd = 'montag|dienstag|mittwoch|donnerstag|freitag|samstag|sonnabend|sonntag';
  static const _mon = 'januar|februar|märz|maerz|april|mai|juni|juli|august|september|oktober|november|dezember';

  static final List<RegExp> _dateTime = [
    RegExp('$_prep(?:\\d{1,2})\\.\\s?(?:\\d{1,2})\\.(?:\\s?(?:\\d{4}|\\d{2}))?', caseSensitive: false),
    RegExp('$_prep\\d{1,2}\\.?\\s*(?:$_mon)(?:\\s+\\d{4})?', caseSensitive: false),
    RegExp('$_prep(?:übermorgen|uebermorgen)', caseSensitive: false),
    RegExp('$_prep(?<![a-zäöüß])(?:morgen|heute)(?![a-zäöüß])', caseSensitive: false),
    RegExp('$_prep(?:in\\s+\\d{1,2}\\s+(?:tagen|tag|wochen|woche|monaten|monat))', caseSensitive: false),
    RegExp('$_prep(?:ende (?:des )?monats|monatsende|ende (?:der )?woche|diese woche|wochenende|(?:nächste|naechste|kommende) woche)', caseSensitive: false),
    RegExp('$_prep(?<![a-zäöüß])(?:$_wd)(?![a-zäöüß])', caseSensitive: false),
    RegExp(r'(?:(?:um|gegen)\s+)?\d{1,2}:\d{2}(?:\s*uhr)?', caseSensitive: false),
    RegExp(r'(?:(?:um|gegen)\s+)?\d{1,2}(?:[.:]\d{2})?\s*uhr', caseSensitive: false),
    RegExp(r'um\s+\d{1,2}[.]\d{2}', caseSensitive: false),
  ];

  static final _high = RegExp(
    r'(?<![a-zäöüß])(?:dringend(?:e[rnms]?)?|sofort|eilig|asap|sehr wichtig|hohe priorität|priorität hoch|prio hoch)(?![a-zäöüß])|!!+',
    caseSensitive: false,
  );
  static final _mid = RegExp(r'(?<![a-zäöüß])(?:wichtig(?:e[rnms]?)?|mittlere priorität|priorität mittel|prio mittel)(?![a-zäöüß])', caseSensitive: false);
  static final _low = RegExp(
    r'(?<![a-zäöüß])(?:unwichtig|niedrige priorität|priorität niedrig|prio niedrig|hat zeit|nicht eilig|irgendwann mal)(?![a-zäöüß])',
    caseSensitive: false,
  );
  static final _tag = RegExp(r'(?:^|\s)#([\wäöüÄÖÜß-]+)');

  static TaskTextResult parse(String input, DateTime now) {
    var text = input;
    final tags = <String>[];
    for (final m in _tag.allMatches(text)) {
      final t = m.group(1)!;
      if (!tags.contains(t)) tags.add(t);
    }
    text = text.replaceAll(_tag, ' ');

    var prio = 0;
    if (_high.hasMatch(text)) {
      prio = 1;
      text = text.replaceAll(_high, ' ');
    } else if (_low.hasMatch(text)) {
      prio = 9;
      text = text.replaceAll(_low, ' ');
    } else if (_mid.hasMatch(text)) {
      prio = 5;
      text = text.replaceAll(_mid, ' ');
    }

    DateTime? due;
    var hasTime = false;
    final guess = DueDateParser.parse(text, now);
    if (guess != null) {
      due = guess.hasTime ? DateTime(guess.date.year, guess.date.month, guess.date.day, guess.hour!, guess.minute ?? 0) : guess.date;
      hasTime = guess.hasTime;
    } else {
      // Nur eine Uhrzeit: heute, bei verstrichener Zeit morgen
      final t = RegExp(r'(\d{1,2}):(\d{2})|(\d{1,2})(?:[.:](\d{2}))?\s*uhr', caseSensitive: false).firstMatch(text);
      if (t != null) {
        final h = int.parse(t.group(1) ?? t.group(3)!);
        final mi = int.parse(t.group(2) ?? t.group(4) ?? '0');
        if (h < 24 && mi < 60) {
          var d = DateTime(now.year, now.month, now.day, h, mi);
          if (!d.isAfter(now)) d = d.add(const Duration(days: 1));
          due = d;
          hasTime = true;
        }
      }
    }
    if (due != null) {
      for (final r in _dateTime) {
        text = text.replaceAll(r, ' ');
      }
    }

    var title = text.replaceAll(RegExp(r'\s{2,}'), ' ').replaceAll(RegExp(r'^[\s,;:–-]+|[\s,;:–-]+$'), '').trim();
    // Bleibt nichts übrig, lieber den Originaltext als Titel behalten
    if (title.isEmpty) title = input.replaceAll(_tag, ' ').trim();
    return TaskTextResult(title: title, due: due, hasTime: hasTime, priority: prio, tags: tags);
  }
}
